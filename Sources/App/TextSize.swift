// TextSize.swift
//
// The text the user chooses: its size (View > Make Text Bigger, Make Text
// Smaller, Standard Text Size, or Settings > Text) and its font face
// (Settings > Text). The choices are kept between launches, and they apply
// to every window, sheets, the log table and the form labels.
//
// How it works. Each control's font is kept as its "base": the font the
// control had before any change. When the size or face changes, each
// control's font is rebuilt from its base, at the chosen size and face. So
// nothing is scaled twice, and changing back to Standard restores exactly
// what the control had. If the code sets a control's font again, the new
// font becomes its base. Text the app draws itself (FieldLabel, the rate
// slider) asks for its font as it's drawn, with font(ofSize:).

import AppKit
import ObjectiveC

enum TextSize {
    // Each step is a quarter larger than the one before. Standard is 1.
    static let scales: [CGFloat] = [1.0, 1.25, 1.5, 1.75]
    static let names = ["Standard", "Larger", "Larger Still", "Largest"]

    // The font faces offered. "" is the Mac's system font, the default.
    // Each is a face every Mac has, chosen for reading on screen.
    static let faces: [(name: String, family: String)] = [
        ("System font", ""),
        ("Helvetica Neue", "Helvetica Neue"),
        ("Arial", "Arial"),
        ("Verdana", "Verdana"),
        ("Georgia", "Georgia"),
    ]

    private static let stepKey = "textSizeStep"
    private static let faceKey = "textFace"

    // The step in use, kept in the app's settings. Anything out of range
    // (a value written by hand, say) is brought back to the nearest step.
    static var step: Int {
        get { min(max(UserDefaults.standard.integer(forKey: stepKey), 0), scales.count - 1) }
        set { UserDefaults.standard.set(min(max(newValue, 0), scales.count - 1), forKey: stepKey) }
    }

    static var scale: CGFloat { scales[step] }

    // The family chosen, or "" for the system font. A family this Mac
    // doesn't have falls back to the system font rather than failing.
    static var family: String {
        get { UserDefaults.standard.string(forKey: faceKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: faceKey) }
    }

    // A font for text the app draws itself, at the current size and face.
    static func font(ofSize size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        fontAt(.systemFont(ofSize: size, weight: weight), size: size * scale)
    }

    static func monospacedFont(ofSize size: CGFloat, weight: NSFont.Weight) -> NSFont {
        .monospacedDigitSystemFont(ofSize: size * scale, weight: weight)
    }

    // The base font at a size, in the chosen face. Bold and italic are kept.
    // Monospaced text (the clock, the rate) keeps its own face, so its digits
    // stay in line. A face the Mac lacks uses the base font at that size.
    private static func fontAt(_ base: NSFont, size: CGFloat) -> NSFont {
        let manager = NSFontManager.shared
        let monospaced = base.isFixedPitch
        guard !family.isEmpty, !monospaced else { return manager.convert(base, toSize: size) }
        let traits = manager.traits(of: base)
        let weight = traits.contains(.boldFontMask) ? 9 : 5
        return manager.font(withFamily: family, traits: traits, weight: weight, size: size)
            ?? manager.convert(base, toSize: size)
    }

    // Keys for the bookkeeping kept on each control. The storage is only
    // used for its address.
    private static var baseKey: UInt8 = 0
    private static var appliedKey: UInt8 = 0

    private static func associated(_ object: AnyObject, _ key: UnsafeRawPointer) -> NSFont? {
        objc_getAssociatedObject(object, key) as? NSFont
    }

    // The font at the current size and face, or nil if it's already right.
    private static func resized(_ font: NSFont?, of object: AnyObject) -> NSFont? {
        guard let font else { return nil }
        // Still the font we set last time? Then the base is the one we kept.
        // If the code has changed it since, the font it set is the new base.
        var base = font
        if let applied = associated(object, &appliedKey), applied.fontName == font.fontName,
           abs(applied.pointSize - font.pointSize) < 0.01, let kept = associated(object, &baseKey) {
            base = kept
        }
        let target = fontAt(base, size: base.pointSize * scale)
        objc_setAssociatedObject(object, &baseKey, base, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        objc_setAssociatedObject(object, &appliedKey, target, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        guard target.fontName != font.fontName || abs(target.pointSize - font.pointSize) > 0.01 else { return nil }
        return target
    }

    // The scale a table's rows were last made for, so rows grow with the text.
    private static var rowScaleKey: UInt8 = 0

    // Sets the text in one view tree to the current size and face. Safe to
    // call again and again: nothing changes if they're already right.
    static func apply(to view: NSView) {
        if let control = view as? NSControl, let font = resized(control.font, of: control) {
            control.font = font
        }
        if let text = view as? NSTextView, let font = resized(text.font, of: text) {
            text.font = font
        }
        if let table = view as? NSTableView {
            // Taller rows for bigger text, so it isn't cut off.
            let last = (objc_getAssociatedObject(table, &rowScaleKey) as? NSNumber).map { CGFloat($0.doubleValue) } ?? 1
            if last != scale {
                table.rowHeight = table.rowHeight / last * scale
                objc_setAssociatedObject(table, &rowScaleKey, NSNumber(value: Double(scale)),
                                         .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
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

    // Applies the size and face to every open window, and redraws what the
    // app draws itself. Called when either is changed.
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
