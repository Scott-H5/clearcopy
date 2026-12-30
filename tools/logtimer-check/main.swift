// tools/logtimer-check/main.swift
//
// Checks the contact timer's start times (Sources/Model/LogTimer.swift) on
// made-up times. Run it with tools/check-logtimer.sh.

import Foundation

func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { exit(1) } }

let base = Date(timeIntervalSince1970: 1_790_000_000)   // a fixed moment
let started = (call: "W1AW/5", at: base)

check(LogTimer.start(for: "W1AW/5", timer: started, now: base.addingTimeInterval(120)) == base,
      "a timer started for the call gives the contact its start")
check(LogTimer.start(for: "K1ABC", timer: started, now: base.addingTimeInterval(120))
      == base.addingTimeInterval(120), "a timer for another call gives no start, so the contact starts now")
check(LogTimer.start(for: "W1AW/5", timer: nil, now: base.addingTimeInterval(120))
      == base.addingTimeInterval(120), "no timer started gives the contact its logging time")
check(LogTimer.start(for: "W1AW/5", timer: (call: "W1AW/5", at: base.addingTimeInterval(300)),
                     now: base.addingTimeInterval(120)) == base.addingTimeInterval(120),
      "a timer started after now is not used")
check(LogTimer.clock(base) == "14:13", "a clock shows hours and minutes in UTC")

print("ALLDONE")
