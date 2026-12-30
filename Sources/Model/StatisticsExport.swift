// StatisticsExport.swift
//
// Writes a statistics table as CSV or tab-separated text for Excel, Numbers
// and similar programs (File > Export Statistics…, and the window's button).
// The file holds only the table: a header row, one row per group, then a
// total row. The filters go in the file name, not in the rows, so the table
// stays clean for a spreadsheet.
//
// The text starts with a byte-order mark, so Excel and Numbers read accents
// and non-Latin text correctly. Lines end with CRLF, which Excel expects.
//
// Pure Foundation, so tools/check-statistics.sh tests it on its own.

import Foundation

enum StatisticsExport {
    enum Format: String, CaseIterable {
        case csv, tsv

        var fileExtension: String { self == .csv ? "csv" : "txt" }
    }

    static let byteOrderMark = "\u{FEFF}"

    // The table as rows of text: the header, each group, and the total. The
    // stations and durations columns are added only when the window shows
    // them. Durations are: how many contacts had usable times, their average
    // length, and their total (blank when none did).
    static func table(_ result: Statistics.Result, groupTitle: String, stations: Bool,
                      durations: Bool = false) -> [[String]] {
        var header = [groupTitle, "Contacts"]
        if stations { header.append("Stations") }
        if durations { header += ["Contacts with times", "Average (min:sec)", "Total (h:mm)"] }
        var rows: [[String]] = [header]
        for row in result.rows {
            var line = [row.group, String(row.contacts)]
            if stations { line.append(String(row.stations)) }
            if durations { line += durationCells(timed: row.timed, seconds: row.seconds) }
            rows.append(line)
        }
        var total = ["Total", String(result.contacts)]
        if stations { total.append(String(result.stations)) }
        if durations { total += durationCells(timed: result.timed, seconds: result.seconds) }
        rows.append(total)
        return rows
    }

    private static func durationCells(timed: Int, seconds: Double) -> [String] {
        guard timed > 0 else { return ["0", "", ""] }
        return [String(timed), Statistics.minutesAndSeconds(seconds / Double(timed)),
                Statistics.hoursAndMinutes(seconds)]
    }

    // CSV: a field with a comma, a quote or a line break is wrapped in quotes,
    // and each quote inside it is doubled, as RFC 4180 has it.
    static func csv(_ rows: [[String]]) -> String {
        let lines = rows.map { row in
            row.map { field -> String in
                let needsQuotes = field.contains(",") || field.contains("\"")
                    || field.contains("\n") || field.contains("\r")
                guard needsQuotes else { return field }
                return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }.joined(separator: ",")
        }
        return byteOrderMark + lines.joined(separator: "\r\n") + "\r\n"
    }

    // Tab-separated text: tabs and line breaks inside a field become spaces,
    // since there's no quoting to protect them.
    static func tsv(_ rows: [[String]]) -> String {
        let lines = rows.map { row in
            row.map { field in
                field.replacingOccurrences(of: "\t", with: " ")
                    .replacingOccurrences(of: "\r", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
            }.joined(separator: "\t")
        }
        return byteOrderMark + lines.joined(separator: "\r\n") + "\r\n"
    }

    static func text(_ rows: [[String]], format: Format) -> String {
        format == .csv ? csv(rows) : tsv(rows)
    }

    // A file name that says what was counted, for example
    // "Clearcopy statistics 2026-07-01 to 2026-09-30 excl contests.csv".
    // A slash would split the name in Finder, so none is used.
    static func fileName(_ filter: Statistics.Filter, format: Format) -> String {
        var parts = ["Clearcopy statistics"]
        switch (filter.from.isEmpty, filter.to.isEmpty) {
        case (false, false): parts.append("\(filter.from) to \(filter.to)")
        case (false, true): parts.append("from \(filter.from)")
        case (true, false): parts.append("to \(filter.to)")
        case (true, true): parts.append("all dates")
        }
        switch filter.contests {
        case .all: break
        case .exclude: parts.append("excl contests")
        case .only: parts.append("contests only")
        }
        if !filter.minMinutes.isEmpty || !filter.maxMinutes.isEmpty {
            parts.append("length \(filter.minMinutes.isEmpty ? "any" : filter.minMinutes) to "
                         + "\(filter.maxMinutes.isEmpty ? "any" : filter.maxMinutes) min")
        }
        for value in [filter.mode, filter.band, filter.state, filter.country, filter.continent, filter.grid]
        where !value.isEmpty {
            parts.append(value.replacingOccurrences(of: "/", with: "-"))
        }
        return parts.joined(separator: " ") + "." + format.fileExtension
    }
}
