// tools/audit-check/main.swift
//
// Checks the log audit (LogAudit.swift) on made-up contacts: how a file's
// records are matched to the log, what changes are proposed, which start
// checked, and what applying a finding produces. Run it with
// tools/check-audit.sh. Nothing here reads a real log or a real file.

import Foundation

func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { exit(1) } }

// A UTC moment from "2026-07-01" and "1200" (hhmm).
func moment(_ day: String, _ time: String) -> Date {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HHmm"
    formatter.timeZone = TimeZone(identifier: "UTC")
    return formatter.date(from: "\(day) \(time)")!
}

// A contact on a UTC day and time, with fields (ADIF names, lower case).
func contact(_ call: String, _ day: String, _ time: String = "1200", _ fields: [String: String] = [:]) -> QSO {
    QSO(call: call, timeOn: moment(day, time), fields: fields)
}

// The log's contacts by call, for finding one in a result.
func finding(_ result: LogAudit.Result, _ kind: LogAudit.Kind, call: String) -> LogAudit.Finding? {
    result.findings.first { $0.kind == kind && ($0.fromFile?.call ?? $0.inLog?.call) == call }
}

// 1. A confirmation in the file, not yet in the log: one change, starts checked,
//    and the date is filled in.
do {
    let log = [contact("W1AW", "2026-07-01")]
    let file = [contact("W1AW", "2026-07-01", "1200", ["eqsl_qsl_rcvd": "Y", "eqsl_qslrdate": "20260702"])]
    let result = LogAudit.audit(log: log, file: file)
    let found = finding(result, .matched, call: "W1AW")
    check(found != nil, "a confirmation in the file is matched to the log contact")
    check(found?.changes.map(\.field) == ["eqsl_qsl_rcvd", "eqsl_qslrdate"], "the confirmation and its date are the changes")
    check(found?.startsChecked == true, "a confirmation alone starts checked")
    check(found?.affectsAwards == false, "a confirmation does not count as affecting awards")
    let updated = found.flatMap(LogAudit.updated)
    check(updated?["eqsl_qsl_rcvd"] == "Y" && updated?["eqsl_qslrdate"] == "20260702",
          "applying it sets the status and date in the log's copy")
    check(result.toConfirm == 1, "the summary counts one to confirm")
}

// 2. A different band: a field change, which starts unchecked and affects awards.
do {
    let log = [contact("K1ABC", "2026-07-02", "1400", ["band": "20m"])]
    let file = [contact("K1ABC", "2026-07-02", "1400", ["band": "17M"])]
    let result = LogAudit.audit(log: log, file: file)
    let found = finding(result, .matched, call: "K1ABC")
    check(found?.changes.first?.sentence == "Band 20m in the log, 17M in the file", "a band difference is said in words")
    check(found?.startsChecked == false, "a field difference starts unchecked")
    check(found?.affectsAwards == true, "a field difference is marked as affecting awards")
    check(LogAudit.updated(found!)?["band"] == "17M", "applying it takes the file's band")
}

// 3. The same band in different case, and grid text with a space: agree, nothing to change.
do {
    let log = [contact("N2XYZ", "2026-07-03", "0900", ["band": "20m", "gridsquare": "FN31"])]
    let file = [contact("N2XYZ", "2026-07-03", "0900", ["band": "20M", "gridsquare": "fn31 "])]
    let result = LogAudit.audit(log: log, file: file)
    check(result.findings.isEmpty && result.agreed == 1, "the same values in other case or with a space agree")
}

// 4. A time within 5 minutes is the same contact, and agrees.
do {
    let log = [contact("W9QQ", "2026-07-04", "1200")]
    let file = [contact("W9QQ", "2026-07-04", "1204")]
    let result = LogAudit.audit(log: log, file: file)
    check(result.agreed == 1 && result.findings.isEmpty, "a time 4 minutes off is the same contact")
}

