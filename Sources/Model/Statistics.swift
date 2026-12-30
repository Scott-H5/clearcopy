// Statistics.swift
//
// Window > Statistics: counts of contacts over a date range, grouped and
// filtered as the user chooses (StatisticsWindowController.swift shows them,
// StatisticsExport.swift writes them out, Goals.swift tracks goals). This
// file does the counting only and writes nothing to the log.
//
// Dates are UTC, as the log stores them, and are compared as "yyyy-MM-dd"
// text, which sorts the same as the dates. Each filter is optional; they
// combine with AND. A contact's country and continent come from its own
// country field, or from the country lookup for its call (Countries.swift),
// which is passed in so the checks can test this without cty.dat.
//
// Mode is shown as logged by default. "Grouped" puts the modes into Voice
// (SSB, PH, AM, FM), Digital (FT8, FT4, RTTY and other digital modes), CW on
// its own, and Other for anything else.
//
// Pure Foundation, so tools/check-statistics.sh tests it on its own.

import Foundation

enum Statistics {
    // Contests: everything, leave contest contacts out, or only those.
    enum ContestChoice: String, Codable, CaseIterable {
        case all, exclude, only
    }

    // How the mode is named when counting by mode.
    enum ModeStyle: String, Codable, CaseIterable {
        case raw, grouped
    }

    enum GroupBy: String, Codable, CaseIterable {
        case mode, band, month, year, state, country, continent, grid, contest
    }

    // Each field empty means "all". Dates are "yyyy-MM-dd", UTC, inclusive.
    struct Filter: Codable, Equatable {
        var from = ""
        var to = ""
        var contests = ContestChoice.all
        var mode = ""
        var band = ""
        var state = ""
        var country = ""
        var continent = ""
        var grid = ""
        // Contact length in minutes, as typed. Empty means no limit. A contact
        // with no usable end time (see duration) is left out when either is set.
        var minMinutes = ""
        var maxMinutes = ""

        // Nothing chosen: every contact counts.
        var isEmpty: Bool {
            from.isEmpty && to.isEmpty && contests == .all && mode.isEmpty && band.isEmpty
                && state.isEmpty && country.isEmpty && continent.isEmpty && grid.isEmpty
                && minMinutes.isEmpty && maxMinutes.isEmpty
        }
    }

    struct Row: Equatable {
        let group: String
        let contacts: Int
        // Different callsigns in the group.
        let stations: Int
        // Contacts with a usable start and end time, and their total seconds.
        var timed: Int = 0
        var seconds: Double = 0
    }

    struct Result: Equatable {
        let rows: [Row]
        let contacts: Int
        let stations: Int
        var timed: Int = 0
        var seconds: Double = 0
    }

    // MARK: - Dates

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    // A day as a Date (UTC midnight), or nil if the text isn't a real date.
    static func day(_ text: String) -> Date? {
        guard text.count == 10, let date = dayFormatter.date(from: text),
              dayFormatter.string(from: date) == text else { return nil }
        return date
    }

    static func dayText(_ date: Date) -> String { dayFormatter.string(from: date) }

    static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    // Why the filter can't be used, in words for the window. Nil if it can.
    static func problem(with filter: Filter) -> String? {
        for (label, text) in [("From", filter.from), ("To", filter.to)] where !text.isEmpty {
            if day(text) == nil { return "\(label) must be a date such as 2026-07-01, year first." }
        }
        if !filter.from.isEmpty, !filter.to.isEmpty, filter.from > filter.to {
            return "From is after To. Put the earlier date first."
        }
        for (label, text) in [("Length at least", filter.minMinutes), ("Length at most", filter.maxMinutes)]
        where !text.isEmpty {
            if minutesLimit(text) == nil { return "\(label) must be a number of minutes, such as 10." }
        }
        if let low = minutesLimit(filter.minMinutes), let high = minutesLimit(filter.maxMinutes), low > high {
            return "Length at least is more than length at most. Put the shorter length first."
        }
        return nil
    }

    // Minutes typed in the filter as a number, or nil if it isn't one.
    static func minutesLimit(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let minutes = Double(trimmed), minutes >= 0 else { return nil }
        return minutes
    }

    // The date ranges the window's preset pop-up offers. "today" is "yyyy-MM-dd" UTC.
    enum Preset: String, CaseIterable {
        case all = "All dates"
        case thisMonth = "This month"
        case last30Days = "Last 30 days"
        case last12Months = "Last 12 months"
        case thisYear = "This year"
        case lastYear = "Last year"
    }

