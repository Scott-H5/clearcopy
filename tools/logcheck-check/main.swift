// tools/logcheck-check/main.swift
//
// Checks the log checker (LogCheck.swift): what LoTW and POTA need, on
// contacts made up here. Run it with tools/check-logcheck.sh.

import Foundation

func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { exit(1) } }

func contact(_ fields: [String: String]) -> QSO {
    var qso = QSO(call: fields["call"] ?? "W1AW", timeOn: Date(timeIntervalSince1970: 1_794_666_725))
    for (field, value) in fields where field != "call" { qso[field] = value }
    return qso
}

let complete = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m"])
check(LogCheck.problems(for: complete, service: .lotw).isEmpty, "a complete contact has no LoTW problems")

let noBand = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW"])
check(LogCheck.problems(for: noBand, service: .lotw) == ["No band or frequency."], "no band or frequency is reported")

let freqOnly = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "freq": "14.030"])
check(LogCheck.problems(for: freqOnly, service: .lotw).isEmpty, "a frequency stands in for the band")

let badDate = contact(["call": "W1AW", "qso_date": "2026-11-14", "time_on": "143200", "mode": "CW", "band": "20m"])
check(LogCheck.problems(for: badDate, service: .lotw).isEmpty, "a date and time taken from the contact's moment are never reported as missing")

let noMode = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "band": "20m"])
check(LogCheck.problems(for: noMode, service: .lotw) == ["No mode."], "no mode is reported")

let myParkNoSig = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m",
                           "my_pota_ref": "US-1234"])
check(LogCheck.problems(for: myParkNoSig, service: .pota).isEmpty, "your park with no special interest set is filled in by the export, so it is not reported")

let myParkDone = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m",
                          "my_pota_ref": "US-1234", "my_sig": "POTA", "my_sig_info": "US-1234"])
check(LogCheck.problems(for: myParkDone, service: .pota).isEmpty, "your park with POTA fields set has no POTA problems")

let theirParkNoSig = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m",
                              "pota_ref": "US-5678"])
check(LogCheck.problems(for: theirParkNoSig, service: .pota).isEmpty, "their park with no special interest set is filled in by the export, so it is not reported")
let theirParkOtherSig = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m",
                                 "pota_ref": "US-5678", "sig": "SOTA"])
check(LogCheck.problems(for: theirParkOtherSig, service: .pota).count == 1, "their park with SIG set to SOTA is reported")
let myParkOtherSig = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m",
                              "my_pota_ref": "US-1234", "my_sig": "WWFF"])
check(LogCheck.problems(for: myParkOtherSig, service: .pota).count == 1, "your park with My special interest group set to WWFF is reported")

let noPark = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m"])
check(LogCheck.problems(for: noPark, service: .pota).isEmpty, "a contact with no park has no POTA problems")

let found = LogCheck.problems(in: [complete, noBand, myParkNoSig])
check(found.count == 1 && Set(found.map(\.contact)) == [noBand.id],
      "problems are listed for the contacts that have them, and no others")
check(LogCheck.problems(in: [complete, noBand], for: [.pota]).isEmpty, "only the services asked for are checked")
print("PASS log checker: \(found.count) problems in the sample")

