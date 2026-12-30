// tools/statistics-check/main.swift
//
// Checks the statistics counting, goals and export (Statistics.swift,
// Goals.swift, StatisticsExport.swift) on made-up contacts. Run it with
// tools/check-statistics.sh.

import Foundation

func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { exit(1) } }

// A contact on a UTC day ("2026-07-15"), at noon unless a time ("hhmm") is given.
func contact(_ call: String, on day: String, time: String = "1200", _ fields: [String: String] = [:]) -> QSO {
    let base = Statistics.day(day)!
    let hours = Double(time.prefix(2))!, minutes = Double(time.suffix(2))!
    var qso = QSO(call: call, timeOn: base.addingTimeInterval(hours * 3600 + minutes * 60))
    qso["qso_date"] = day.replacingOccurrences(of: "-", with: "")
    qso["time_on"] = time
    for (field, value) in fields { qso[field] = value }
    return qso
}

// A stand-in for cty.dat: VK calls are in Australia, nothing else is known.
func lookup(_ call: String) -> Country? {
    call.hasPrefix("VK") ? Country(name: "Australia", prefix: "VK", continent: "OC") : nil
}

let log = [
    contact("W1AW", on: "2026-06-30", time: "2359", ["mode": "CW", "band": "20m", "state": "CT"]),
    contact("W1AW", on: "2026-07-01", time: "0000", ["mode": "CW", "band": "20m", "state": "CT"]),
    contact("K1ABC", on: "2026-07-05", ["mode": "SSB", "band": "40m", "state": "ct", "country": "United States"]),
    contact("K1ABC", on: "2026-07-05", ["mode": "ssb", "band": "40m", "state": "MA"]),
    contact("VK2XYZ", on: "2026-07-10", ["mode": "FT8", "band": "20m", "gridsquare": "QF56ab"]),
    contact("DL1ABC", on: "2026-07-12", ["mode": "CW", "band": "15m", "contest_id": "CQ-WW-CW", "gridsquare": "JN48"]),
    contact("W1AW", on: "2026-07-31", time: "2359", ["mode": "CW", "band": "20m", "state": "CT"]),
    contact("N0ME", on: "2026-08-01", ["mode": "RTTY", "band": "80m"]),
    contact("W1AW", on: "2026-08-02", ["mode": "PSK31", "band": "80m", "state": "CT"]),
]

// MARK: - Dates

check(Statistics.day("2026-07-01") != nil, "a real date is accepted")
check(Statistics.day("2026-02-30") == nil, "a date that doesn't exist is refused")
check(Statistics.day("2026-7-1") == nil, "a date without two-digit month and day is refused")
check(Statistics.problem(with: Statistics.Filter(from: "2026-13-01")) != nil, "a bad From date gives a problem")
check(Statistics.problem(with: Statistics.Filter(from: "2026-08-01", to: "2026-07-01")) != nil,
      "From after To gives a problem")
check(Statistics.problem(with: Statistics.Filter(from: "2026-07-01", to: "2026-07-01")) == nil,
      "one day is a valid range")

// Date edges: a day includes its first and last second in UTC.
let june30 = Statistics.Filter(from: "2026-06-30", to: "2026-06-30")
check(Statistics.count(log, filter: june30, by: .month, lookup: lookup).contacts == 1,
      "the 23:59 contact on the last day is counted, and no other")
let july = Statistics.Filter(from: "2026-07-01", to: "2026-07-31")
check(Statistics.count(log, filter: july, by: .month, lookup: lookup).contacts == 6,
      "July 1 to July 31 includes both ends of the month")

func bounds(_ range: (from: String, to: String)?) -> String {
    range.map { "\($0.from) \($0.to)" } ?? "nil"
}

// Presets: "this month" and "this year" follow the goal periods; last 30 days starts 29 days back.
check(Statistics.range(for: .all, today: "2026-07-15")?.from == "", "all dates has no start")
check(bounds(Statistics.range(for: .thisMonth, today: "2026-07-15")) == "2026-07-01 2026-07-31",
      "this month is the whole month")
check(bounds(Statistics.range(for: .last30Days, today: "2026-07-15")) == "2026-06-16 2026-07-15",
      "last 30 days counts today and the 29 days before")
check(bounds(Statistics.range(for: .last12Months, today: "2026-07-15")) == "2025-08-01 2026-07-15",
      "last 12 months starts at the first of the month eleven months back")
