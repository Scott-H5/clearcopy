// tools/bulk-check/main.swift
//
// Checks Replace in Log (BulkReplace.swift) on made-up contacts. Run it with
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
print("PASS bulk replace: \(changes.count) change in the sample")