// A contact saved to a log file and loaded back: its date and time come
// from the moment (not from fields), so the check must not report them.
let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("logcheck-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: scratch) }
let logFile = try LogDatabase(fileURL: scratch.appendingPathComponent("Logbook.sqlite"))
var saved = QSO(call: "W4TKI", timeOn: Date(timeIntervalSince1970: 1_794_666_725))
saved["mode"] = "SSB"
saved["band"] = "20m"
try logFile.insert(saved)
let loaded = try LogDatabase(fileURL: scratch.appendingPathComponent("Logbook.sqlite")).loadAll()
check(loaded.count == 1 && LogCheck.problems(for: loaded[0], service: .lotw).isEmpty, "a loaded contact with a good date and time has no LoTW problem")
check(LogCheck.whenText(loaded[0]) == "2026-11-14 14:32 UTC", "a loaded contact's date and time are shown from its moment")
// A stored date or time that isn't a real moment is still a contact: it
// loads with its text, is flagged, is never uploaded, and keeps its text
// when other fields are saved. A correction makes it readable.
let oddFile = FileManager.default.temporaryDirectory.appendingPathComponent("logcheck-odd-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(at: oddFile, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: oddFile) }
let oddPath = oddFile.appendingPathComponent("Logbook.sqlite")
var good = QSO(call: "K1ABC", timeOn: Date(timeIntervalSince1970: 1_794_666_725))
good["mode"] = "SSB"; good["band"] = "20m"
try LogDatabase(fileURL: oddPath).insert(good)
var odd = QSO(call: "W4TKI", timeOn: Date(timeIntervalSince1970: 1_794_666_725))
odd["mode"] = "SSB"; odd["band"] = "20m"
try LogDatabase(fileURL: oddPath).insert(odd)
try Database(url: oddPath).run("UPDATE qso SET qso_date = '2026-11-14', time_on = '14:32' WHERE call = 'W4TKI'")
let reloaded = try LogDatabase(fileURL: oddPath).loadAll()
let w4 = reloaded.first { $0.call == "W4TKI" }
check(reloaded.count == 2, "a contact with an unreadable date still loads")
check(w4?.isReadable == false && w4?.adifDate == "2026-11-14" && w4?.utcClockText == "14:32", "it shows and exports its stored text")
check(LogCheck.problems(for: w4!, service: .lotw).count == 1, "Check Log reports it as a LoTW date or time problem")
check(UploadService.qrzLogbook.toUpload(reloaded, from: "").map(\.call) == ["K1ABC"], "no service uploads it")
let logDB = try LogDatabase(fileURL: oddPath)
var edited = w4!
edited.call = "W4TKI"
edited["comment"] = "saved with text kept"
try logDB.update(edited)
let afterSave = try LogDatabase(fileURL: oddPath).loadAll().first { $0.call == "W4TKI" }
check(afterSave?.adifDate == "2026-11-14" && afterSave?["comment"] == "saved with text kept", "saving another field keeps the stored date text")
var fixed = w4!
fixed.setDateAndTime(adifDate: "20261114", adifTime: "1432")
check(fixed.isReadable && fixed.adifDate == "20261114" && fixed.adifTime == "143200", "a corrected date and time makes the contact readable")
try logDB.update(fixed)
let afterFix = try LogDatabase(fileURL: oddPath).loadAll().first { $0.call == "W4TKI" }
check(afterFix?.isReadable == true && afterFix?.timeOn == Date(timeIntervalSince1970: 1_794_666_720), "the corrected contact is saved and loads readable")
print("ALLDONE")

// The export fills an empty SIG and SIG_INFO from the park fields, and
// leaves a SIG set to something else alone.
let forExport = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m",
                         "pota_ref": "US-5678", "my_pota_ref": "US-1234", "sig": "SOTA"])
check(LogExport.exported(forExport, "sig") == "SOTA" && LogExport.exported(forExport, "sig_info") == "",
      "the export leaves a SIG set to SOTA, and does not put a park into it")
check(LogExport.exported(forExport, "my_sig") == "POTA" && LogExport.exported(forExport, "my_sig_info") == "US-1234",
      "the export writes your park as My special interest group POTA and its reference")
let theirOnly = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "pota_ref": "US-5678"])
check(LogExport.exported(theirOnly, "sig") == "POTA" && LogExport.exported(theirOnly, "sig_info") == "US-5678",
      "the export writes their park as SIG POTA and its reference")
check(LogExport.adif([theirOnly], includeNotes: false).count > 0 && String(decoding: LogExport.adif([theirOnly], includeNotes: false), as: UTF8.self).contains("<SIG:4>POTA"),
      "the ADIF file carries SIG POTA")
// A POTA flag with no park is reported, whichever side it's on. A park
// already in the special interest information counts as known.
let flaggedNoPark = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m", "sig": "POTA"])
check(LogCheck.problems(for: flaggedNoPark, service: .pota).count == 1, "a POTA flag with no park is reported")
let flaggedWithInfo = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m", "sig": "POTA", "sig_info": "US-5678"])
check(LogCheck.problems(for: flaggedWithInfo, service: .pota).isEmpty, "a POTA flag with the park in its information has no problem")
let myFlagNoPark = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m", "my_sig": "POTA"])
check(LogCheck.problems(for: myFlagNoPark, service: .pota).count == 1, "your POTA flag with no park of yours is reported")
print("ALLDONE2")