// 5. The same call on the same day, 10 minutes off: a time difference, unchecked,
//    and applying it takes the file's time.
do {
    let log = [contact("F5JWH", "2020-04-18", "1718")]
    let file = [contact("F5JWH", "2020-04-18", "1708")]
    let result = LogAudit.audit(log: log, file: file)
    let found = finding(result, .timeDiffers, call: "F5JWH")
    check(found != nil, "a time 10 minutes off on the same day is a time difference")
    check(found?.changes.first?.sentence == "Time 17:18 in the log, 17:08 in the file", "the time difference is said in words")
    check(found?.startsChecked == false, "a time difference starts unchecked")
    check(LogAudit.updated(found!)?.utcClockText == "17:08", "applying it takes the file's time")
}

// 6. A call in the file the log has nowhere: a new contact, to add as it is.
do {
    let log = [contact("W1AW", "2026-07-01")]
    let file = [contact("DL2OE", "1999-05-09", "2011", ["band": "17m", "mode": "CW"])]
    let result = LogAudit.audit(log: log, file: file)
    let found = finding(result, .newInFile, call: "DL2OE")
    check(found != nil && found?.canApply == true, "a contact only in the file is offered to add")
    check(found?.note == "The log has no contact with this call.", "the note says the call is not in the log at all")
    check(LogAudit.updated(found!) == nil, "a new contact is added, not changed in place")
}

// 7. The same call, but on another day: new, and the note says so.
do {
    let log = [contact("WA1WCC", "2019-03-03", "2022")]
    let file = [contact("WA1WCC", "2011-01-27", "2018")]
    let result = LogAudit.audit(log: log, file: file)
    let found = finding(result, .newInFile, call: "WA1WCC")
    check(found?.note == "The log has this call, but not on this day or at this time.", "the note says the call is in the log on other days")
}

// 8. A contact the log has confirmed, that the file has no record of: reported, never changed.
do {
    let log = [contact("W4VOA", "2025-12-16", "1737", ["eqsl_qsl_rcvd": "Y"]), contact("N8LR", "2020-11-01", "0015")]
    let file = [contact("K2MZ", "2026-01-03", "1456", ["eqsl_qsl_rcvd": "Y"])]
    let result = LogAudit.audit(log: log, file: file)
    let missing = finding(result, .missingFromFile, call: "W4VOA")
    check(missing != nil, "a confirmed log contact the file lacks is reported")
    check(missing?.canApply == false && LogAudit.updated(missing!) == nil, "a missing-from-file finding changes nothing")
    check(finding(result, .missingFromFile, call: "N8LR") == nil, "an unconfirmed log contact is not reported")
}

// 9. A file from one source says nothing about another source's confirmations.
do {
    let log = [contact("W4VOA", "2025-12-16", "1737", ["eqsl_qsl_rcvd": "Y"])]
    let file = [contact("K2MZ", "2026-01-03", "1456", ["lotw_qsl_rcvd": "Y"])]
    let result = LogAudit.audit(log: log, file: file)
    check(result.missingFromFile == 0, "an eQSL confirmation is not reported missing from a LoTW file")
}

// 10. The closest time wins, and one log contact matches one record only.
do {
    let log = [contact("G3ABC", "2026-07-05", "1200"), contact("G3ABC", "2026-07-05", "1203")]
    let file = [contact("G3ABC", "2026-07-05", "1204", ["eqsl_qsl_rcvd": "Y"])]
    let result = LogAudit.audit(log: log, file: file)
    let found = finding(result, .matched, call: "G3ABC")
    check(found?.inLog?.utcClockText == "12:03", "the file's record matches the closest log time")
    check(result.missingFromFile == 0 && result.findings.count == 1, "the other log contact is not matched or reported")
    let twice = LogAudit.audit(log: [contact("G3ABC", "2026-07-05", "1200")],
                              file: [contact("G3ABC", "2026-07-05", "1200"), contact("G3ABC", "2026-07-05", "1200")])
    check(twice.agreed == 1 && twice.newInFile == 1, "two file records for one log contact: the second is new")
}

// 11. A blank field in the log takes the file's value (unchecked).
do {
    let log = [contact("VK2ABC", "2026-07-06", "0800")]
    let file = [contact("VK2ABC", "2026-07-06", "0800", ["name": "Sam"])]
    let result = LogAudit.audit(log: log, file: file)
    let found = finding(result, .matched, call: "VK2ABC")
    check(found?.changes.first?.sentence == "Name blank in the log, Sam in the file", "a blank log field is filled from the file, unchecked")
    check(found?.startsChecked == false, "a filled-in field starts unchecked")
}

