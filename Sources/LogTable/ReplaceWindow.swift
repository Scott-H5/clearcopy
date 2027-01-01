// ReplaceWindow.swift
//
// Tools > Change Many Contacts…: change one field's text across the log. You choose
// the field and type the text to find and its replacement, then Preview. Or
// tick "Fix the format of dates and times" to turn LoTW's date and time
// problems into ADIF's form (BulkReplace.adifForm). The
// table holds the results: each contact the change would touch, with its text
// now and after, and a check box. Every box starts checked; Replace makes the
// checked changes only, so an unchecked contact is left as it is. The log is
// backed up first, and the change goes on Undo (Edit menu). BulkReplace.swift
// works out the changes.
//
// Escape closes it (EscapeWindow). Opened from the Tools menu.

import AppKit

@MainActor
final class ReplaceWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    // Gives every contact in the log, and does the change to the contacts given.
    private let allContacts: () -> [QSO]
    private let apply: (BulkReplace.Rule, [QSO]) -> Int

    private let instructions = NSTextField(wrappingLabelWithString: """
        How this works:
        1. Choose the field to change, and the match. Whole field changes only a contact whose field is exactly the text to find. Part of field changes every place the text appears.
        2. Type the text to find, and the text to put in its place. Or tick Fix the format of dates and times, to turn dates and times into ADIF's form (2026-11-14 becomes 20261114, 14:32 becomes 1432). No text is needed for that.
        3. Choose Preview. The table lists each contact the change would touch, with every box checked. Nothing is changed yet.
        4. Uncheck any contact to leave it as it is. Choose Replace to make the checked changes. The log is backed up first, and Edit > Undo takes them back.
        """)
    private let fieldMenu = NSPopUpButton()
    // Turns the find and replace rows off, and offers only the date and the time: for LoTW's format problems.
    private let formatBox = NSButton(checkboxWithTitle: "Fix the format of dates and times (ADIF form, UTC)",
                                     target: nil, action: nil)
    // The rows for find and replace, hidden while the format fix is on.
    private var textRows: [NSGridRow] = []
    // Off by default: band, frequency, mode, date and time are only offered when asked for.
    private let protectedBox = NSButton(checkboxWithTitle: "Show fields that affect awards and uploads (band, frequency, mode, date, time)",
                                        target: nil, action: nil)
    // Shown while that box is on, so the risk is in front of the user, not only in a dialog.
    private let protectedWarning = NSTextField(wrappingLabelWithString: BulkReplace.protectedWarning)
    // The fields the menu shows now, in its order.
    private var shownFields: [(adif: String, label: String)] = BulkReplace.fields
    private let findField = NSTextField(string: "")
    private let replaceField = NSTextField(string: "")
    private let matchMenu = NSPopUpButton()
    private let previewButton = NSButton(title: "Preview", target: nil, action: nil)
    private let replaceButton = NSButton(title: "Replace", target: nil, action: nil)
    private let summary = NSTextField(wrappingLabelWithString: "")
    private let table = NSTableView()

    // The results of the preview: one row per contact the change would touch.
    private var changes: [BulkReplace.Change] = []
    // What the preview showed: the rule, and the changes it found.
    private var previewedRule: BulkReplace.Rule?
    private var previewedChanges: [BulkReplace.Change] = []
    // The contacts whose changes are checked to be made. Every contact in a
    // preview starts checked; one row is one contact's change.
    private var checked = Set<UUID>()

    // `allContacts` gives every contact in the log. `apply` makes the change to
    // the given contacts and returns how many it changed.
    init(allContacts: @escaping () -> [QSO], apply: @escaping (BulkReplace.Rule, [QSO]) -> Int) {
        self.allContacts = allContacts
        self.apply = apply
        let window = EscapeWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Change Many Contacts"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 480, height: 320)
        super.init(window: window)
        build(in: window)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    private func build(in window: NSWindow) {
        instructions.preferredMaxLayoutWidth = 600
        fieldMenu.setAccessibilityLabel("Field to change")
        protectedBox.target = self
        protectedBox.action = #selector(protectedChanged(_:))
        formatBox.target = self
        formatBox.action = #selector(formatChanged(_:))
        formatBox.setAccessibilityHelp("Turns dates and times into ADIF's form. Find and replace are not used.")
        showFields(keepingChoice: nil)
        fieldMenu.target = self
        fieldMenu.action = #selector(choiceChanged(_:))
        matchMenu.addItems(withTitles: ["Whole field", "Part of field"])
        matchMenu.setAccessibilityLabel("Match")
        matchMenu.target = self
        matchMenu.action = #selector(choiceChanged(_:))
        findField.setAccessibilityLabel("Text to find")
        replaceField.setAccessibilityLabel("Replace with")
        for field in [findField, replaceField] {
            field.delegate = self
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        }
        protectedWarning.preferredMaxLayoutWidth = 560
        protectedWarning.textColor = .systemRed
        protectedWarning.isHidden = true

        previewButton.target = self
        previewButton.action = #selector(preview(_:))
        replaceButton.target = self
        replaceButton.action = #selector(replaceNow(_:))
        replaceButton.isEnabled = false
        replaceButton.keyEquivalent = "\r"

        let apply = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("apply"))
        apply.title = "Apply"
        apply.width = 60
        table.addTableColumn(apply)
        let calls = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("contact"))
        calls.title = "Contact"
        calls.width = 170
        let was = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("old"))
        was.title = "Was"
        was.width = 190
        let now = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("new"))
        now.title = "Becomes"
        now.width = 190
        table.addTableColumn(calls)
        table.addTableColumn(was)
        table.addTableColumn(now)
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Changes to make")

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 80).isActive = true

        let grid = NSGridView(views: [
            [FieldLabel("Field"), fieldMenu],
            [NSView(), protectedBox],
            [NSView(), formatBox],
            [FieldLabel("Find"), findField],
            [FieldLabel("Replace with"), replaceField],
            [FieldLabel("Match"), matchMenu],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        grid.rowAlignment = .firstBaseline
        textRows = [grid.row(at: 3), grid.row(at: 4), grid.row(at: 5)]

        let buttons = NSStackView(views: [previewButton, replaceButton])
        buttons.orientation = .horizontal
        buttons.spacing = 12

        // Status messages: what the last action did, or what to do next.
        summary.stringValue = "Nothing is listed yet. Choose Preview to see the changes."
        summary.preferredMaxLayoutWidth = 600

        // In the stack, so a hidden warning takes no room.
        let stack = NSStackView(views: [instructions, grid, protectedWarning, buttons, summary, scroll])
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

    // The rule as typed (or as set for a format fix, which uses no text).
    private func rule() -> BulkReplace.Rule {
        let chosen = shownFields[max(0, fieldMenu.indexOfSelectedItem)].adif
        let fixing = formatBox.state == .on
        return BulkReplace.Rule(field: chosen,
                                find: fixing ? "" : findField.stringValue,
                                replacement: fixing ? "" : replaceField.stringValue,
                                wholeField: fixing || matchMenu.indexOfSelectedItem == 0,
                                allowProtected: protectedBox.state == .on,
                                fixesFormat: fixing)
    }

    // Fills the field menu: the everyday fields, and the protected ones when asked for.
    // A format fix offers only the date and the time.
    private func showFields(keepingChoice field: String?) {
        if formatBox.state == .on {
            shownFields = BulkReplace.formatFieldChoices
        } else {
            shownFields = BulkReplace.fields + (protectedBox.state == .on ? BulkReplace.protectedFields : [])
        }
        fieldMenu.removeAllItems()
        fieldMenu.addItems(withTitles: shownFields.map(\.label))
        if let field, let index = shownFields.firstIndex(where: { $0.adif == field }) {
            fieldMenu.selectItem(at: index)
        }
    }

    @objc private func protectedChanged(_ sender: Any?) {
        protectedWarning.isHidden = protectedBox.state != .on
        let keep = shownFields.indices.contains(fieldMenu.indexOfSelectedItem)
            ? shownFields[fieldMenu.indexOfSelectedItem].adif : nil
        showFields(keepingChoice: keep)
        previewIsOutOfDate("The choices changed. Choose Preview again to see the changes.")
    }

    // Empties the results. Replace is off until the next preview.
    private func clearPreview() {
        previewedRule = nil
        previewedChanges = []
        changes = []
        checked = []
        replaceButton.isEnabled = false
        table.reloadData()
    }

    // The preview is out of date once a choice changes: Replace is off until it's made again.
    private func previewIsOutOfDate(_ message: String) {
        clearPreview()
        summary.stringValue = message
    }

    // Ticking the format fix hides the find and replace rows, and forces the
    // protected fields on (the date and time are among them).
    @objc private func formatChanged(_ sender: Any?) {
        let fixing = formatBox.state == .on
        for row in textRows { row.isHidden = fixing }
        if fixing { protectedBox.state = .on }
        protectedBox.isEnabled = !fixing
        protectedWarning.isHidden = protectedBox.state != .on
        let keep = shownFields.indices.contains(fieldMenu.indexOfSelectedItem)
            ? shownFields[fieldMenu.indexOfSelectedItem].adif : nil
        showFields(keepingChoice: keep)
        previewIsOutOfDate("The choices changed. Choose Preview again to see the changes.")
    }

    @objc private func choiceChanged(_ sender: Any?) {
        previewIsOutOfDate("The choices changed. Choose Preview again to see the changes.")
    }

    @objc private func preview(_ sender: Any?) {
        let rule = rule()
        if let problem = BulkReplace.problem(with: rule) {
            previewIsOutOfDate(problem)
            return
        }
        let contacts = allContacts()
        if contacts.isEmpty {
            previewIsOutOfDate("The log has no contacts, so nothing can be changed.")
            return
        }
        changes = BulkReplace.changes(in: contacts, rule: rule)
        previewedRule = rule
        previewedChanges = changes
        checked = Set(changes.map(\.contact))
        table.reloadData()
        replaceButton.isEnabled = !changes.isEmpty
        var message = changes.isEmpty
            ? "No contact would change. Nothing was changed."
            : "\(changes.count) \(changes.count == 1 ? "change" : "changes") listed, all checked. Uncheck any to leave it as it is. Nothing is changed until you choose Replace. The log is backed up first, and Undo takes the change back."
        if rule.fixesFormat {
            let left = BulkReplace.unfixableCount(in: contacts, field: rule.field)
            if left > 0 {
                message += " \(left) \(left == 1 ? "value" : "values") can't be fixed here, because the reading is unclear, such as 11/12/2026 (day or month first?). Check \(left == 1 ? "it" : "them") in Edit Contact."
            }
        }
        if rule.isProtected, let warning = BulkReplace.warning(for: rule.field) {
            message += " " + warning
        }
        summary.stringValue = message
        if !changes.isEmpty { window?.makeFirstResponder(table) }
    }

    @objc private func replaceNow(_ sender: Any?) {
        // Only what was previewed. If the text or the choices changed since, the
        // changes now would differ, so preview again first.
        let contacts = allContacts()
        guard let previewed = previewedRule, previewed == rule(),
              BulkReplace.changes(in: contacts, rule: previewed) == previewedChanges else {
            previewIsOutOfDate("The contacts or the text changed since the preview. Choose Preview again before you replace.")
            return
        }
        let chosen = contacts.filter { checked.contains($0.id) }
        guard !chosen.isEmpty else {
            summary.stringValue = "Nothing is checked, so nothing was changed."
            return
        }
        // A field that affects awards and uploads: ask again, in a dialog of its own.
        if previewed.isProtected {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Replace \(chosen.count) \(chosen.count == 1 ? "contact" : "contacts") in a field that affects awards and uploads?"
            alert.informativeText = [BulkReplace.warning(for: previewed.field), BulkReplace.protectedWarning]
                .compactMap { $0 }.joined(separator: " ")
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else {
                summary.stringValue = "Nothing was changed."
                return
            }
        }
        let count = apply(previewed, chosen)
        clearPreview()
        summary.stringValue = count == 0
            ? "Nothing was changed."
            : "Replaced in \(count) \(count == 1 ? "contact" : "contacts"). Edit > Undo takes it back."
    }

    // A check box: this contact's change is made, or left out.
    @objc private func toggle(_ sender: NSButton) {
        guard changes.indices.contains(sender.tag) else { return }
        let id = changes[sender.tag].contact
        if sender.state == .on { checked.insert(id) } else { checked.remove(id) }
        replaceButton.isEnabled = !checked.isEmpty
        let count = checked.count
        summary.stringValue = "\(count) of \(changes.count) \(changes.count == 1 ? "change" : "changes") checked. Choose Replace to make them."
    }

    // Typing changes the text, so the preview is out of date.
    func controlTextDidChange(_ obj: Notification) {
        guard previewedRule != nil, previewedRule != rule() else { return }
        previewIsOutOfDate("The text changed. Choose Preview again to see the changes.")
    }

    func numberOfRows(in tableView: NSTableView) -> Int { changes.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard changes.indices.contains(row), let column = tableColumn else { return nil }
        let change = changes[row]
        if column.identifier.rawValue == "apply" {
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggle(_:)))
            box.tag = row
            box.state = checked.contains(change.contact) ? .on : .off
            box.setAccessibilityLabel("Apply to \(change.call), \(change.when)")
            return box
        }
        let text: String
        switch column.identifier.rawValue {
        case "contact": text = "\(change.call), \(change.when)"
        case "old": text = change.old
        default: text = change.new
        }
        let label = NSTextField(wrappingLabelWithString: text)
        label.preferredMaxLayoutWidth = column.width - 8
        return label
    }
}
