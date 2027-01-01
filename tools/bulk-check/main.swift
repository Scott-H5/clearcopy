// tools/bulk-check/main.swift
//
// Checks Change Many Contacts (BulkReplace.swift) on made-up contacts. Run it with
// tools/check-bulk.sh.

import Foundation

func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { exit(1) } }

func contact(_ fields: [String: String]) -> QSO {
    var qso = QSO(call: fields["call"] ?? "W1AW", timeOn: Date(timeIntervalSince1970: 1_794_666_725))
    for (field, value) in fields where field != "call" { qso[field] = value }
    return qso
}

let a = contact(["call": "W1AW", "name": "Hiram Percy", "comment": "Field Day in Newington"])
let b = contact(["call": "W1AWX", "name": "hiram", "comment": ""])
let c = contact(["call": "K1ABC", "name": "Sam"])
let all = [a, b, c]

// Whole-field matching: only the exact value changes, ignoring case and ends.
var whole = BulkReplace.Rule(field: "name", find: "Hiram", replacement: "Hiram Percy", wholeField: true)
check(BulkReplace.replaced("hiram", with: whole) == "Hiram Percy", "a whole field matches ignoring case")
check(BulkReplace.replaced("Hiram Percy", with: whole) == nil, "a longer value doesn't match a whole-field rule")
whole.find = "  hiram  "
check(BulkReplace.replaced("Hiram", with: whole) == "Hiram Percy", "spaces at the ends of the text to find are ignored")

// Part of a field: every place, ignoring case.
let part = BulkReplace.Rule(field: "comment", find: "field day", replacement: "Field Day", wholeField: false)
check(BulkReplace.replaced("Field Day in field day", with: part) == "Field Day in Field Day", "every place in a field is changed")
check(BulkReplace.replaced("nothing here", with: part) == nil, "a field without the text is left alone")

// Changes list the contacts, with the old and new text, and touch no others.
let rule = BulkReplace.Rule(field: "name", find: "Sam", replacement: "Samuel", wholeField: true)
let changes = BulkReplace.changes(in: all, rule: rule)
check(changes.count == 1 && changes[0].contact == c.id && changes[0].old == "Sam" && changes[0].new == "Samuel",
      "the changes name the one contact, its old text and its new text")

// Apply returns the changed contacts, with their new text.
let applied = BulkReplace.apply(BulkReplace.Rule(field: "name", find: "hiram", replacement: "H. Percy", wholeField: true), to: all)
check(applied.count == 1 && applied[0].id == b.id && applied[0]["name"] == "H. Percy", "apply changes only the matching contact")

// A call sign that isn't one is refused, and nothing changes.
let badCall = BulkReplace.Rule(field: "call", find: "W1AW", replacement: "not a call!", wholeField: true)
check(BulkReplace.problem(with: badCall) != nil, "a replacement callsign that isn't valid is refused")
check(BulkReplace.changes(in: all, rule: badCall).isEmpty, "a refused rule changes nothing")

// Empty text to find, same text, and fields outside the list are refused.
check(BulkReplace.problem(with: BulkReplace.Rule(field: "name", find: " ", replacement: "x", wholeField: true)) != nil,
      "empty text to find is refused")
check(BulkReplace.problem(with: BulkReplace.Rule(field: "name", find: "Sam", replacement: "sam", wholeField: true)) != nil,
      "same text, ignoring case, is refused")
check(BulkReplace.problem(with: BulkReplace.Rule(field: "band", find: "20m", replacement: "40m", wholeField: true)) != nil,
      "a field outside the list is refused")
// Protected fields: refused unless the user has asked for them, then checked for the value.
let band = BulkReplace.Rule(field: "band", find: "20m", replacement: "15m", wholeField: true)
check(BulkReplace.problem(with: band) != nil, "a protected field is refused unless it's asked for")
var asked = band
asked.allowProtected = true
check(BulkReplace.problem(with: asked) == nil, "a protected field goes ahead once it's asked for")
check(BulkReplace.changes(in: [contact(["call": "W1AW", "band": "20m"])], rule: asked).count == 1,
      "a band change is found in a contact on 20 meters")
