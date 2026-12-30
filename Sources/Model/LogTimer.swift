// LogTimer.swift
//
// The contact timer (Settings > Logging Form, "Log a contact with": Timer).
// With the timer on, in a form that isn't a contest's: Return in Callsign
// starts the timer, and Command-Return logs the contact. The contact starts
// at the moment the timer was started, and ends at the moment it is logged,
// so its length is real rather than a guess. Without the timer, the start is
// the moment the call was entered (see LogEntryViewController.startTime).
//
// This file holds the parts that need no window, so the checks can test them
// (tools/logtimer-check). Pure Foundation.

import Foundation

enum LogTimer {
    // The start for a contact logged now: when the timer was started for this
    // call. If there's no timer for it (none started, or the call changed),
    // the contact starts now, so it has no length rather than a wrong one.
    static func start(for call: String, timer: (call: String, at: Date)?, now: Date) -> Date {
        guard let timer, timer.call == call, timer.at <= now else { return now }
        return timer.at
    }

    // "14:02", in UTC, as the log and the screen show times.
    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static func clock(_ date: Date) -> String { clockFormatter.string(from: date) }
}