    // The first and last day of a preset, or nil for "all" (no dates), or if today isn't a date.
    static func range(for preset: Preset, today: String) -> (from: String, to: String)? {
        guard let date = day(today) else { return nil }
        let calendar = utcCalendar
        let year = calendar.component(.year, from: date)
        switch preset {
        case .all:
            return ("", "")
        case .thisMonth:
            return Goals.period(.month, containing: today)
        case .thisYear:
            return Goals.period(.year, containing: today)
        case .lastYear:
            return ("\(year - 1)-01-01", "\(year - 1)-12-31")
        case .last30Days:
            guard let start = calendar.date(byAdding: .day, value: -29, to: date) else { return nil }
            return (dayText(start), today)
        case .last12Months:
            // From the first day of the month eleven months back, so the range holds twelve whole months.
            guard let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: date)),
                  let start = calendar.date(byAdding: .month, value: -11, to: monthStart) else { return nil }
            return (dayText(start), today)
        }
    }

    // MARK: - Modes

    private static let voice: Set<String> = ["SSB", "PH", "AM", "FM"]
    private static let digital: Set<String> = ["FT8", "FT4", "RTTY", "PSK31", "PSK", "JT65", "JT9", "JS8",
                                                "MFSK", "OLIVIA", "CONTESTI", "THOR", "DIGITALVOICE", "DATA"]

    // The mode in its group for the "grouped" style.
    static func modeGroup(_ mode: String) -> String {
        let name = mode.trimmingCharacters(in: .whitespaces).uppercased()
        if name == "CW" { return "CW" }
        if voice.contains(name) { return "Voice" }
        if digital.contains(name) { return "Digital" }
        return "Other"
    }

    // MARK: - Counting

    // Whether a contact passes the filter.
    static func matches(_ qso: QSO, _ filter: Filter, lookup: (String) -> Country?) -> Bool {
        let date = qso.utcDateText
        if !filter.from.isEmpty, date < filter.from { return false }
        if !filter.to.isEmpty, date > filter.to { return false }
        let isContest = !qso["contest_id"].isEmpty
        if filter.contests == .exclude, isContest { return false }
        if filter.contests == .only, !isContest { return false }
        if !filter.mode.isEmpty, !same(qso["mode"], filter.mode) { return false }
        if !filter.band.isEmpty, !same(qso["band"], filter.band) { return false }
        if !filter.state.isEmpty, !same(qso["state"], filter.state) { return false }
        if !filter.country.isEmpty, !same(countryName(qso, lookup), filter.country) { return false }
        if !filter.continent.isEmpty, !same(continent(qso, lookup), continentCode(filter.continent)) { return false }
        if !filter.grid.isEmpty, !qso["gridsquare"].uppercased().hasPrefix(filter.grid.uppercased()) { return false }
        if !filter.minMinutes.isEmpty || !filter.maxMinutes.isEmpty {
            guard let length = duration(qso) else { return false }
            if let low = minutesLimit(filter.minMinutes), length < low * 60 { return false }
            if let high = minutesLimit(filter.maxMinutes), length > high * 60 { return false }
        }
        return true
    }

    // The contacts' group name for one way of grouping.
    static func group(_ qso: QSO, by groupBy: GroupBy, modeStyle: ModeStyle, lookup: (String) -> Country?) -> String {
        switch groupBy {
        case .mode:
            let mode = qso["mode"].trimmingCharacters(in: .whitespaces).uppercased()
            if mode.isEmpty { return "(none)" }
            return modeStyle == .grouped ? modeGroup(mode) : mode
        case .band: return nonEmpty(qso["band"].lowercased())
        case .month: return String(qso.utcDateText.prefix(7))
        case .year: return String(qso.utcDateText.prefix(4))
        case .state: return nonEmpty(qso["state"].uppercased())
        case .country: return nonEmpty(countryName(qso, lookup))
        case .continent: return nonEmpty(continentName(continent(qso, lookup)))
        case .grid: return nonEmpty(String(qso["gridsquare"].uppercased().prefix(4)))
        case .contest: return nonEmpty(qso["contest_id"])
        }
    }

    // Counts the contacts that pass the filter, one row per group. Month and
    // year are listed in date order; the rest, most contacts first. Duration
    // totals only count contacts that have a usable end time (see duration).
    static func count(_ contacts: [QSO], filter: Filter, by groupBy: GroupBy, modeStyle: ModeStyle = .raw,
                      lookup: (String) -> Country?) -> Result {
        var groups: [String: (contacts: Int, calls: Set<String>, timed: Int, seconds: Double)] = [:]
        var calls = Set<String>()
        var total = 0, timed = 0, seconds = 0.0
        for qso in contacts where matches(qso, filter, lookup: lookup) {
            let name = group(qso, by: groupBy, modeStyle: modeStyle, lookup: lookup)
            let call = qso.call.uppercased()
            var entry = groups[name] ?? (0, [], 0, 0)
            entry.contacts += 1
            entry.calls.insert(call)
            if let length = duration(qso) {
                entry.timed += 1
                entry.seconds += length
                timed += 1
                seconds += length
            }
            groups[name] = entry
            calls.insert(call)
            total += 1
        }
        let rows = groups.map {
            Row(group: $0.key, contacts: $0.value.contacts, stations: $0.value.calls.count,
                timed: $0.value.timed, seconds: $0.value.seconds)
        }
        let sorted: [Row]
        if groupBy == .month || groupBy == .year {
            sorted = rows.sorted { $0.group < $1.group }
        } else {
            sorted = rows.sorted { $0.contacts != $1.contacts ? $0.contacts > $1.contacts : $0.group < $1.group }
        }
        return Result(rows: sorted, contacts: total, stations: calls.count, timed: timed, seconds: seconds)
    }

    // The length of a contact in seconds, from its start (TIME_ON) to its end
    // (QSO_DATE_OFF and TIME_OFF). Nil when the end is missing, unreadable,
    // before the start, or more than six hours after it: those are usually
    // a mistyped time, and they would spoil an average.
    static func duration(_ qso: QSO) -> Double? {
        let endDate = qso["qso_date_off"], endTime = qso["time_off"]
        guard !endDate.isEmpty, !endTime.isEmpty,
              let end = QSO.date(adifDate: endDate, adifTime: endTime) else { return nil }
        let seconds = end.timeIntervalSince(qso.timeOn)
        return seconds >= 0 && seconds <= 6 * 3600 ? seconds : nil
    }

    // A contact with its length, for the list of the longest contacts.
    struct Timed: Equatable {
        let call: String
        let date: String
        let start: String
        let seconds: Double
        let band: String
        let mode: String
    }

    // The longest contacts that pass the filter, longest first, with
    // contacts of the same length in date order. Only contacts with a usable
    // duration (see duration) are listed.
    static func longest(_ contacts: [QSO], filter: Filter, limit: Int, lookup: (String) -> Country?) -> [Timed] {
        let timed: [Timed] = contacts.compactMap { qso in
            guard matches(qso, filter, lookup: lookup), let length = duration(qso) else { return nil }
            return Timed(call: qso.call.uppercased(), date: qso.utcDateText, start: qso.utcClockText,
                         seconds: length, band: qso["band"], mode: qso["mode"])
        }
        let sorted = timed.sorted { a, b in
            a.seconds != b.seconds ? a.seconds > b.seconds : (a.date + a.start) < (b.date + b.start)
        }
        return Array(sorted.prefix(max(0, limit)))
    }

    // "1:05:00" for hours, minutes and seconds.
    static func hoursMinutesSeconds(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded())
        return String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
    }

    // "11:30" for minutes and seconds, or "2:05" for hours and minutes.
    static func minutesAndSeconds(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded())
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    static func hoursAndMinutes(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    // MARK: - Helpers

    private static func same(_ value: String, _ wanted: String) -> Bool {
        value.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(wanted.trimmingCharacters(in: .whitespaces)) == .orderedSame
    }

    private static func nonEmpty(_ text: String) -> String { text.isEmpty ? "(none)" : text }

    // The contact's own country, or the lookup's name for its call.
    static func countryName(_ qso: QSO, _ lookup: (String) -> Country?) -> String {
        let own = qso["country"].trimmingCharacters(in: .whitespaces)
        if !own.isEmpty { return own }
        return lookup(qso.call)?.name ?? ""
    }

    static func continent(_ qso: QSO, _ lookup: (String) -> Country?) -> String {
        lookup(qso.call)?.continent ?? ""
    }

    // The two-letter codes cty.dat uses, with the names people read.
    static let continentNames = [
        "AF": "Africa", "AN": "Antarctica", "AS": "Asia", "EU": "Europe",
        "NA": "North America", "OC": "Oceania", "SA": "South America",
    ]

    // "Europe" for "EU". A code with no name is shown as it is.
    static func continentName(_ code: String) -> String {
        continentNames[code] ?? code
    }

    // The code for a name typed in the filter ("North America" gives "NA"),
    // so the filter accepts either. Anything else is taken as a code.
    static func continentCode(_ typed: String) -> String {
        let text = typed.trimmingCharacters(in: .whitespaces)
        return continentNames.first { $0.value.caseInsensitiveCompare(text) == .orderedSame }?.key ?? text
    }
}