check(bounds(Statistics.range(for: .lastYear, today: "2026-07-15")) == "2025-01-01 2025-12-31",
      "last year is the whole of the year before")
check(Statistics.range(for: .thisYear, today: "bad") == nil, "a preset with a bad today gives nothing")

// MARK: - Filters, alone and together

let all = Statistics.count(log, filter: Statistics.Filter(), by: .month, lookup: lookup)
check(all.contacts == 9, "no filter counts every contact")
check(all.stations == 5, "stations counts each callsign once (5 different calls)")

let excl = Statistics.Filter(contests: .exclude)
check(Statistics.count(log, filter: excl, by: .month, lookup: lookup).contacts == 8, "exclude contests leaves out the contest contact")
check(Statistics.count(log, filter: Statistics.Filter(contests: .only), by: .month, lookup: lookup).contacts == 1,
      "contests only counts just the contest contact")

check(Statistics.count(log, filter: Statistics.Filter(mode: "cw"), by: .month, lookup: lookup).contacts == 4,
      "a mode filter ignores case (CW)")
check(Statistics.count(log, filter: Statistics.Filter(band: "20M"), by: .month, lookup: lookup).contacts == 4,
      "a band filter counts the 20 metre contacts")
check(Statistics.count(log, filter: Statistics.Filter(state: "ct"), by: .month, lookup: lookup).contacts == 5,
      "a state filter ignores case")
check(Statistics.count(log, filter: Statistics.Filter(country: "australia"), by: .month, lookup: lookup).contacts == 1,
      "a country filter uses the lookup when the country field is empty")
check(Statistics.count(log, filter: Statistics.Filter(continent: "OC"), by: .month, lookup: lookup).contacts == 1,
      "a continent filter uses the lookup")
check(Statistics.count(log, filter: Statistics.Filter(grid: "qf"), by: .month, lookup: lookup).contacts == 1,
      "a grid prefix matches ignoring case")
let combined = Statistics.Filter(from: "2026-07-01", to: "2026-07-31", contests: .exclude, mode: "CW", state: "CT")
check(Statistics.count(log, filter: combined, by: .month, lookup: lookup).contacts == 2,
      "filters combine: July, CW, not contests, CT counts two")
check(Statistics.count(log, filter: Statistics.Filter(from: "2027-01-01"), by: .month, lookup: lookup).contacts == 0,
      "an empty range counts nothing")

// MARK: - Grouping and modes

let byMode = Statistics.count(log, filter: Statistics.Filter(), by: .mode, lookup: lookup)
check(byMode.rows.first == Statistics.Row(group: "CW", contacts: 4, stations: 2), "raw modes: CW is the most, as logged")
check(byMode.rows.map(\.group).contains("SSB") && byMode.rows.map(\.group).contains("PSK31"),
      "the default shows each raw mode, not groups")

let grouped = Statistics.count(log, filter: Statistics.Filter(), by: .mode, modeStyle: .grouped, lookup: lookup)
check(grouped.rows.contains(Statistics.Row(group: "Voice", contacts: 2, stations: 1)), "grouped: SSB and ssb are Voice")
check(grouped.rows.contains(Statistics.Row(group: "Digital", contacts: 3, stations: 3)),
      "grouped: FT8, RTTY and PSK31 are Digital")
check(grouped.rows.contains(Statistics.Row(group: "CW", contacts: 4, stations: 2)), "grouped: CW stands on its own")
check(Statistics.modeGroup("AM") == "Voice" && Statistics.modeGroup("FM") == "Voice", "AM and FM are Voice")
check(Statistics.modeGroup("MFSK") == "Digital", "other digital modes are Digital")
check(Statistics.modeGroup("XYZ") == "Other", "an unknown mode is Other, not guessed")

let byMonth = Statistics.count(log, filter: Statistics.Filter(), by: .month, lookup: lookup)
check(byMonth.rows.map(\.group) == ["2026-06", "2026-07", "2026-08"], "months are listed in date order")
check(Statistics.count(log, filter: Statistics.Filter(), by: .year, lookup: lookup).rows.map(\.group) == ["2026"],
      "years group by the year")
let byCountry = Statistics.count(log, filter: Statistics.Filter(), by: .country, lookup: lookup)
check(byCountry.rows.contains(Statistics.Row(group: "Australia", contacts: 1, stations: 1)),
      "a country with no country field is named by the lookup")
