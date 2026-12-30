// LogEntryViewController+Timer.swift
//
// The contact timer in the logging form (Settings > Logging Form, Timer; see
// Sources/Model/LogTimer.swift for the times). It applies to forms that aren't
// a contest's: a contest form has a Contest field, and logs on Return as it
// always has. Return in Callsign starts the timer and moves on to the
// exchange; Command-Return logs, which also ends the timer. Escape clears it.

import AppKit

extension LogEntryViewController {
    // The timer is in use: its setting is on, and this form isn't a contest's.
    var timerInUse: Bool {
        Settings.logTimer && !formChoices.contains { $0.adif == "contest_id" }
    }

    // Plain Return logs only when Command-Return is the key (the timer, or the Logging Form setting).
    var commandReturnOnlyHere: Bool {
        timerInUse || Settings.logWithCommandReturnOnly
    }

    // Return in Callsign with the timer on: start the timer for this call, then move to the next field.
    func startTimer() {
        let call = Callsign.normalized(callsignField.stringValue)
        guard Callsign.looksValid(call) else {
            focusCallsign()
            Speaker.announce(call.isEmpty ? "Enter a callsign first." : "Callsign not valid.")
            return
        }
        let now = Date()
        timer = (call, now)
        showTimer()
        Speaker.announce("Timer started at \(LogTimer.clock(now)) UTC. Command-Return logs the contact.")
        // Moving on leaves Callsign, which runs the lookup and dupe check as usual.
        view.window?.selectNextKeyView(callsignField)
    }

    // Shows the timer under the lookup line, or hides the line when there's no timer.
    func showTimer() {
        guard let timer else {
            timerLabel.stringValue = ""
            timerLabel.isHidden = true
            return
        }
        timerLabel.stringValue = "Timer started at \(LogTimer.clock(timer.at)) UTC for "
            + "\(Callsign.spoken(timer.call)). Command-Return logs the contact."
        timerLabel.isHidden = false
    }

    // A timer is for one call. If Callsign now holds another, the timer is dropped.
    func timerCallChanged(to call: String) {
        guard let timer, timer.call != call else { return }
        self.timer = nil
        showTimer()
    }
}
