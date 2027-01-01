// LogAuditWindow.swift
//
// Tools > Audit Log from File…: compares your log with an ADIF or ADX file
// from another source (eQSL, LoTW, QRZ, another logger). You choose the file,
// and the table lists what would change: each row is one contact, with a
// check box. Confirmations start checked; changes to fields, times and new
// contacts start unchecked. Apply makes the checked changes. The log is
// backed up first, and Edit > Undo takes them back.
//
// The matching and the changes are worked out in LogAudit.swift. The file is
// only read, never changed. Escape closes the window (EscapeWindow).

import AppKit
import UniformTypeIdentifiers

@MainActor
final class LogAuditWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    // Gives every contact in the log now (the audit is worked out from these).
    private let allContacts: () -> [QSO]
    // Makes the checked findings' changes, and says how many contacts changed
    // and were added. Throws if the log changed since the audit.
    private let apply: ([LogAudit.Finding]) throws -> (changed: Int, added: Int)

    private let instructions = NSTextField(wrappingLabelWithString: """
        How this works:
        1. Choose File and pick an ADIF file (.adi, .adif or .txt) or an ADX file (.adx) from another program.
        2. The table lists what would change in your log. Nothing is changed yet.
        3. Check the rows you want. Confirmations start checked. Changes to fields, times and new contacts start unchecked, because they affect awards and uploads.
        4. Choose Apply. The log is backed up first, and Edit > Undo takes the changes back. The file is never changed, and nothing is removed from the log.
        """)
    private let chooseButton = NSButton(title: "Choose File…", target: nil, action: nil)
    private let applyButton = NSButton(title: "Apply", target: nil, action: nil)
    private let source = NSTextField(labelWithString: "No file chosen.")
    private let summary = NSTextField(wrappingLabelWithString: "Choose a file to see what it would change.")
    private let table = NSTableView()

    // The audit of the chosen file, and the rows checked.
    private var result: LogAudit.Result?
    private var checked = Set<UUID>()

    init(allContacts: @escaping () -> [QSO],
         apply: @escaping ([LogAudit.Finding]) throws -> (changed: Int, added: Int)) {
        self.allContacts = allContacts
        self.apply = apply
        let window = EscapeWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Audit Log from File"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 480, height: 320)
        super.init(window: window)
        build(in: window)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    private func build(in window: NSWindow) {
        instructions.preferredMaxLayoutWidth = 660
        chooseButton.target = self
        chooseButton.action = #selector(chooseFile(_:))
        applyButton.target = self
        applyButton.action = #selector(applyNow(_:))
        applyButton.keyEquivalent = "\r"
        applyButton.isEnabled = false
        source.setAccessibilityLabel("File compared")
        summary.preferredMaxLayoutWidth = 660

        let calls = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("apply"))
        calls.title = "Apply"
        calls.width = 60
        let contact = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("contact"))
        contact.title = "Contact"
        contact.width = 200
        let change = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("change"))
        change.title = "What would change"
        change.width = 380
        table.addTableColumn(calls)
        table.addTableColumn(contact)
        table.addTableColumn(change)
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Changes to make")

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true

        let buttons = NSStackView(views: [chooseButton, applyButton])
        buttons.orientation = .horizontal
        buttons.spacing = 12

        let stack = NSStackView(views: [instructions, buttons, source, summary, scroll])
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

    // Opens the file picker, then audits the chosen file against the log.
    @objc private func chooseFile(_ sender: Any?) {
        guard let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "Audit Log from File"
        panel.message = "Choose an ADIF file (.adi, .adif or .txt) or an ADX file (.adx). The file is only read."
        panel.prompt = "Compare"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ["adi", "adif", "adx", "txt"].compactMap { UTType(filenameExtension: $0) }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.audit(file: url)
        }
    }

    // Reads the file and works out the changes. The log is read now, so the
    // audit matches what's in it at this moment.
    private func audit(file url: URL) {
        let contacts: [QSO]
        do {
            contacts = try LogImport.read(from: url).contacts
        } catch {
            clearAudit("The file couldn't be read. \(error.localizedDescription)")
            return
        }
        let log = allContacts()
        let found = LogAudit.audit(log: log, file: contacts)
        result = found
        // Checked at the start: only the rows that are pure confirmations.
        checked = Set(found.findings.filter(\.startsChecked).map(\.id))
        source.stringValue = "Compared with \(url.lastPathComponent)."
        summary.stringValue = found.findings.isEmpty
            ? found.summary + " Nothing to change."
            : found.summary + " Check the rows to apply, then choose Apply."
        table.reloadData()
        updateApplyButton()
        if !found.findings.isEmpty { window?.makeFirstResponder(table) }
    }

    // Empties the audit. Apply is off until the next file is compared.
    private func clearAudit(_ message: String) {
        result = nil
        checked = []
        summary.stringValue = message
        table.reloadData()
        updateApplyButton()
    }

    private func updateApplyButton() {
        applyButton.isEnabled = !checked.isEmpty
    }

    // The findings that would change something, in the order listed.
    private var rows: [LogAudit.Finding] { result?.findings ?? [] }

    @objc private func toggle(_ sender: NSButton) {
        guard rows.indices.contains(sender.tag) else { return }
        let id = rows[sender.tag].id
        if sender.state == .on { checked.insert(id) } else { checked.remove(id) }
        updateApplyButton()
        let count = checked.count
        summary.stringValue = "\(count) \(count == 1 ? "change" : "changes") checked. Choose Apply to make them."
    }

    @objc private func applyNow(_ sender: Any?) {
        let chosen = rows.filter { checked.contains($0.id) && $0.canApply }
        guard !chosen.isEmpty else {
            summary.stringValue = "Nothing is checked, so nothing was changed."
            return
        }
        // Anything beyond confirmations: ask again, as the Replace window does
        // for fields that affect awards and uploads.
        if chosen.contains(where: \.affectsAwards) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Change or add \(chosen.count) \(chosen.count == 1 ? "contact" : "contacts")?"
            alert.informativeText = "Some of these change fields, times or add contacts, and those affect awards and uploads. "
                + "The log is backed up first, and Edit > Undo takes the changes back."
            alert.addButton(withTitle: "Apply")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else {
                summary.stringValue = "Nothing was changed."
                return
            }
        }
        do {
            let done = try apply(chosen)
            result = nil
            checked = []
            source.stringValue = "Applied."
            summary.stringValue = "\(done.changed) \(done.changed == 1 ? "contact" : "contacts") changed, "
                + "\(done.added) added. Edit > Undo takes them back. Choose File to compare again."
            table.reloadData()
            updateApplyButton()
        } catch {
            summary.stringValue = error.localizedDescription
        }
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row), let column = tableColumn else { return nil }
        let finding = rows[row]
        let contact = finding.fromFile ?? finding.inLog
        switch column.identifier.rawValue {
        case "apply":
            // Missing-from-file rows can't be applied: no box for them.
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggle(_:)))
            box.tag = row
            box.isEnabled = finding.canApply
            box.state = checked.contains(finding.id) ? .on : .off
            box.setAccessibilityLabel("Apply: \(finding.summary)")
            return box
        case "contact":
            let text = "\(contact?.call ?? ""), \(contact?.utcDateText ?? "") \(contact?.utcClockText ?? "") UTC"
            return label(text, width: column.width)
        default:
            // The change, then why it was found.
            return label("\(finding.summary)\n\(finding.note)", width: column.width)
        }
    }

    private func label(_ text: String, width: CGFloat) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.preferredMaxLayoutWidth = width - 8
        return field
    }
}