check(byCountry.rows.contains(Statistics.Row(group: "(none)", contacts: 7, stations: 4)),
      "contacts with no country name are grouped as (none)")
let byGrid = Statistics.count(log, filter: Statistics.Filter(), by: .grid, lookup: lookup)
check(byGrid.rows.contains(Statistics.Row(group: "QF56", contacts: 1, stations: 1)), "grid groups use the first four characters")

// MARK: - Goals

let cwGoal = Goal(name: "CW", target: 25, period: .month, filter: Statistics.Filter(mode: "CW"), created: "2026-06-01")
let today = "2026-07-15"
let progress = Goals.progress(cwGoal, contacts: log, today: today, lookup: lookup)!
// CW up to July 15: July 1 and July 12 (the July 31 contact is in the future and isn't counted).
check(progress.count == 2 && progress.target == 25, "a goal counts its contacts up to today in the current month")
check(progress.daysInPeriod == 31 && progress.daysElapsed == 15 && progress.daysLeft == 16,
      "the period has 31 days, 15 gone, 16 left on July 15")
check(progress.projected == 4, "the straight-line pace is 2 contacts in 15 days, so 4 over July")
check(Goals.line(cwGoal, progress) ==
      "CW this month: 2 of 25. 23 to go, 16 days left. You're behind. At this pace you'd reach 4 of 25.",
      "a goal that's behind says so, in words")

let metGoal = Goal(name: "Any", target: 3, period: .month, filter: Statistics.Filter(), created: "2026-06-01")
let met = Goals.progress(metGoal, contacts: log, today: today, lookup: lookup)!
check(met.met && Goals.line(metGoal, met) == "Any this month: 5 of 3. Goal met.", "a met goal says so, with the count")

let onTrack = Goal(name: "Digital", target: 4, period: .month, filter: Statistics.Filter(mode: "FT8"), created: "2026-06-01")
let p2 = Goals.progress(onTrack, contacts: log, today: "2026-07-31", lookup: lookup)!
check(p2.daysLeft == 0 && p2.projected == 1 && Goals.line(onTrack, p2).contains("You're behind"),
      "on the last day the pace is the count, and a goal short of target is behind")

let firstDay = Goals.progress(cwGoal, contacts: log, today: "2026-07-01", lookup: lookup)!
check(firstDay.daysElapsed == 1 && firstDay.count == 1 && firstDay.projected == 31,
      "the first day gives a pace from one day: 1 contact, so 31 over July")

let yearly = Goal(name: "CW", target: 100, period: .year, filter: Statistics.Filter(mode: "CW"), created: "2026-01-01")
check(Goals.progress(yearly, contacts: log, today: today, lookup: lookup)!.daysInPeriod == 365,
      "a year goal covers 365 days")
check(Goals.period(.month, containing: "2028-02-10")!.to == "2028-02-29", "February in a leap year ends on the 29th")

// Ended periods: said once, and never for periods before the goal was set.
let ended = Goals.ended([cwGoal], contacts: log, today: "2026-08-02", announced: [], lookup: lookup)
check(ended.count == 1 && ended[0].text == "CW in July 2026: 3 of 25. Goal missed.",
      "last month's goal is said once as missed")
check(Goals.ended([cwGoal], contacts: log, today: "2026-08-02",
                  announced: [ended[0].key], lookup: lookup).isEmpty,
      "an announced period is not said again")
let newGoal = Goal(name: "CW", target: 25, period: .month, filter: Statistics.Filter(mode: "CW"), created: "2026-07-15")
check(Goals.ended([newGoal], contacts: log, today: "2026-08-02", announced: [], lookup: lookup).isEmpty,
      "a goal set mid-July isn't judged on July")
check(Goals.ended([metGoal], contacts: log, today: "2026-08-02", announced: [], lookup: lookup)
        .first?.text == "Any in July 2026: 6 of 3. Goal met.", "a met last month is said as met")

// MARK: - Export

let table = StatisticsExport.table(byMode, groupTitle: "Mode", stations: true)
check(table.first == ["Mode", "Contacts", "Stations"], "the export header names the columns")
check(table.last == ["Total", "9", "5"], "the export ends with a total row")
check(StatisticsExport.table(byMode, groupTitle: "Mode", stations: true, durations: true).last
      == ["Total", "9", "5", "0", "", ""], "the duration columns are added only when asked (no times in this log)")
