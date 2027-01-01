// BackupsWindow.swift
//
// File > Manage Backups…: the backups kept beside the open log, newest
// first. Restore puts one back (after you confirm, in BackupRestore.swift).
// Export a Copy saves one somewhere else. Delete moves one to the Trash
// (after you confirm). Import a File… adds a log file from elsewhere to
// the backups. Escape closes the window. Nothing changes the log here
// except through Restore.
//
// The list is read by LogBackups.swift. The window is closed when you
// switch logs (AppDelegate), because it belongs to one log's folder.

import AppKit
import UniformTypeIdentifiers

@MainActor
final class BackupsWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    // The Backups folder of the open log.
    private let folder: URL
    // Restores a backup; called after this window has closed.
    private let restore: (URL) -> Void
    // Says what happened (spoken by the app).
    private let status: (String) -> Void

    private let instructions = NSTextField(wrappingLabelWithString: """
        These are copies of this log, made when Clearcopy opens, before an import, when you choose File > Back Up Now, and on a schedule. \
        Restore replaces the log with one of them, after you confirm. The log as it is now is backed up first. \
        Export a Copy saves a backup somewhere else. Delete moves one to the Trash.
        """)
    private let summary = NSTextField(labelWithString: "")
    private let table = BackupTable()
    // The shortcut menu (right-click, or VO-Shift-M): the same three actions as the
    // buttons. Turned on and off with them (updateButtons).
    private var rowMenuItems: [NSMenuItem] = []
    private let restoreButton = NSButton(title: "Restore…", target: nil, action: nil)
    private let exportButton = NSButton(title: "Export a Copy…", target: nil, action: nil)
    private let deleteButton = NSButton(title: "Delete…", target: nil, action: nil)
    private let importButton = NSButton(title: "Import a File…", target: nil, action: nil)
    private var backups: [LogBackups.Backup] = []

    init(folder: URL,
         restore: @escaping (URL) -> Void,
         status: @escaping (String) -> Void) {
        self.folder = folder
        self.restore = restore
        self.status = status
        let window = EscapeWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Backups"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 480, height: 280)
        super.init(window: window)
        build(in: window)
        window.center()
        reload()
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    private func build(in window: NSWindow) {
        instructions.preferredMaxLayoutWidth = 600
        instructions.setAccessibilityLabel("About backups")

        let made = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("made"))
        made.title = "Made (UTC)"
        made.width = 200
        let size = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        size.title = "Size"
        size.width = 90
        let file = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
        file.title = "File"
        file.width = 260
        table.addTableColumn(made)
        table.addTableColumn(size)
        table.addTableColumn(file)
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.setAccessibilityLabel("Backups")
        table.doubleAction = #selector(restorePressed(_:))
        // Right-click (and VO-Shift-M) open the same actions as the buttons.
        let rowMenu = NSMenu()
        for (title, action) in [("Restore…", #selector(restorePressed(_:))),
                                ("Export a Copy…", #selector(exportPressed(_:))),
                                ("Delete…", #selector(deletePressed(_:)))] {
            let item = rowMenu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            rowMenuItems.append(item)
        }
        rowMenu.allowsContextMenuPlugIns = false
        table.menu = rowMenu

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true

        summary.setAccessibilityLabel("Backup summary")

        restoreButton.target = self
        restoreButton.action = #selector(restorePressed(_:))
        restoreButton.setAccessibilityHelp("Replaces the log with the selected backup, after you confirm.")
        exportButton.target = self
        exportButton.action = #selector(exportPressed(_:))
        exportButton.setAccessibilityHelp("Saves a copy of the selected backup to a place you choose.")
        deleteButton.target = self
        deleteButton.action = #selector(deletePressed(_:))
        deleteButton.setAccessibilityHelp("Moves the selected backup to the Trash, after you confirm.")
        importButton.target = self
        importButton.action = #selector(importPressed(_:))
        importButton.setAccessibilityHelp("Copies a Clearcopy log file from elsewhere into the backups.")

        let buttons = NSStackView(views: [restoreButton, exportButton, deleteButton, importButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView(views: [instructions, summary, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        window.contentView = content
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
        ])
    }

    // Reads the folder again (a backup may have been made since it was shown).
    func reload() {
        backups = LogBackups.list(in: folder)
        table.reloadData()
        updateButtons()
    }

    // The one backup selected, or nil. Restore, Export and Delete act on one at a time.
    private var selected: LogBackups.Backup? {
        guard table.numberOfSelectedRows == 1, table.selectedRow < backups.count else { return nil }
        return backups[table.selectedRow]
    }

    private func updateButtons() {
        let one = selected != nil
        restoreButton.isEnabled = one
        exportButton.isEnabled = one
        deleteButton.isEnabled = one
        for item in rowMenuItems { item.isEnabled = one }
        summary.stringValue = backups.isEmpty
            ? "No backups yet. Clearcopy makes one when it opens, and before an import."
            : "\(backups.count) \(backups.count == 1 ? "backup" : "backups"), newest first."
    }

    func numberOfRows(in tableView: NSTableView) -> Int { backups.count }

    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
        guard row < backups.count else { return nil }
        let backup = backups[row]
        switch tableColumn?.identifier.rawValue {
        case "made": return LogBackups.label(for: backup.made)
        case "size": return ByteCountFormatter.string(fromByteCount: Int64(backup.size), countStyle: .file)
        default: return backup.url.lastPathComponent
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    // Closes this window, then asks to restore (BackupRestore.swift).
    @objc private func restorePressed(_ sender: Any?) {
        guard let backup = selected else { return }
        window?.close()
        restore(backup.url)
    }

    // Saves a copy of the selected backup where the operator chooses. The
    // backup itself is not changed.
    @objc private func exportPressed(_ sender: Any?) {
        guard let backup = selected else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = backup.url.lastPathComponent
        panel.canCreateDirectories = true
        panel.begin { [weak self] response in
            guard let self, response == .OK, var destination = panel.url else { return }
            if destination.pathExtension != "sqlite" { destination.appendPathExtension("sqlite") }
            do {
                // The panel has already asked about replacing a file it finds there.
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.copyItem(at: backup.url, to: destination)
                self.status("Saved a copy as \(destination.lastPathComponent). The backup itself is unchanged.")
            } catch {
                self.showError("The copy wasn't saved. \(error.localizedDescription)")
            }
        }
    }

    // Asks, then moves the selected backup to the Trash, where it can be put back.
    @objc private func deletePressed(_ sender: Any?) {
        guard let backup = selected else { return }
        let alert = NSAlert()
        alert.messageText = "Move \"\(backup.url.lastPathComponent)\" to the Trash?"
        alert.informativeText = "The log isn't changed. You can put the backup back from the Trash."
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        // Escape cancels; Move to Trash has no shortcut, so Return can't delete by accident.
        alert.buttons[1].keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try FileManager.default.trashItem(at: backup.url, resultingItemURL: nil)
            status("Moved \(backup.url.lastPathComponent) to the Trash.")
            reload()
        } catch {
            showError("The backup wasn't moved to the Trash. \(error.localizedDescription)")
        }
    }

    // Asks for a Clearcopy log file elsewhere, checks it is one, and copies
    // it into the backups under a new name, so no backup is replaced.
    @objc private func importPressed(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "sqlite")].compactMap { $0 }
        panel.begin { [weak self] response in
            guard let self, response == .OK, let source = panel.url else { return }
            guard LogBackups.isLog(source) else {
                return self.showError("\(source.lastPathComponent) isn't a Clearcopy log, so it wasn't imported.")
            }
            do {
                try FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
                let destination = LogBackups.newFile(in: self.folder)
                try FileManager.default.copyItem(at: source, to: destination)
                self.reload()
                if let row = self.backups.firstIndex(where: { $0.url.lastPathComponent == destination.lastPathComponent }) {
                    self.table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                }
                self.status("Imported \(source.lastPathComponent) into the backups.")
            } catch {
                self.showError("The file wasn't imported. \(error.localizedDescription)")
            }
        }
    }

    private func showError(_ text: String) {
        Speaker.Cue.warning.play()
        let alert = NSAlert()
        alert.messageText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

// The backup list. Right-click selects the row under the pointer before its
// menu opens, so the menu's actions act on the row clicked, as in Finder.
private final class BackupTable: NSTableView {
    override func menu(for event: NSEvent) -> NSMenu? {
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row >= 0 { selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        return super.menu(for: event)
    }
}
