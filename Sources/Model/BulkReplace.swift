// BulkReplace.swift
//
// Tools > Change Many Contacts…: change one field's text across the selected
// contacts, or all of them. This file works out the changes and nothing
// else; the window shows them first (ReplaceWindow.swift) and the table
// applies them through its Undo (LogTableViewController.swift).
//
// Two ways to match, so a change never touches more than you meant:
//   - whole field: the field must equal the text you typed (ignoring case
//     and the spaces at its ends). "W1AW" changes "W1AW" and not "W1AWX".
//   - part of field: every place the text appears, ignoring case.
// A changed call sign must still look like a call sign, or the change is
// left out and says why.
//
// Some fields change what goes upstream: the band, frequency, mode, date and
// time. They're kept off the list unless you ask for them (the window's
// "fields that affect uploads and awards" choice), because a wrong change to
// them can break an upload or an award. Even then, the value must be one the
// log would accept: a band from the list, a date and time in ADIF's form, a
// frequency in MHz.
//
// A format fix is the other kind of change: it turns a date or time that
// LoTW can't read (2026-11-14, 14:32, 1432Z) into ADIF's form (20261114,
// 1432). It only changes a value with one clear reading. A day-and-month
// value such as 11/12/2026 could be either, so it's left for you to check.
//
// Pure Foundation, so tools/check-bulk.sh can test it on its own.

import Foundation

enum BulkReplace {
    // The fields you can change by default: the ones people correct by hand.
    static let fields: [(adif: String, label: String)] = [
        ("call", "Callsign"), ("name", "Name"), ("qth", "QTH"), ("state", "State"),
        ("gridsquare", "Grid square"), ("comment", "Comment"), ("notes", "Notes"),
        ("qslmsg", "QSL message"), ("email", "Email"),
        ("station_callsign", "Your callsign"), ("my_gridsquare", "Your grid square"),
        ("my_rig", "Your radio"),
    ]

    // Fields that change what LoTW, awards and uploads count. Only with
    // allowProtected, and the window asks again before replacing.
    static let protectedFields: [(adif: String, label: String)] = [
        ("band", "Band"), ("band_rx", "Receive band"), ("freq", "Frequency (MHz)"),
        ("freq_rx", "Receive frequency (MHz)"), ("mode", "Mode"), ("submode", "Submode"),
        ("qso_date", "Date (UTC)"), ("time_on", "Time (UTC)"),
    ]

    // The fields a format fix can change: the date and the time, in UTC.
    static let formatFields = ["qso_date", "time_on"]
    static var formatFieldChoices: [(adif: String, label: String)] {
        protectedFields.filter { formatFields.contains($0.adif) }
    }

    // The bands the log accepts, as ADIF writes them.
    static let bands = ["2190m", "630m", "560m", "160m", "80m", "60m", "40m", "30m", "20m", "17m", "15m", "12m",
                        "10m", "6m", "4m", "2m", "1.25m", "70cm", "33cm", "23cm", "13cm", "9cm", "6cm", "3cm"]

    struct Rule: Equatable {
        var field: String
        var find: String
        var replacement: String
        var wholeField: Bool
        // Set only when the user has asked for the protected fields.
        var allowProtected = false
        // A format fix: find and replacement are ignored, and each date or
        // time value is turned into ADIF's form (adifForm below).
        var fixesFormat = false

        var isProtected: Bool { BulkReplace.protectedFields.contains { $0.adif == field } }
    }

    struct Change: Equatable {
        let contact: UUID
        let call: String
        let when: String
        let field: String
        let old: String
        let new: String
    }

    // Why a rule can't be used, in words for the window. Nil if it can.
    static func problem(with rule: Rule) -> String? {
        if rule.fixesFormat {
            guard formatFields.contains(rule.field) else { return "Choose the date or the time to fix." }
            guard rule.allowProtected else { return "Show the fields that affect awards and uploads to fix dates and times." }
            return nil
        }
        let editable = fields.contains { $0.adif == rule.field }
        let protected = rule.allowProtected && rule.isProtected
        guard editable || protected else { return "Choose a field to change." }
        let find = rule.find.trimmingCharacters(in: .whitespaces)
        guard !find.isEmpty else { return "Type the text to find." }
        let new = rule.replacement.trimmingCharacters(in: .whitespaces)
        if rule.field == "call", !new.isEmpty, !Callsign.looksValid(Callsign.normalized(new)) {
            return "\"\(new)\" doesn't look like a callsign."
        }
        if let why = valueProblem(field: rule.field, value: new) { return why }
        if find.caseInsensitiveCompare(rule.replacement.trimmingCharacters(in: .whitespaces)) == .orderedSame {
            return "The text to find and the replacement are the same."
        }
        return nil
    }