var badBand = asked
badBand.replacement = "15 meters"
check(BulkReplace.problem(with: badBand) != nil, "a band that isn't in the list is refused")
var badDate = asked
badDate = BulkReplace.Rule(field: "qso_date", find: "20261114", replacement: "2026-11-14", wholeField: true, allowProtected: true)
check(BulkReplace.problem(with: badDate) != nil, "a date that isn't eight digits is refused")
var freq = BulkReplace.Rule(field: "freq", find: "14.020", replacement: "21.020", wholeField: true, allowProtected: true)
check(BulkReplace.problem(with: freq) == nil, "a frequency in MHz is accepted")
check(BulkReplace.warning(for: "band") != nil, "a band change comes with a warning")
// Format fixes: dates and times with one clear reading become ADIF's form.
let fix = BulkReplace.Rule(field: "qso_date", find: "", replacement: "", wholeField: true, allowProtected: true, fixesFormat: true)
check(BulkReplace.replaced("2026-11-14", with: fix) == "20261114", "a dash date becomes eight digits")
check(BulkReplace.replaced("2026/1/4", with: fix) == "20260104", "a slash date with one-digit month and day is padded")
check(BulkReplace.replaced("20261114", with: fix) == nil, "a date already in ADIF's form is left alone")
check(BulkReplace.replaced("11/12/2026", with: fix) == nil, "a day-first or month-first date is left alone")
check(BulkReplace.replaced("2026-02-30", with: fix) == nil, "a date that isn't a real day is left alone")
let timeFix = BulkReplace.Rule(field: "time_on", find: "", replacement: "", wholeField: true, allowProtected: true, fixesFormat: true)
check(BulkReplace.replaced("14:32", with: timeFix) == "1432", "a colon time becomes four digits")
check(BulkReplace.replaced("14:32:05", with: timeFix) == "143205", "a time with seconds keeps them")
check(BulkReplace.replaced("1432Z", with: timeFix) == "1432", "a time with Z is changed to plain digits")
check(BulkReplace.replaced("14:32 UTC", with: timeFix) == "1432", "a time with UTC is changed to plain digits")
check(BulkReplace.replaced("9:05", with: timeFix) == "0905", "a one-digit hour is padded")
check(BulkReplace.replaced("1432", with: timeFix) == nil, "a time already in ADIF's form is left alone")
check(BulkReplace.replaced("25:00", with: timeFix) == nil, "an hour past 23 is left alone")
check(BulkReplace.replaced("2pm", with: timeFix) == nil, "a time in words is left alone")
check(BulkReplace.problem(with: fix) == nil, "a date fix is allowed once the protected fields are shown")
check(BulkReplace.problem(with: BulkReplace.Rule(field: "qso_date", find: "", replacement: "", wholeField: true, fixesFormat: true)) != nil, "a date fix needs the protected fields shown")
check(BulkReplace.problem(with: BulkReplace.Rule(field: "name", find: "", replacement: "", wholeField: true, allowProtected: true, fixesFormat: true)) != nil, "a format fix is refused for a field that isn't a date or time")
// A loaded contact keeps its date and time as a moment, so they are always
// in ADIF's form: a format fix has nothing to change in it (stored values
// that aren't in that form are not loaded at all).
let messy = [contact(["call": "N1AAA"]), contact(["call": "N2BBB"])]
check(BulkReplace.apply(fix, to: messy).isEmpty, "a format fix changes nothing in contacts already in ADIF's form")
check(BulkReplace.unfixableCount(in: messy, field: "qso_date") == 0, "no loaded date is left unclear")
check(BulkReplace.unfixableCount(in: messy, field: "time_on") == 0, "no loaded time is left unclear")
// Find and replace reads and writes the date through the moment, so a date change is real.
let dateRule = BulkReplace.Rule(field: "qso_date", find: "20261114", replacement: "20261115", wholeField: true, allowProtected: true)
check(BulkReplace.changes(in: messy, rule: dateRule).map(\.old) == ["20261114", "20261114"], "a date replacement finds the date in the moment")
let moved = BulkReplace.apply(dateRule, to: messy)
check(moved.count == 2 && moved.allSatisfy { $0.adifDate == "20261115" && $0.adifTime == "143205" }, "a date replacement moves the contact's moment, keeping its time")
let badDay = BulkReplace.Rule(field: "qso_date", find: "20261114", replacement: "20261330", wholeField: true, allowProtected: true)
check(BulkReplace.problem(with: badDay) != nil, "a date replacement that isn't a real day is refused before the preview")
print("PASS bulk replace: \(changes.count) change in the sample")
