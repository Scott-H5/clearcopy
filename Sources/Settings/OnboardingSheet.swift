// OnboardingSheet.swift
//
// A short welcome for a new user, shown once after the station sheet
// (FirstRunSheet.swift), and again at any time from Help > Welcome to
// Clearcopy. It points to the three places that shape the logging form:
// Logging Form, Log Columns and Profiles. Each button opens that section of
// Settings, so the choices are shown where they are rather than only
// described.
//
// The sheet is a window of its own, not a sheet attached to the log, so it
// can be read and closed like any other window (see FirstRunSheet for why).

import AppKit

@MainActor
final class OnboardingSheet: NSObject {
    // Kept alive while the window is open, since nothing else refers to it.
    private static var showing: OnboardingSheet?

    // The Settings sections the buttons open, in the order they're shown.
    private static let sections = ["Logging Form", "Log Columns", "Profiles"]

    private let panel = EscapePanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 300),
                                styleMask: [.titled, .closable], backing: .buffered, defer: false)
    // Opens a section of Settings by its name in the sidebar.
    private var openSection: ((String) -> Void)?

    // Shows the welcome. `openSection` is given a section's name when its button is chosen.
    static func show(openSection: @escaping (String) -> Void) {
        let made = OnboardingSheet()
        made.openSection = openSection
        showing = made
        made.present()
    }

    // The window's contents, built but not shown (for
    // tools/screen-size-check).
    static func contentsForChecks() -> NSView { OnboardingSheet().build() }

    private func present() {
        panel.title = "Welcome to Clearcopy"
        panel.contentView = build()
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.contentView)
    }

    private func build() -> NSView {
        let heading = NSTextField(labelWithString: "Welcome to Clearcopy")
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 2)
        let intro = wrapping("Clearcopy starts with a basic logging form and log columns. You can change them to "
            + "suit how you operate, now or later from Settings.")

        let explanations = [
            "Choose the fields on the form, move each one up or down, and choose which ones are Tab stops.",
            "Choose the columns in the log, and their order.",
            "A profile keeps its own form, columns and station details, for a style such as Portable or Field Day. "
                + "Switch profiles with Option-Command-1 to 9.",
        ]
        var rows: [NSView] = [heading, intro]
        for (index, name) in Self.sections.enumerated() {
            let button = NSButton(title: "Open \(name)…", target: self, action: #selector(openChosen(_:)))
            button.tag = index
            button.setAccessibilityLabel("Open \(name) settings")
            rows.append(wrapping(explanations[index]))
            rows.append(button)
        }

        let done = NSButton(title: "Done", target: self, action: #selector(done(_:)))
        done.keyEquivalent = "\r"
        rows.append(done)

        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let view = NSView()
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            view.widthAnchor.constraint(equalToConstant: 440),
        ])
        view.layoutSubtreeIfNeeded()
        return view
    }

    // Text that wraps within the window's width, for a 440-point window.
    private func wrapping(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.preferredMaxLayoutWidth = 400
        return label
    }

    @objc private func openChosen(_ sender: NSButton) {
        guard Self.sections.indices.contains(sender.tag) else { return }
        openSection?(Self.sections[sender.tag])
    }

    @objc private func done(_ sender: Any?) {
        panel.orderOut(nil)
        Self.showing = nil
    }
}