    // Why a value can't go in a protected field, or nil if it can. An empty
    // value is allowed for the frequency and receive fields only.
    static func valueProblem(field: String, value: String) -> String? {
        switch field {
        case "band", "band_rx":
            if value.isEmpty { return nil }
            return bands.contains(value.lowercased()) ? nil : "\"\(value)\" isn't a band. Type it like 20m or 15m."
        case "qso_date":
            guard value.count == 8, value.allSatisfy(\.isNumber) else { return "A date is eight digits, such as 20261114." }
            return QSO.date(adifDate: value, adifTime: "0000") == nil ? "That isn't a real date. Check the day and month." : nil
        case "time_on":
            guard (value.count == 4 || value.count == 6), value.allSatisfy(\.isNumber) else {
                return "A time is four or six digits in UTC, such as 1432."
            }
            return QSO.date(adifDate: "20000101", adifTime: value) == nil ? "That isn't a real time. Hours run 00 to 23." : nil
        case "freq", "freq_rx":
            if value.isEmpty { return nil }
            guard let megahertz = Double(value), megahertz > 0 else { return "A frequency is a number of MHz, such as 14.030." }
            return nil
        default:
            return nil
        }
    }

    // Shown whenever the protected fields are on: these fields decide what
    // counts for LoTW, awards and uploads, so a wrong change can cost a contact.
    static let protectedWarning = "Warning: these fields decide what LoTW, awards and uploads count. A wrong change can move a contact out of an award, change what is uploaded, or make a contact look like a duplicate. Check each change before you replace."

    // What to say before a protected field is changed: what the change could affect, and what it leaves alone.
    static func warning(for field: String) -> String? {
        switch field {
        case "band", "band_rx":
            return "Warning: changing the band could change what LoTW, awards and uploads count for these contacts. Only the band changes; the frequency stays as it is, so check it too."
        case "freq", "freq_rx":
            return "Warning: changing the frequency could change what LoTW, awards and uploads count for these contacts. Only the frequency changes; the band stays as it is."
        case "qso_date", "time_on":
            return "Warning: changing the date or time could change what LoTW, awards and uploads count, and which contacts are duplicates."
        case "mode", "submode":
            return "Warning: changing the mode could change what LoTW, awards and uploads count, and which contacts are duplicates."
        default:
            return nil
        }
    }

