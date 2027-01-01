// LogCheckWindow.swift
//
// QSL > Check Log for LoTW and POTA: each contact that is missing something
// LoTW or POTA needs (LogCheck.swift), one row a problem. It changes nothing.
// To fix a contact, choose its problem and use Edit Contact in the shortcut menu
// (right-click, or VO-Shift-M): that opens the contact in the log. Run the check
// again to see what's left.
//
// A window of its own, which VoiceOver reads row by row. The summary above
// the list says how many, so nobody has to count the rows.

import AppKit

@MainActor
final class LogCheckWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let problems: [LogCheck.Problem]
    // Opens a contact in the log's Edit Contact sheet (LogTableViewController.editCheckedContact).
    private let edit: (UUID) -> Void
    private let summary = NSTextField(wrappingLabelWithString: "")
    private let table = ProblemTable()

    init(problems: [LogCheck.Problem], contactsChecked: Int, edit: @escaping (UUID) -> Void) {
        self.problems = problems
        self.edit = edit
        let window = EscapeWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 400),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Check Log for LoTW and POTA"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 480, height: 260)
        super.init(window: window)

        let contacts = Set(problems.map(\.contact)).count
        summary.stringValue = problems.isEmpty
            ? "No problems found in \(contactsChecked) contacts for LoTW and POTA. Nothing was changed."
            : "\(problems.count) \(problems.count == 1 ? "problem" : "problems") in \(contacts) of \(contactsChecked) contacts. Nothing was changed. Choose a problem and use Edit Contact in its shortcut menu, then check again."
        summary.preferredMaxLayoutWidth = 600

        let calls = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("contact"))
        calls.title = "Contact"
        calls.width = 180
        let services = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("service"))
        services.title = "Service"
        services.width = 70
        let what = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("problem"))
        what.title = "Problem"
        what.width = 330
        table.addTableColumn(calls)
        table.addTableColumn(services)
        table.addTableColumn(what)
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Problems")
        table.usesAutomaticRowHeights = true
        // The shortcut menu (right-click, or VO-Shift-M) and a double-click both edit the chosen problem's contact.
        table.doubleAction = #selector(editPressed(_:))
        let menu = NSMenu()
        let editItem = menu.addItem(withTitle: "Edit Contact…", action: #selector(editPressed(_:)), keyEquivalent: "")
        editItem.target = self
        menu.allowsContextMenuPlugIns = false
        table.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true

        let stack = NSStackView(views: [summary, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = NSView()
        window.contentView?.addSubview(stack)
        if let content = window.contentView {
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: content.topAnchor),
                stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
                stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
                scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            ])
        }
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    // Opens the Edit Contact sheet for the chosen problem's contact.
    @objc private func editPressed(_ sender: Any?) {
        let row = table.selectedRow
        guard problems.indices.contains(row) else { return Speaker.announce("Select a problem first.") }
        edit(problems[row].contact)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { problems.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard problems.indices.contains(row), let column = tableColumn else { return nil }
        let problem = problems[row]
        let text: String
        switch column.identifier.rawValue {
        case "contact": text = "\(problem.call), \(problem.when)"
        case "service": text = problem.service.rawValue
        default: text = problem.text
        }
        let label = NSTextField(wrappingLabelWithString: text)
        label.preferredMaxLayoutWidth = column.width - 8
        return label
    }
}

// The problem list. Right-click selects the row under the pointer before its
// menu opens, so Edit Contact acts on the row clicked, as in Finder.
private final class ProblemTable: NSTableView {
    override func menu(for event: NSEvent) -> NSMenu? {
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row >= 0 { selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        return super.menu(for: event)
    }
}
