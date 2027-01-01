// LogAudit.swift
//
// Checks the log against another source's records (an ADIF file from eQSL,
// LoTW, QRZ, or another logger) and says what would change to make the log
// agree with it. Only the differences are worked out here. Nothing in this
// file writes to the log: the window that shows them is LogAuditWindow.swift,
// and the changes are made by LogAuditActions.swift in the App folder.
//
// How a record in the file is matched to a contact in the log:
//   - Same call, and the times within 5 minutes. Programs round times
//     differently, and some log the start of a contact and others the end.
//   - Failing that, same call on the same UTC day, within 30 minutes: a
//     time difference. The file's time is offered as the fix.
//   - Failing that, the file's record is a contact the log doesn't have.
//   - A contact in the log marked confirmed by a source the file covers,
//     that the file has no record of, is reported and never changed.
//
// What would change in a matched pair:
//   - Confirmations (card, LoTW, eQSL, QRZ): the file says yes and the log
//     doesn't. These start checked, since they only add information.
//   - Fields (band, mode, grid and so on): only where the file has a value
//     that differs. These start unchecked: they affect awards and uploads.
//   - Time: only for a time difference. Starts unchecked.
// Nothing in a file ever removes anything from the log.

import Foundation

enum LogAudit {

    // The same contact, for matching: times this close.
    static let matchSeconds: TimeInterval = 5 * 60
    // The same call on the same day, this close: a time difference.
    static let nearSeconds: TimeInterval = 30 * 60

    // The fields compared once a pair is matched, by ADIF name, with the
    // label shown to the user.
    static let comparedFields: [(adif: String, label: String)] = [
        ("band", "Band"), ("mode", "Mode"), ("submode", "Submode"), ("gridsquare", "Grid"),
        ("rst_sent", "Sent report"), ("rst_rcvd", "Received report"), ("name", "Name"), ("state", "State"),
    ]

    // One change to make to a contact in the log.
    struct Change: Equatable {
        // The ADIF field it changes, or "time_on" for the time.
        let field: String
        // The change in words, as the window and VoiceOver say it.
        let sentence: String
        // True for confirmations: these start checked.
        let isConfirmation: Bool
    }

    enum Kind: Equatable {
        // The same contact in both; the file has changes for the log.
        case matched
        // The same call on the same day, with the time different.
        case timeDiffers
        // In the file and not in the log: it would be added.
        case newInFile
        // In the log as confirmed by a source the file covers, but not in the file.
        case missingFromFile
    }

    struct Finding: Identifiable {
        let id = UUID()
        let kind: Kind
        // The file's record. Nil for missingFromFile.
        let fromFile: QSO?
        // The log's contact it matches. Nil for newInFile.
        let inLog: QSO?
        // What would change (empty for newInFile, which adds fromFile as it is).
        let changes: [Change]
        // Why it was found, said after the summary in the window.
        let note: String

        // Checked when the window opens: only pure confirmations.
        var startsChecked: Bool {
            kind == .matched && changes.allSatisfy(\.isConfirmation)
        }

        // Whether applying it would change or add anything.
        var canApply: Bool {
            switch kind {
            case .matched, .timeDiffers: return !changes.isEmpty
            case .newInFile: return fromFile != nil
            case .missingFromFile: return false
            }
        }

        // True if applying it touches anything beyond confirmations: a field,
        // the time, or a new contact. The window asks again before these.
        var affectsAwards: Bool {
            kind != .matched || changes.contains { !$0.isConfirmation }
        }

        // One line for the row: what applying would do.
        var summary: String {
            switch kind {
            case .matched, .timeDiffers:
                return changes.map(\.sentence).joined(separator: "; ")
            case .newInFile:
                return "Add this contact to the log."
            case .missingFromFile:
                return "Confirmed in the log, not in the file. Nothing changes."
            }
        }
    }

    struct Result {
        let findings: [Finding]
        // Matched pairs with nothing to change.
        let agreed: Int
        let fileCount: Int
        let logCount: Int

