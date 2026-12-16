// EscapeWindow.swift
//
// Windows that Escape closes. Escape is sent to a window as "cancel", and a
// plain window ignores it. These subclasses close on it, as every window
// should, so nobody has to find a Close button first. Use them for windows
// that have no other use for Escape (the log itself, and sheets that cancel
// on Escape, keep their own behaviour).

import AppKit

final class EscapeWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { close() }
}

final class EscapePanel: NSPanel {
    override func cancelOperation(_ sender: Any?) { close() }
}
