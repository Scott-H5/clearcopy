// LogAuditActions.swift
//
// Tools > Audit Log from File…: opens the audit window (LogAuditWindow.swift)
// and makes the changes it's asked to make. The matching is in LogAudit.swift.
//
// Applying is careful in three ways:
//   - The log is backed up first, as for an import.
//   - If the log changed since the file was compared (a contact edited, or
//     deleted), nothing is applied: the audit has to be run again, so no
//     change is made to a version the user didn't see.
//   - All the changes go on one Edit > Undo step, which takes back both the
//     changed contacts and the added ones.
//
// It's more of the AppDelegate class, kept in its own file like
// ImportExport.swift.

import AppKit

extension AppDelegate {

    // Tools > Audit Log from File….
    @objc func auditLog(_ sender: Any?) {
        guard let logbook else { return }
        if auditWindow == nil {
            auditWindow = LogAuditWindow(
                allContacts: { logbook.contacts },
                apply: { [weak self] chosen in try self?.applyAudit(chosen) ?? (0, 0) }
            )
        }
        auditWindow?.showWindow(nil)
        auditWindow?.window?.makeKeyAndOrderFront(nil)
    }

    // Makes the changes in the chosen findings. Returns how many contacts
    // changed and how many were added.
    private func applyAudit(_ chosen: [LogAudit.Finding]) throws -> (changed: Int, added: Int) {
        guard let logbook else { throw DatabaseError(message: "There's no log open.") }

        // The log must still be as the audit saw it: each contact to change
        // must be the same as then.
        let current = Dictionary(logbook.contacts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for finding in chosen {
            if let logged = finding.inLog, current[logged.id] != logged {
                throw DatabaseError(message: "The log changed since the file was compared, so nothing was changed. "
                    + "Choose File again to see the changes.")
            }
        }

        let updates = LogAudit.updates(for: chosen)
        let additions = chosen.filter { $0.kind == .newInFile }.compactMap(\.fromFile)
        guard !updates.isEmpty || !additions.isEmpty else { return (0, 0) }

        try logbook.backUp()
        let old = try logbook.updateAll(updates)
        let added: [QSO]
        do {
            added = try logbook.importContacts(additions).added
        } catch {
            // The changes above are already saved; put them back before reporting the failure.
            _ = try? logbook.updateAll(old)
            throw error
        }

        registerAuditUndo(old: old, updated: updates, added: added)
        return (updates.count, added.count)
    }

    // Edit > Undo takes back the changed contacts' old versions and removes
    // the added ones; Redo puts them back again.
    private func registerAuditUndo(old: [QSO], updated: [QSO], added: [QSO]) {
        guard let undoManager = window?.undoManager, !(old.isEmpty && added.isEmpty) else { return }
        undoManager.registerUndo(withTarget: self) { delegate in
            do {
                if !added.isEmpty { try delegate.logbook?.removeAll(ids: added.map(\.id)) }
                if !old.isEmpty { _ = try delegate.logbook?.updateAll(old) }
            } catch {
                Speaker.announce("Couldn't undo the audit. \(error.localizedDescription)")
                return
            }
            undoManager.registerUndo(withTarget: delegate) { delegate in
                do {
                    if !updated.isEmpty { _ = try delegate.logbook?.updateAll(updated) }
                    if !added.isEmpty { _ = try delegate.logbook?.importContacts(added) }
                } catch {
                    Speaker.announce("Couldn't redo the audit. \(error.localizedDescription)")
                    return
                }
                delegate.registerAuditUndo(old: old, updated: updated, added: added)
                Speaker.announce("Audit redone.")
            }
            undoManager.setActionName("Log Audit")
            Speaker.announce("Audit undone.")
        }
        undoManager.setActionName("Log Audit")
    }
}