        var toConfirm: Int { findings.filter { $0.kind == .matched && $0.startsChecked }.count }
        var differ: Int { findings.filter { $0.kind == .matched && !$0.startsChecked }.count }
        var timeDiffers: Int { findings.filter { $0.kind == .timeDiffers }.count }
        var newInFile: Int { findings.filter { $0.kind == .newInFile }.count }
        var missingFromFile: Int { findings.filter { $0.kind == .missingFromFile }.count }

        // The report at the top of the window, in whole sentences.
        var summary: String {
            var parts = [
                "The file has \(count(fileCount, "record", "records")), the log \(count(logCount, "contact", "contacts"))."
            ]
            parts.append(toConfirm == 0 ? "Nothing new to confirm." : "\(count(toConfirm, "contact", "contacts")) to confirm.")
            if differ > 0 { parts.append("\(count(differ, "contact", "contacts")) with fields that differ.") }
            if timeDiffers > 0 { parts.append("\(count(timeDiffers, "contact", "contacts")) with a different time.") }
            if newInFile > 0 { parts.append("\(count(newInFile, "contact", "contacts")) not in the log.") }
            if missingFromFile > 0 {
                parts.append("\(count(missingFromFile, "contact", "contacts")) confirmed in the log but not in the file.")
            }
            parts.append("\(count(agreed, "contact", "contacts")) already agree.")
            return parts.joined(separator: " ")
        }

        private func count(_ number: Int, _ one: String, _ many: String) -> String {
            "\(number) \(number == 1 ? one : many)"
        }
    }

    // Compares a file's records with the log. `log` is every contact in the
    // log; `file` is the records read from the file (LogImport.read).
    static func audit(log: [QSO], file: [QSO]) -> Result {
        // Only the sources the file has any answers for (eQSL, LoTW...).
        // A file from one program says nothing about another's confirmations.
        let sources = QSL.confirmations.filter { source in
            file.contains { !$0[source.status].isEmpty }
        }

        var used = Set<UUID>()
        var findings: [Finding] = []
        var agreed = 0

        for record in file {
            let sameCall = log.indices.filter {
                !used.contains(log[$0].id) && log[$0].call.uppercased() == record.call.uppercased()
            }
            func gap(_ index: Int) -> TimeInterval { abs(log[index].timeOn.timeIntervalSince(record.timeOn)) }

            if let index = sameCall.filter({ gap($0) <= matchSeconds }).min(by: { gap($0) < gap($1) }) {
                used.insert(log[index].id)
                let changes = differences(log[index], record, sources: sources)
                if changes.isEmpty { agreed += 1 }
                findings += rows(.matched, log[index], record, changes: changes, note: "Matched on call and time.")
                continue
            }

            let sameDay = sameCall.filter {
                log[$0].utcDateText == record.utcDateText && gap($0) <= nearSeconds
            }
            if let index = sameDay.min(by: { gap($0) < gap($1) }) {
                used.insert(log[index].id)
                let time = Change(field: "time_on",
                                  sentence: "Time \(log[index].utcClockText) in the log, \(record.utcClockText) in the file",
                                  isConfirmation: false)
                let note = "The same call on the same day, \(Int(gap(index) / 60)) minutes apart."
                findings += rows(.timeDiffers, log[index], record,
                                 changes: [time] + differences(log[index], record, sources: sources), note: note)
                continue
            }

            let note = sameCall.isEmpty
                ? "The log has no contact with this call."
                : "The log has this call, but not on this day or at this time."
            findings.append(Finding(kind: .newInFile, fromFile: record, inLog: nil, changes: [], note: note))
        }

        // Contacts the log has confirmed that the file doesn't mention.
        for qso in log where !used.contains(qso.id) {
            let confirmed = sources.contains { QSL.isYes(qso[$0.status]) }
            if confirmed {
                findings.append(Finding(kind: .missingFromFile, fromFile: nil, inLog: qso, changes: [],
                                        note: "The file has no record of this contact."))
            }
        }

        return Result(findings: findings, agreed: agreed, fileCount: file.count, logCount: log.count)
    }

