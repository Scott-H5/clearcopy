// BulkReplace.swift
//
// Tools > Replace in Log…: change one field's text across the selected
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
            return value.count == 8 && value.allSatisfy(\.isNumber) ? nil : "A date is eight digits, such as 20261114."
        case "time_on":
            return (value.count == 4 || value.count == 6) && value.allSatisfy(\.isNumber)
                ? nil : "A time is four or six digits in UTC, such as 1432."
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

    // The new text for one value, or nil if the rule doesn't change it.
    static func replaced(_ value: String, with rule: Rule) -> String? {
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

    // Every change the rule would make to these contacts. Nothing is changed.
    static func changes(in contacts: [QSO], rule: Rule) -> [Change] {
        guard problem(with: rule) == nil else { return [] }
        return contacts.compactMap { qso in
            let old = qso[rule.field]
            guard let new = replaced(old, with: rule) else { return nil }
            return Change(contact: qso.id, call: qso.call, when: LogCheck.whenText(qso), field: rule.field, old: old, new: new)
        }
    }

    // The contacts with the changes made. Contacts the rule doesn't change come back as they were.
    static func apply(_ rule: Rule, to contacts: [QSO]) -> [QSO] {
        contacts.compactMap { qso in
            guard let new = replaced(qso[rule.field], with: rule) else { return nil }
            var copy = qso
            copy[rule.field] = new
            return copy
        }
    }
}