    // The value in ADIF's form, for a format fix: eight digits for the date
    // (yyyymmdd) and four or six for the time (hhmm or hhmmss, UTC). Nil if
    // the value is already in that form, or if its reading isn't clear.
    //   Date: 2026-11-14, 2026/11/14, 2026.11.14, 2026-1-4 (year first only).
    //   Time: 14:32, 14:32:05, 14.32, 1432Z, 14:32 UTC.
    static func adifForm(_ value: String, field: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespaces)
        let new: String?
        switch field {
        case "qso_date":
            new = adifDate(text)
        case "time_on":
            new = adifTime(text)
        default:
            new = nil
        }
        guard let new, new != text, valueProblem(field: field, value: new) == nil else { return nil }
        return new
    }

    // Year, then month and day, with any of - / . or spaces between them.
    private static func adifDate(_ text: String) -> String? {
        guard text.allSatisfy({ $0.isNumber || "-/. ".contains($0) }) else { return nil }
        let parts = text.split(whereSeparator: { !$0.isNumber }).map(String.init)
        guard parts.count == 3, parts[0].count == 4, parts[1].count <= 2, parts[2].count <= 2 else { return nil }
        let candidate = parts[0] + padded(parts[1]) + padded(parts[2])
        return QSO.date(adifDate: candidate, adifTime: "0000") == nil ? nil : candidate
    }

    // Hours and minutes, with an optional seconds part; a colon, dot or space
    // between them; and an optional Z or UTC at the end.
    private static func adifTime(_ text: String) -> String? {
        var core = text.uppercased()
        if core.hasSuffix("UTC") { core.removeLast(3) } else if core.hasSuffix("Z") { core.removeLast() }
        core = core.trimmingCharacters(in: .whitespaces)
        if core.count == 4 || core.count == 6, core.allSatisfy(\.isNumber) { return core }
        guard core.allSatisfy({ $0.isNumber || ":. ".contains($0) }) else { return nil }
        let parts = core.split(whereSeparator: { ":. ".contains($0) }).map(String.init)
        guard parts.count == 2 || parts.count == 3, parts.allSatisfy({ $0.count <= 2 }) else { return nil }
        let fields = parts.map(padded)
        let hour = Int(fields[0]) ?? 99, minute = Int(fields[1]) ?? 99, second = fields.count == 3 ? (Int(fields[2]) ?? 99) : 0
        guard hour < 24, minute < 60, second < 60 else { return nil }
        return fields.joined()
    }

    // Two digits, with a leading zero if needed: "4" becomes "04".
    private static func padded(_ digits: String) -> String {
        digits.count == 1 ? "0" + digits : digits
    }

    // How many date or time values in these contacts are neither in ADIF's
    // form nor have a clear reading, so a format fix leaves them alone.
    static func unfixableCount(in contacts: [QSO], field: String) -> Int {
        contacts.filter { qso in
            let text = value(of: qso, field: field)
            return adifForm(text, field: field) == nil && !isADIF(text, field: field)
        }.count
    }

    // True if a value is already in ADIF's form and, for the date, a real day.
    private static func isADIF(_ value: String, field: String) -> Bool {
        guard valueProblem(field: field, value: value) == nil else { return false }
        return field != "qso_date" || QSO.date(adifDate: value, adifTime: "0000") != nil
    }

    // The new text for one value, or nil if the rule doesn't change it.
    static func replaced(_ value: String, with rule: Rule) -> String? {
        if rule.fixesFormat { return adifForm(value, field: rule.field) }
        let find = rule.find.trimmingCharacters(in: .whitespaces)
        guard !find.isEmpty else { return nil }
        let result: String
        if rule.wholeField {
            guard value.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(find) == .orderedSame else { return nil }
            result = rule.replacement.trimmingCharacters(in: .whitespaces)
        } else {
            guard value.range(of: find, options: .caseInsensitive) != nil else { return nil }
            result = value.replacingOccurrences(of: find, with: rule.replacement, options: .caseInsensitive)
        }
        return result == value ? nil : result
    }

    // The date and time are kept as a moment in time, not as fields, so they
    // are read as ADIF writes them (20261114, 143205) and written back into the
    // moment. Every other field is read and written as it is.
    static func value(of qso: QSO, field: String) -> String {
        switch field {
        case "qso_date": return qso.adifDate
        case "time_on": return qso.adifTime
        default: return qso[field]
        }
    }

    // Puts a new value into a contact. A date or time that doesn't make a real
    // moment is kept as typed, and the contact stays unreadable (problem(with:)
    // refuses such values first).
    static func write(_ value: String, field: String, to qso: inout QSO) {
        switch field {
        case "qso_date": qso.setDateAndTime(adifDate: value, adifTime: qso.adifTime)
        case "time_on": qso.setDateAndTime(adifDate: qso.adifDate, adifTime: value)
        default: qso[field] = value
        }
    }

    // Every change the rule would make to these contacts. Nothing is changed.
    static func changes(in contacts: [QSO], rule: Rule) -> [Change] {
        guard problem(with: rule) == nil else { return [] }
        return contacts.compactMap { qso in
            let old = value(of: qso, field: rule.field)
            guard let new = replaced(old, with: rule) else { return nil }
            return Change(contact: qso.id, call: qso.call, when: LogCheck.whenText(qso), field: rule.field, old: old, new: new)
        }
    }

    // The contacts with the changes made. Contacts the rule doesn't change come back as they were.
    static func apply(_ rule: Rule, to contacts: [QSO]) -> [QSO] {
        contacts.compactMap { qso in
            guard let new = replaced(value(of: qso, field: rule.field), with: rule) else { return nil }
            var copy = qso
            write(new, field: rule.field, to: &copy)
            return copy
        }
    }
}
