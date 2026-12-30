// GoalSheet.swift
//
// The sheet that adds or edits a goal (Goals.swift): a name, a target, a
// period (each month or each year), and the filter the goal counts. The
// goal is kept in Settings by StatisticsWindowController, never in the log.
//
// Escape cancels the sheet. A goal with no name, or a target that isn't a
// whole number above zero, isn't saved, and the sheet says why.

import AppKit

@MainActor
final class GoalSheet: NSWindowController {
    private let nameField = NSTextField(string: "")
    private let targetField = NSTextField(string: "")
    private let periodMenu = NSPopUpButton()
    private let filterFields = StatisticsFilterFields(showDates: false)
    private let message = NSTextField(wrappingLabelWithString: "")
    private let existing: Goal?
    private let today: String
    // Called once, when the sheet closes: the goal to keep, or nil if cancelled.
    var onFinish: ((Goal?) -> Void)?

    init(goal: Goal?, today: String) {
        self.existing = goal
        self.today = today
        let window = EscapeWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
                                  styleMask: [.titled], backing: .buffered, defer: false)
        window.title = goal == nil ? "New Goal" : "Edit Goal"
        super.init(window: window)
        build(in: window, goal: goal)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    private func build(in window: NSWindow, goal: Goal?) {
        nameField.setAccessibilityLabel("Goal name")
        nameField.placeholderString = "CW"
        targetField.setAccessibilityLabel("Target, contacts")
        targetField.placeholderString = "25"
        periodMenu.addItems(withTitles: ["Each month", "Each year"])
        periodMenu.setAccessibilityLabel("Period")
        if let goal {
            nameField.stringValue = goal.name
            targetField.stringValue = String(goal.target)
            periodMenu.selectItem(at: goal.period == .month ? 0 : 1)
            filterFields.filter = goal.filter
        }
        message.preferredMaxLayoutWidth = 460
        message.textColor = .systemRed

        let grid = NSGridView(views: [
            [FieldLabel("Name"), nameField],
            [FieldLabel("Target"), targetField],
            [FieldLabel("Period"), periodMenu],
        ] + filterFields.rows)
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8

        let save = NSButton(title: "Save", target: self, action: #selector(save(_:)))
        save.keyEquivalent = "\r"
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let buttons = NSStackView(views: [cancel, save])
        buttons.spacing = 12

        let stack = NSStackView(views: [grid, message, buttons])
        stack.orientation = .vertical
        stack.alignment = .trailing
        stack.spacing = 14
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
        ])
    }

    // Shows the sheet on a window and reports the result when it closes.
    func present(on parent: NSWindow) {
        parent.beginSheet(window!) { [weak self] _ in self?.window?.orderOut(nil) }
    }

    @objc private func save(_ sender: Any?) {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return say("Type a name for the goal, such as CW.") }
        guard let target = Int(targetField.stringValue.trimmingCharacters(in: .whitespaces)), target > 0 else {
            return say("The target is a whole number of contacts above zero, such as 25.")
        }
        let filter = filterFields.filter
        if let problem = Statistics.problem(with: filter) { return say(problem) }
        let goal = Goal(id: existing?.id ?? UUID(), name: name, target: target,
                        period: periodMenu.indexOfSelectedItem == 0 ? .month : .year,
                        filter: filter, created: existing?.created ?? today)
        finish(goal)
    }

    @objc private func cancel(_ sender: Any?) {
        finish(nil)
    }

    private func say(_ text: String) {
        message.stringValue = text
        window?.makeFirstResponder(nameField)
    }

    private func finish(_ goal: Goal?) {
        guard let window, let parent = window.sheetParent else { return }
        parent.endSheet(window, returnCode: goal == nil ? .cancel : .OK)
        onFinish?(goal)
        onFinish = nil
    }
}