// 12. An older confirmation date in the log is never overwritten.
do {
    let log = [contact("ZL1XX", "2026-07-07", "1000", ["eqsl_qsl_rcvd": "Y", "eqsl_qslrdate": "20200101"])]
    let file = [contact("ZL1XX", "2026-07-07", "1000", ["eqsl_qsl_rcvd": "Y", "eqsl_qslrdate": "20260707"])]
    let result = LogAudit.audit(log: log, file: file)
    check(result.agreed == 1 && result.findings.isEmpty, "an already-confirmed log contact keeps its older date")
}

// 13. The summary reads in plain words.
do {
    let log = [contact("W1AW", "2026-07-01")]
    let file = [contact("W1AW", "2026-07-01", "1200", ["eqsl_qsl_rcvd": "Y"]), contact("K1ABC", "2026-07-02")]
    let result = LogAudit.audit(log: log, file: file)
    check(result.summary == "The file has 2 records, the log 1 contact. 1 contact to confirm. 1 contact not in the log. 0 contacts already agree.",
          "the summary counts what it found")
}

// 14. A contact that needs a confirmation and a field change is two rows: the
//     confirmation row starts checked, the field row doesn't, and applying both
//     changes the contact once with both.
do {
    let log = [contact("W2AAA", "2026-07-08", "1000", ["band": "20m"])]
    let file = [contact("W2AAA", "2026-07-08", "1000", ["band": "17M", "eqsl_qsl_rcvd": "Y"])]
    let result = LogAudit.audit(log: log, file: file)
    let rows = result.findings.filter { $0.inLog?.call == "W2AAA" }
    check(rows.count == 2, "a confirmation and a field change are two rows")
    check(rows.first(where: { $0.changes.first?.isConfirmation == true })?.startsChecked == true,
          "the confirmation row starts checked")
    check(rows.first(where: { $0.changes.first?.isConfirmation == false })?.startsChecked == false,
          "the field row starts unchecked")
    let applied = LogAudit.updates(for: rows)
    check(applied.count == 1 && applied[0]["band"] == "17M" && applied[0]["eqsl_qsl_rcvd"] == "Y",
          "applying both rows saves the contact once, with both changes")
    let onlyConfirm = LogAudit.updates(for: rows.filter(\.startsChecked))
    check(onlyConfirm.first?["band"] == "20m" && onlyConfirm.first?["eqsl_qsl_rcvd"] == "Y",
          "applying only the confirmation leaves the band alone")
}

// 15. A blank RST in the log is not a difference; a filled RST differing is.
do {
    let log = [contact("W3BBB", "2026-07-09", "1100", ["rst_sent": ""])]
    let file = [contact("W3BBB", "2026-07-09", "1100", ["rst_sent": "599"])]
    check(LogAudit.audit(log: log, file: file).agreed == 1, "a blank RST in the log is not a difference")
    let other = [contact("W3BBB", "2026-07-09", "1100", ["rst_sent": "559"])]
    let logged = [contact("W3BBB", "2026-07-09", "1100", ["rst_sent": "599"])]
    check(LogAudit.audit(log: logged, file: other).findings.count == 1, "a different RST in the log is a difference")
}

// 16. A grid the log has in more detail keeps it; a shorter file grid is not a change.
do {
    let log = [contact("W4CCC", "2026-07-10", "1200", ["gridsquare": "EN63ud"])]
    let file = [contact("W4CCC", "2026-07-10", "1200", ["gridsquare": "EN63"])]
    check(LogAudit.audit(log: log, file: file).agreed == 1, "a more detailed grid in the log is kept")
}

// 17. Dates from ADIF are read as 2019-01-18; other text is shown as it is.
check(LogAudit.spokenADIFDate("20190118") == "2019-01-18", "an ADIF date is shown as yyyy-mm-dd")
check(LogAudit.spokenADIFDate("2019") == "2019", "a short date is shown as it is")

print("ALLDONE")
