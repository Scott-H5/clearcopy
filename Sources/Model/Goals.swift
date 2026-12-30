// Goals.swift
//
// Goals for Window > Statistics: "25 CW contacts this month". A goal is
// optional and separate from the statistics filter, but it uses the same
// filter, so anything you can count you can set a goal for. Goals are kept in
// Settings, never in the log, so they can't change a contact.
//
// Each goal repeats: every calendar month, or every calendar year, in UTC.
// Its pace is a straight line: the contacts so far, scaled to the whole period.
// A goal that started partway through a period is only judged from the next
// full period, so a new goal is never reported as missed.
//
// When a period ends, Clearcopy says once whether the goal was met or missed
// (announced keys are kept in Settings, so it isn't said again).
//
// Pure Foundation, so tools/check-statistics.sh tests it with the counting.

import Foundation

struct Goal: Codable, Equatable, Identifiable {
    enum Period: String, Codable, CaseIterable {
        case month, year
    }

    var id = UUID()
    var name: String
    var target: Int
    var period: Period
    var filter: Statistics.Filter
    // The day the goal was set ("yyyy-MM-dd", UTC). Earlier periods aren't judged.
    var created: String
}

enum Goals {
    // Where a goal stands in its current period.
    struct Progress: Equatable {
        let count: Int
        let target: Int
        let daysInPeriod: Int
        let daysElapsed: Int
        // Contacts at this pace over the whole period; nil before the first day has passed.
        let projected: Int?

        var met: Bool { count >= target }
        var daysLeft: Int { daysInPeriod - daysElapsed }
    }

    // The first and last day ("yyyy-MM-dd") of the period that holds `today`.
    static func period(_ period: Goal.Period, containing today: String) -> (from: String, to: String)? {
        guard let date = Statistics.day(today) else { return nil }
        let calendar = Statistics.utcCalendar
        switch period {
        case .month:
            guard let start = calendar.date(from: calendar.dateComponents([.year, .month], from: date)),
                  let days = calendar.range(of: .day, in: .month, for: start)?.count,
                  let end = calendar.date(byAdding: .day, value: days - 1, to: start) else { return nil }
            return (Statistics.dayText(start), Statistics.dayText(end))
        case .year:
            let year = calendar.component(.year, from: date)
            return ("\(year)-01-01", "\(year)-12-31")
        }
    }

    // The period before the one holding `day`: step back from its first day.
    static func previousPeriod(_ period: Goal.Period, before day: String) -> (from: String, to: String)? {
        guard let start = self.period(period, containing: day)?.from, let first = Statistics.day(start),
              let dayBefore = Statistics.utcCalendar.date(byAdding: .day, value: -1, to: first) else { return nil }
        return self.period(period, containing: Statistics.dayText(dayBefore))
    }

    // Days from one day to another, counting both ends.
    static func days(from first: String, to last: String) -> Int {
        guard let a = Statistics.day(first), let b = Statistics.day(last) else { return 0 }
        let difference = Statistics.utcCalendar.dateComponents([.day], from: a, to: b).day ?? 0
        return difference + 1
    }

    // Where the goal stands in the period holding `today`, counting only the
    // contacts that pass the goal's filter.
    static func progress(_ goal: Goal, contacts: [QSO], today: String,
                         lookup: (String) -> Country?) -> Progress? {
        guard let bounds = period(goal.period, containing: today) else { return nil }
        // Up to today only: a contact can't be dated later than today, so this
        // keeps a period's future days out of the count.
        let inPeriod = contacts.filter { qso in
            let date = qso.utcDateText
            return date >= bounds.from && date <= today
        }
        let counted = Statistics.count(inPeriod, filter: goal.filter, by: .month, lookup: lookup).contacts
        let total = days(from: bounds.from, to: bounds.to)
        let elapsed = min(total, days(from: bounds.from, to: today))
        let projected: Int? = elapsed > 0
            ? Int((Double(counted) * Double(total) / Double(elapsed)).rounded())
            : nil
        return Progress(count: counted, target: goal.target, daysInPeriod: total,
                        daysElapsed: elapsed, projected: projected)
    }

    // One line for a goal in the current period, in words.
    static func line(_ goal: Goal, _ progress: Progress) -> String {
        if progress.met {
            return "\(goal.name) this \(goal.period == .month ? "month" : "year"): \(progress.count) of \(progress.target). Goal met."
        }
        var text = "\(goal.name) this \(goal.period == .month ? "month" : "year"): \(progress.count) of \(progress.target). "
            + "\(progress.target - progress.count) to go, \(progress.daysLeft) \(progress.daysLeft == 1 ? "day" : "days") left."
        if let projected = progress.projected {
            text += projected >= progress.target
                ? " At this pace you'd reach \(projected)."
                : " You're behind. At this pace you'd reach \(projected) of \(progress.target)."
        }
        return text
    }

    // A period that has ended: met or missed, said once.
    struct Result: Equatable {
        let key: String
        let text: String
    }

    // The goals whose last full period ended since they were set, and that
    // haven't been said yet. `announced` holds the keys already said.
    static func ended(_ goals: [Goal], contacts: [QSO], today: String, announced: Set<String>,
                      lookup: (String) -> Country?) -> [Result] {
        var results: [Result] = []
        for goal in goals {
            guard let previous = previousPeriod(goal.period, before: today), previous.from >= goal.created else {
                continue
            }
            let key = "\(goal.id.uuidString)|\(previous.from)"
            guard !announced.contains(key) else { continue }
            let inPeriod = contacts.filter { $0.utcDateText >= previous.from && $0.utcDateText <= previous.to }
            let counted = Statistics.count(inPeriod, filter: goal.filter, by: .month, lookup: lookup).contacts
            let label = goal.period == .month ? monthName(previous.from) : String(previous.from.prefix(4))
            let text = counted >= goal.target
                ? "\(goal.name) in \(label): \(counted) of \(goal.target). Goal met."
                : "\(goal.name) in \(label): \(counted) of \(goal.target). Goal missed."
            results.append(Result(key: key, text: text))
        }
        return results
    }

    // "June 2026" for a first day "2026-06-01".
    static func monthName(_ firstDay: String) -> String {
        guard let date = Statistics.day(firstDay) else { return firstDay }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }
}
