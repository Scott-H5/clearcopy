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
check(LogCheck.problems(for: badDate, service: .lotw).count == 1, "a date that isn't 8 digits is reported")

let noMode = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "band": "20m"])
check(LogCheck.problems(for: noMode, service: .lotw) == ["No mode."], "no mode is reported")

let myParkNoSig = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m",
                           "my_pota_ref": "US-1234"])
check(LogCheck.problems(for: myParkNoSig, service: .pota).count == 2, "your park without POTA in My special interest group and info is reported twice")

let myParkDone = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m",
                          "my_pota_ref": "US-1234", "my_sig": "POTA", "my_sig_info": "US-1234"])
check(LogCheck.problems(for: myParkDone, service: .pota).isEmpty, "your park with POTA fields set has no POTA problems")

let theirParkNoSig = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m",
                              "pota_ref": "US-5678"])
check(LogCheck.problems(for: theirParkNoSig, service: .pota).count == 2, "their park without SIG and SIG_INFO is reported")

let noPark = contact(["call": "W1AW", "qso_date": "20261114", "time_on": "143200", "mode": "CW", "band": "20m"])
check(LogCheck.problems(for: noPark, service: .pota).isEmpty, "a contact with no park has no POTA problems")

let found = LogCheck.problems(in: [complete, noBand, myParkNoSig])
check(found.count == 3 && Set(found.map(\.contact)) == [noBand.id, myParkNoSig.id],
      "problems are listed for the contacts that have them, and no others")
check(LogCheck.problems(in: [complete, noBand], for: [.pota]).isEmpty, "only the services asked for are checked")
print("PASS log checker: \(found.count) problems in the sample")