let text = StatisticsExport.csv([["Mode", "Contacts"], ["Say \"hi\", there", "2"], ["Line\nbreak", "1"]])
check(text.hasPrefix("\u{FEFF}"), "a CSV starts with a byte-order mark for Excel and Numbers")
check(text.contains("\"Say \"\"hi\"\", there\",2\r\n"), "a comma and quotes in a field are quoted, with quotes doubled")
check(text.contains("\"Line\nbreak\",1\r\n"), "a line break in a field is quoted")
check(text.hasSuffix("\r\n"), "lines end with CRLF")
let tsvText = StatisticsExport.tsv([["Group", "Contacts"], ["A\tB", "1"]])
check(tsvText.contains("A B\t1"), "a tab in a field becomes a space in tab-separated text")
check(StatisticsExport.fileName(Statistics.Filter(from: "2026-07-01", to: "2026-09-30", contests: .exclude), format: .csv)
      == "Clearcopy statistics 2026-07-01 to 2026-09-30 excl contests.csv",
      "the file name says the dates and the contest choice")
check(StatisticsExport.fileName(Statistics.Filter(mode: "CW"), format: .tsv) == "Clearcopy statistics all dates CW.txt",
      "a mode in the file name, and tab-separated text ends in .txt")

// MARK: - Continents and durations

func ended(_ qso: QSO, _ time: String, on day: String? = nil) -> QSO {
    var copy = qso
    copy["qso_date_off"] = day ?? String(qso["qso_date"])
    copy["time_off"] = time
    return copy
}

let timed = contact("W1AW", on: "2026-07-20", time: "1400")
check(Statistics.duration(ended(timed, "1415")) == 900, "a 14:00 to 14:15 contact lasts 900 seconds")
check(Statistics.duration(timed) == nil, "a contact with no end time has no duration")
check(Statistics.duration(ended(timed, "1300")) == nil, "an end before the start is left out")
check(Statistics.duration(ended(timed, "2130")) == nil, "a contact over six hours long is left out as a likely typo")
check(Statistics.duration(ended(contact("W1AW", on: "2026-07-20", time: "2350"), "0010", on: "20260721")) == 1200,
      "a contact just before midnight, ending after it, lasts 20 minutes")
check(Statistics.duration(ended(timed, "0005", on: "20260721")) == nil,
      "a contact ending on the next day more than six hours later is left out")

let timedLog = [
    ended(contact("W1AW", on: "2026-07-20", time: "1400", ["mode": "CW"]), "1410"),
    ended(contact("W1AW", on: "2026-07-20", time: "1500", ["mode": "CW"]), "1530"),
    contact("W1AW", on: "2026-07-21", time: "1600", ["mode": "CW"]),
    ended(contact("DL1ABC", on: "2026-07-22", time: "1200", ["mode": "SSB"]), "1205"),
]
let timedByMode = Statistics.count(timedLog, filter: Statistics.Filter(), by: .mode, lookup: lookup)
let cw = timedByMode.rows.first { $0.group == "CW" }
check(cw?.timed == 2 && cw?.seconds == 600 + 1800, "the CW group counts two timed contacts and their seconds")
check(timedByMode.timed == 3 && timedByMode.seconds == 600 + 1800 + 300, "the total counts all timed contacts")
check(Statistics.minutesAndSeconds(1230) == "20:30", "an average shows minutes and seconds")
check(Statistics.hoursAndMinutes(3900) == "1:05", "a total shows hours and minutes")
let durationTable = StatisticsExport.table(timedByMode, groupTitle: "Mode", stations: false, durations: true)
check(durationTable.first == ["Mode", "Contacts", "Contacts with times", "Average (min:sec)", "Total (h:mm)"],
      "the export has the duration columns after the counts")
check(durationTable.last == ["Total", "4", "3", "15:00", "0:45"], "the export total gives the average and the total")
check(StatisticsExport.table(Statistics.Result(rows: [], contacts: 0, stations: 0), groupTitle: "X", stations: false, durations: true)
      .last == ["Total", "0", "0", "", ""], "with no timed contacts the duration cells are blank")

