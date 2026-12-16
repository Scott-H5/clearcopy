// TextSettingsViewController.swift
//
// Settings > Text (the last section but WSJT-X): how big the text is and
// which font it uses. The same size is in View > Make Text Bigger and Make
// Text Smaller, and both change one setting (TextSize.swift), so the menu and
// this pane always agree.
//
// Why only a size and a font face? Those change how everything reads without
// moving a field, so the Tab order, the layout and VoiceOver's order stay as
// they are. Moving fields around would change all three, so it isn't offered.

import AppKit

@MainActor
final class TextSettingsViewController: NSViewController {
    private let sizeMenu = NSPopUpButton()
    private let faceMenu = NSPopUpButton()

    var firstControl: NSView { sizeMenu }

    override func loadView() {
        let heading = NSTextField(labelWithString: "Text")
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 1)
        let note = NSTextField(wrappingLabelWithString:
            "Bigger text is easier to read, and every window follows it. The log table shows fewer columns at "
            + "the larger sizes: widen the window, or hide columns in Log Columns. View > Make Text Bigger and Make "
            + "Text Smaller (Command-= and Command--) change the size too.")
        note.preferredMaxLayoutWidth = 520

        sizeMenu.addItems(withTitles: TextSize.names)
        sizeMenu.setAccessibilityLabel("Text size")
        sizeMenu.target = self
        sizeMenu.action = #selector(sizeChosen(_:))

        faceMenu.addItems(withTitles: TextSize.faces.map(\.name))
        faceMenu.setAccessibilityLabel("Font")
        faceMenu.target = self
        faceMenu.action = #selector(faceChosen(_:))

        sizeMenu.selectItem(at: TextSize.step)
        faceMenu.selectItem(at: TextSize.faces.firstIndex { $0.family == TextSize.family } ?? 0)

        let grid = NSGridView(views: [[FieldLabel("Text size"), sizeMenu],
                                      [FieldLabel("Font"), faceMenu]])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        grid.rowAlignment = .firstBaseline
        sizeMenu.nextKeyView = faceMenu

        let stack = NSStackView(views: [heading, note, grid])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        view = stack
    }

    @objc private func sizeChosen(_ sender: NSPopUpButton) {
        TextSize.step = sizeMenu.indexOfSelectedItem
        TextSize.applyToAllWindows()
        Speaker.announce("Text size: \(TextSize.names[TextSize.step]).")
    }

    @objc private func faceChosen(_ sender: NSPopUpButton) {
        let face = TextSize.faces[max(0, faceMenu.indexOfSelectedItem)]
        TextSize.family = face.family
        TextSize.applyToAllWindows()
        Speaker.announce("Font: \(face.name).")
    }
}