    // A matched pair's changes as rows. Confirmations go on one row, which
    // starts checked; fields and the time go on another, which doesn't. So a
    // contact that needs both can have its confirmation applied without the
    // field change.
    private static func rows(_ kind: Kind, _ logged: QSO, _ record: QSO, changes: [Change], note: String) -> [Finding] {
        let confirmations = changes.filter(\.isConfirmation)
        let others = changes.filter { !$0.isConfirmation }
        var list: [Finding] = []
        if !confirmations.isEmpty {
            list.append(Finding(kind: .matched, fromFile: record, inLog: logged, changes: confirmations, note: note))
        }
        if !others.isEmpty {
            list.append(Finding(kind: kind, fromFile: record, inLog: logged, changes: others, note: note))
        }
        return list
    }

    // The changes that would make the log's contact agree with the file's
    // record, leaving out the time (that's decided by the caller).
    static func differences(_ logged: QSO, _ record: QSO, sources: [(name: String, status: String, date: String)]) -> [Change] {
        var changes: [Change] = []

        for source in sources where QSL.isYes(record[source.status]) {
            if !QSL.isYes(logged[source.status]) {
                changes.append(Change(field: source.status, sentence: "Mark \(source.name) confirmed",
                                      isConfirmation: true))
            }
            // A date is only filled in where the log has none, so an older
            // date in the log is never overwritten.
            if logged[source.date].isEmpty && !record[source.date].isEmpty {
                changes.append(Change(field: source.date,
                                      sentence: "\(source.name) confirmation date \(spokenADIFDate(record[source.date]))",
                                      isConfirmation: true))
            }
        }

        for field in comparedFields {
            let theirs = normalized(field.adif, record[field.adif])
            let ours = normalized(field.adif, logged[field.adif])
            guard !theirs.isEmpty, theirs != ours else { continue }
            // Many programs don't keep reports, so a blank one in the log is
            // not a difference.
            if ours.isEmpty && field.adif.hasPrefix("rst_") { continue }
            // A grid the log has in more detail (EN63ud, against the file's
            // EN63) keeps its detail.
            if field.adif == "gridsquare" && !ours.isEmpty && ours.hasPrefix(theirs) { continue }
            let was = ours.isEmpty ? "blank" : logged[field.adif]
            changes.append(Change(field: field.adif,
                                  sentence: "\(field.label) \(was) in the log, \(record[field.adif]) in the file",
                                  isConfirmation: false))
        }
        return changes
    }

    // ADIF's 20190118 as 2019-01-18, for reading aloud and on screen. Anything
    // else is shown as it is.
    static func spokenADIFDate(_ text: String) -> String {
        guard text.count == 8, text.allSatisfy(\.isNumber) else { return text }
        let year = text.prefix(4), month = text.dropFirst(4).prefix(2), day = text.suffix(2)
        return "\(year)-\(month)-\(day)"
    }

    // Compares values the way ADIF means them: bands and grids regardless of
    // case, modes too, other text as typed (trimmed).
    static func normalized(_ field: String, _ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch field {
        case "band": return trimmed.lowercased()
        case "mode", "submode", "gridsquare": return trimmed.uppercased()
        default: return trimmed
        }
    }

    // The log's contacts with the chosen findings' changes made, one per
    // contact, in the order first seen. A contact with two rows (its
    // confirmations and its fields) gets both.
    static func updates(for findings: [Finding]) -> [QSO] {
        var order: [UUID] = []
        var changed: [UUID: QSO] = [:]
        for finding in findings where finding.kind == .matched || finding.kind == .timeDiffers {
            guard let logged = finding.inLog, let record = finding.fromFile, !finding.changes.isEmpty else { continue }
            if changed[logged.id] == nil {
                order.append(logged.id)
                changed[logged.id] = logged
            }
            var qso = changed[logged.id]!
            for change in finding.changes {
                // A confirmation, a date or a field: the file's value, as it is.
                // The time is a Date, so it's copied whole.
                if change.field == "time_on" {
                    qso.timeOn = record.timeOn
                } else {
                    qso[change.field] = record[change.field]
                }
            }
            changed[logged.id] = qso
        }
        return order.compactMap { changed[$0] }
    }

    // The one contact a single finding would change, or nil.
    static func updated(_ finding: Finding) -> QSO? {
        updates(for: [finding]).first
    }
}
