// BackupRestore.swift
//
// File > Restore from Backup ▸ lists the backups beside the open log, newest
// first, and puts one back. Restoring asks first. The log as it is now is
// backed up before anything changes, and Edit > Undo takes the restore
// back (and Redo does it again).
//
// The Backups window (File > Manage Backups…) restores through the same
// function. Backups.swift copies backups to your backup folder; the files
// themselves are read and listed in LogBackups.swift.
//
// More of the AppDelegate class, like ImportExport.swift.

import AppKit

// How a backup is shown in a list: its date and time, and its size.
func backupTitle(_ backup: LogBackups.Backup) -> String {
    let size = ByteCountFormatter.string(fromByteCount: Int64(backup.size), countStyle: .file)
    return "\(LogBackups.label(for: backup.made)), \(size)"
}

extension AppDelegate: NSMenuDelegate {
    // The Restore from Backup submenu is filled each time the File menu
    // opens, so a backup made a moment ago is in the list.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === restoreMenu else { return }
        fillRestoreMenu()
    }

    func fillRestoreMenu() {
        restoreMenu.removeAllItems()
        guard let logbook else { return }
        let backups = LogBackups.list(in: logbook.backupsFolder)
        guard !backups.isEmpty else {
            restoreMenu.addItem(withTitle: "No backups yet", action: nil, keyEquivalent: "").isEnabled = false
            return
        }
        for backup in backups {
            let item = restoreMenu.addItem(withTitle: backupTitle(backup),
                                           action: #selector(restoreBackup(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = backup.url
        }
    }

    @objc func restoreBackup(_ sender: NSMenuItem) {
        guard let file = sender.representedObject as? URL else { return }
        restoreFromBackup(file)
    }

    // Shows the Backups window for the open log (a new one each time the log
    // changes, because AppDelegate closes it then).
    @objc func showBackups(_ sender: Any?) {
        guard let logbook else { return }
        if backupsWindow == nil {
            backupsWindow = BackupsWindow(
                folder: logbook.backupsFolder,
                restore: { [weak self] file in
                    // The window closes first; the confirmation runs on the next turn
                    // of the run loop, so it isn't shown over the closing window.
                    DispatchQueue.main.async { self?.restoreFromBackup(file) }
                },
                status: { Speaker.announce($0) })
        }
        backupsWindow?.reload()
        backupsWindow?.showWindow(nil)
        backupsWindow?.window?.makeKeyAndOrderFront(nil)
    }

    // Asks, then replaces the log with the contacts in `file`. Only a backup
    // in this log's own Backups folder can be restored, so nothing else on
    // the disk can be read this way.
    func restoreFromBackup(_ file: URL) {
        guard let logbook else { return }
        guard file.deletingLastPathComponent().resolvingSymlinksInPath() == logbook.backupsFolder.resolvingSymlinksInPath() else {
            return showMessage("That backup isn't in this log's Backups folder.", details: "Nothing was changed.")
        }
        let made = LogBackups.label(for: LogBackups.madeDate(of: file))
        let alert = NSAlert()
        alert.messageText = "Replace this log with the backup from \(made)?"
        alert.informativeText = "The log as it is now is backed up first, so you can restore it again from the backups list. "
            + "Edit > Undo also takes this restore back."
        alert.addButton(withTitle: "Restore")
        alert.addButton(withTitle: "Cancel")
        // Escape cancels, as on every Mac dialog; Restore has no shortcut, so Return can't replace the log by accident.
        alert.buttons[1].keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        do {
            // Backed up first, and copied to the backup folder too if there
            // is one. If this fails, the log is not touched.
            if let backup = try logbook.backUp() { Backups.copy(backup, logbook: logbook) }
            let restored = try LogBackups.contacts(in: file)
            let before = try logbook.replaceAll(with: restored)
            registerRestoreUndo(before: before, after: restored)
            Speaker.announce("Restored \(restored.count) contacts from the backup of \(made). "
                + "Edit > Undo takes the restore back.")
        } catch {
            Speaker.Cue.warning.play()
            showMessage("The restore didn't work. The log wasn't changed.", details: error.localizedDescription)
        }
    }

    // Edit > Undo puts back the contacts a restore replaced; Redo restores again.
    private func registerRestoreUndo(before: [QSO], after: [QSO]) {
        guard let undoManager = window?.undoManager else { return }
        undoManager.registerUndo(withTarget: self) { delegate in
            do {
                try delegate.logbook?.replaceAll(with: before)
            } catch {
                Speaker.announce("Couldn't undo the restore. \(error.localizedDescription)")
                return
            }
            delegate.registerRestoreUndo(before: after, after: before)
            Speaker.announce("Restore undone.")
        }
        undoManager.setActionName("Restore from Backup")
    }
}