let continents = Statistics.count(log, filter: Statistics.Filter(), by: .continent, lookup: lookup)
check(continents.rows.contains { $0.group == "Oceania" && $0.contacts == 1 }, "a continent code groups under its name")
check(continents.rows.contains { $0.group == "(none)" }, "contacts with no continent are still listed")
check(Statistics.count(log, filter: Statistics.Filter(continent: "Oceania"), by: .month, lookup: lookup).contacts == 1,
      "a continent filter accepts the name")
check(Statistics.count(log, filter: Statistics.Filter(continent: "oc"), by: .month, lookup: lookup).contacts == 1,
      "a continent filter accepts the code")

// MARK: - Longest contacts

let longList = [
    ended(contact("W1AW", on: "2026-07-20", time: "1400", ["mode": "CW", "band": "20m"]), "1410"),
    ended(contact("K1ABC", on: "2026-07-21", time: "0900", ["mode": "SSB", "band": "40m"]), "1000"),
    ended(contact("DL1ABC", on: "2026-07-19", time: "1800", ["mode": "CW", "band": "15m"]), "1900"),
    contact("N0ME", on: "2026-07-22", time: "1000", ["mode": "CW"]),
    ended(contact("VK2XYZ", on: "2026-07-22", time: "1000", ["mode": "FT8", "band": "20m"]), "1100"),
]
let top = Statistics.longest(longList, filter: Statistics.Filter(), limit: 3, lookup: lookup)
check(top.map(\.call) == ["DL1ABC", "K1ABC", "VK2XYZ"],
      "the longest contacts come first, and ties go to the earlier date")
check(top.first?.seconds == 3600 && top.first?.start == "18:00" && top.first?.date == "2026-07-19",
      "the longest contact has its date, start and length")
check(Statistics.longest(longList, filter: Statistics.Filter(mode: "CW"), limit: 10, lookup: lookup).map(\.call)
      == ["DL1ABC", "W1AW"], "the longest list follows the filter, and leaves out contacts without an end time")
check(Statistics.longest(longList, filter: Statistics.Filter(), limit: 0, lookup: lookup).isEmpty, "a limit of 0 lists nothing")
check(Statistics.hoursMinutesSeconds(3900) == "1:05:00", "a duration shows hours, minutes and seconds")
check(Statistics.hoursMinutesSeconds(75) == "0:01:15", "a short duration shows zero hours")

// MARK: - Length as a filter

let lengths = [
    ended(contact("W1AW", on: "2026-07-20", time: "1400", ["mode": "CW"]), "1405"),
    ended(contact("K1ABC", on: "2026-07-20", time: "1400", ["mode": "SSB"]), "1430"),
    ended(contact("DL1ABC", on: "2026-07-20", time: "1400", ["mode": "CW"]), "1500"),
    contact("N0ME", on: "2026-07-20", time: "1400", ["mode": "CW"]),
]
func lengthCount(_ minutes: String, _ maxMinutes: String) -> Int {
    Statistics.count(lengths, filter: Statistics.Filter(minMinutes: minutes, maxMinutes: maxMinutes),
                     by: .mode, lookup: lookup).contacts
}
check(lengthCount("", "") == 4, "with no length chosen, contacts without times still count")
check(lengthCount("10", "") == 2, "a length at least 10 minutes leaves out the 5 minute contact and the untimed one")
check(lengthCount("", "20") == 1, "a length at most 20 minutes keeps only the 5 minute contact")
check(lengthCount("10", "30") == 1, "a length between 10 and 30 minutes counts the 30 minute contact")
check(lengthCount("30", "30") == 1, "a length limit is inclusive")
check(Statistics.problem(with: Statistics.Filter(minMinutes: "ten")) != nil, "a length that is not a number is reported")
check(Statistics.problem(with: Statistics.Filter(minMinutes: "30", maxMinutes: "10")) != nil,
      "a length at least that is more than length at most is reported")
check(Statistics.problem(with: Statistics.Filter(minMinutes: "5", maxMinutes: "60")) == nil, "a sensible length is no problem")
check(!Statistics.Filter(minMinutes: "5").isEmpty, "a length makes the filter count as chosen")
check(StatisticsExport.fileName(Statistics.Filter(minMinutes: "10", maxMinutes: "30"), format: .csv)
      == "Clearcopy statistics all dates length 10 to 30 min.csv", "the file name says the length")
check(Statistics.count(lengths, filter: Statistics.Filter(minMinutes: "10"), by: .month, lookup: lookup)
      .rows.first?.group == "2026-07", "a month count with a length filter keeps the month rows")

print("ALLDONE")
