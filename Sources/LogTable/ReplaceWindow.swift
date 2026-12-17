// ReplaceWindow.swift
//
// Tools > Replace in Log…: change one field's text across the log. You choose
// the field and type the text to find and its replacement, then Preview. The
// table holds only the results: each contact the change would touch, with its
// text now and after. Replace makes every one of those changes at once. The
// log is backed up first, and the change goes on Undo (Edit menu). To leave
// some out, change the find text and preview again. BulkReplace.swift works
// out the changes.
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
        2. Type the text to find, and the text to put in its place.
        3. Choose Preview. The table lists each contact the change would touch. Nothing is changed yet.
        4. Choose Replace to make all the listed changes. The log is backed up first, and Edit > Undo takes them back. To leave some out, change the text and Preview again.
        """)
    private let fieldMenu = NSPopUpButton()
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

    // `allContacts` gives every contact in the log. `apply` makes the change to
    // the given contacts and returns how many it changed.
    init(allContacts: @escaping () -> [QSO], apply: @escaping (BulkReplace.Rule, [QSO]) -> Int) {
        self.allContacts = allContacts
        self.apply = apply
        let window = EscapeWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Replace in Log"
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
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true

        let grid = NSGridView(views: [
            [FieldLabel("Field"), fieldMenu],
            [NSView(), protectedBox],
            [FieldLabel("Find"), findField],
            [FieldLabel("Replace with"), replaceField],
            [FieldLabel("Match"), matchMenu],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        grid.rowAlignment = .firstBaseline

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

    // The rule as typed.
    private func rule() -> BulkReplace.Rule {
        let chosen = shownFields[max(0, fieldMenu.indexOfSelectedItem)].adif
        return BulkReplace.Rule(field: chosen, find: findField.stringValue, replacement: replaceField.stringValue,
                                wholeField: matchMenu.indexOfSelectedItem == 0,
                                allowProtected: protectedBox.state == .on)
    }

    // Fills the field menu: the everyday fields, and the protected ones when asked for.
    private func showFields(keepingChoice field: String?) {
        shownFields = BulkReplace.fields + (protectedBox.state == .on ? BulkReplace.protectedFields : [])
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
        replaceButton.isEnabled = false
        table.reloadData()
    }

    // The preview is out of date once a choice changes: Replace is off until it's made again.
    private func previewIsOutOfDate(_ message: String) {
        clearPreview()
        summary.stringValue = message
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
        table.reloadData()
        replaceButton.isEnabled = !changes.isEmpty
        var message = changes.isEmpty
            ? "No contact would change. Nothing was changed."
            : "\(changes.count) \(changes.count == 1 ? "change" : "changes") listed. Nothing is changed until you choose Replace. The log is backed up first, and Undo takes the change back."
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
        let listed = Set(previewedChanges.map(\.contact))
        let chosen = contacts.filter { listed.contains($0.id) }
        guard !chosen.isEmpty else {
            previewIsOutOfDate("Nothing is listed, so nothing was changed.")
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

    // Typing changes the text, so the preview is out of date.
    func controlTextDidChange(_ obj: Notification) {
        guard previewedRule != nil, previewedRule != rule() else { return }
        previewIsOutOfDate("The text changed. Choose Preview again to see the changes.")
    }

    func numberOfRows(in tableView: NSTableView) -> Int { changes.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard changes.indices.contains(row), let column = tableColumn else { return nil }
        let change = changes[row]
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
