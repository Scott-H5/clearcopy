// TextSize.swift
//
// The text size the user chooses: View > Make Text Bigger, Make Text
// Smaller and Standard Text Size. The choice is kept between launches, and
// it applies to every window, sheets and the log table included. Bigger
// text helps anyone who finds small type hard to read, sighted or not.
//
// How it works. Most controls take their font from the system. Each time a
// window is updated, apply(to:) walks its controls and sets each font to
// the current size, scaled from the size the control had before. Each
// control remembers the scale it was last set to, so scaling never happens
// twice. Text the app draws itself (FieldLabel, the rate slider) asks for
// its font as it's drawn, with font(ofSize:).

import AppKit
import ObjectiveC

enum TextSize {
    // Each step is a quarter larger than the one before. Standard is 1.
    static let scales: [CGFloat] = [1.0, 1.25, 1.5, 1.75]
    static let names = ["Standard", "Larger", "Larger Still", "Largest"]

    private static let stepKey = "textSizeStep"

    // The step in use, kept in the app's settings. Anything out of range
    // (a value written by hand, say) is brought back to the nearest step.
    static var step: Int {
        get { min(max(UserDefaults.standard.integer(forKey: stepKey), 0), scales.count - 1) }
        set { UserDefaults.standard.set(min(max(newValue, 0), scales.count - 1), forKey: stepKey) }
    }

    static var scale: CGFloat { scales[step] }

    // A font for text the app draws itself, at the current size.
    static func font(ofSize size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size * scale, weight: weight)
    }

    static func monospacedFont(ofSize size: CGFloat, weight: NSFont.Weight) -> NSFont {
        .monospacedDigitSystemFont(ofSize: size * scale, weight: weight)
    }

    // Keys for the bookkeeping kept on each control. The storage is only
    // used for its address.
    private static var scaleKey: UInt8 = 0
    private static var sizeKey: UInt8 = 0

    // The scale a control's font was last set to. 1 if it's never been set.
    private static func lastScale(of object: AnyObject) -> CGFloat {
        (objc_getAssociatedObject(object, &scaleKey) as? NSNumber).map { CGFloat($0.doubleValue) } ?? 1
    }

    private static func remember(scale value: CGFloat, of object: AnyObject) {
        objc_setAssociatedObject(object, &scaleKey, NSNumber(value: Double(value)), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    // The point size we last set the font to, or nil if we never have.
    private static func appliedSize(of object: AnyObject) -> CGFloat? {
        (objc_getAssociatedObject(object, &sizeKey) as? NSNumber).map { CGFloat($0.doubleValue) }
    }

    private static func remember(size value: CGFloat, of object: AnyObject) {
        objc_setAssociatedObject(object, &sizeKey, NSNumber(value: Double(value)), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    // The font at the current size, or nil if it's already there. If the
    // code set the font again since we last did, the new font counts as
    // unscaled, so it's scaled from its own size.
    private static func resized(_ font: NSFont?, of object: AnyObject) -> NSFont? {
        guard let font else { return nil }
        var last: CGFloat = 1
        if let applied = appliedSize(of: object), abs(applied - font.pointSize) < 0.01 {
            last = lastScale(of: object)
        }
        let newSize = font.pointSize / last * scale
        remember(scale: scale, of: object)
        remember(size: newSize, of: object)
        guard abs(newSize - font.pointSize) > 0.01 else { return nil }
        return NSFontManager.shared.convert(font, toSize: newSize)
    }

    // Sets the text in one view tree to the current size. Safe to call
    // again and again: nothing changes if the size is already right.
    static func apply(to view: NSView) {
        if let control = view as? NSControl, let font = resized(control.font, of: control) {
            control.font = font
        }
        if let text = view as? NSTextView, let font = resized(text.font, of: text) {
            text.font = font
        }
        if let table = view as? NSTableView {
            // Taller rows for bigger text, so it isn't cut off.
            let last = lastScale(of: table)
            if last != scale {
                table.rowHeight = table.rowHeight / last * scale
                remember(scale: scale, of: table)
            }
            for column in table.tableColumns {
                if let cell = column.dataCell as? NSCell, let font = resized(cell.font, of: cell) {
                    cell.font = font
                }
            }
        }
        if let label = view as? FieldLabel {
            label.textSizeMayHaveChanged()
        }
        for subview in view.subviews {
            apply(to: subview)
        }
    }

    // Applies the size to every open window, and redraws what the app draws
    // itself. Called when the size is changed from the menu.
    static func applyToAllWindows() {
        for window in NSApp.windows {
            guard let content = window.contentView else { continue }
            apply(to: content)
            redraw(content)
        }
    }

    private static func redraw(_ view: NSView) {
        view.needsDisplay = true
        for subview in view.subviews { redraw(subview) }
    }
}
