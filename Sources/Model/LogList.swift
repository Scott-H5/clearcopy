// LogList.swift
//
// Your logs (CLAUDE.md, v1 item 12): the main log, and any others you
// make with File > New Log… or New Test Log…, for a special event, a
// contest kept apart from rag chews, or trying things out.
//
// Where each one lives, inside Clearcopy's Application Support folder:
//   the main log:  Clearcopy/Logbook.sqlite       (where it always was)
//   other logs:    Clearcopy/Logs/<id>/Logbook.sqlite
// Each log's backups and scanned cards sit beside its file (Backups,
// QSL Cards), so every log has its own. The main log isn't moved: its
// file, backups and cards stay exactly where they were before there was
// more than one log. Other logs' folders are named by a fixed ID, not the
// name you give, so a name can be anything and renaming moves nothing.
//
// A test log is marked when it's made and stays a test log. Nothing in
// one is ever uploaded (every upload path checks Logbook.isTest), and its
// backups aren't copied to your backup folder.
//
// The list itself is kept with the other settings (user defaults, key
// "logs"), with the log in use (key "currentLog"). Foundation only, so
// tools/check-logs.sh can check it.

import Foundation

struct LogInfo: Codable, Equatable {
    var id: UUID
    var name: String
    var isTest: Bool
    var created: Date
    // The profile last used with this log, so opening it brings that
    // profile back (a Field Day log, its Field Day profile and messages).
    // Nil until a profile has been used with it.
    var profileID: UUID?
    // For a contest log (File > New Contest Log…): the contest's ADIF ID
    // ("ARRL-FIELD-DAY"; Contest.swift). Nil for any other log.
    var contest: String?
    // Whether its contacts go up by themselves, as Settings > Uploads
    // says (AutoUploader), or only when you upload or sync by hand: chosen
    // when the log is made, changed with QSL > Upload This Log
    // Automatically, so a log for trying things needn't be remembered and
    // turned off (the author, 29 November 2026). Nil for logs made before
    // then: they upload automatically, as they always did.
    var autoUpload: Bool?

    // A test log never uploads, whatever this says.
    var uploadsAutomatically: Bool { !isTest && (autoUpload ?? true) }

    // The main log's ID never changes, so it can always be found.
    static let mainID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static let main = LogInfo(id: mainID, name: "Main log", isTest: false, created: .distantPast)
    var isMain: Bool { id == Self.mainID }

    // "Main log", or "Contest practice (test log)", for menus and speech.
    var title: String { isTest ? "\(name) (test log)" : name }
}

enum LogList {
    private static let listKey = "logs"
    private static let currentKey = "currentLog"
    // The checks use a settings domain of their own.
    static var defaults = UserDefaults.standard

    // Every log, the main one first, then the others in the order made.
    static var all: [LogInfo] {
        let saved = defaults.data(forKey: listKey).flatMap { try? JSONDecoder().decode([LogInfo].self, from: $0) } ?? []
        return [saved.first(where: \.isMain) ?? .main] + saved.filter { !$0.isMain }
    }

    private static func save(_ logs: [LogInfo]) {
        defaults.set(try? JSONEncoder().encode(logs), forKey: listKey)
    }

    // The log in use: the one chosen last, or the main log.
    static var current: LogInfo {
        let id = defaults.string(forKey: currentKey).flatMap(UUID.init(uuidString:))
        return all.first { $0.id == id } ?? .main
    }

    static func use(_ log: LogInfo) {
        defaults.set(log.id.uuidString, forKey: currentKey)
    }

    // Adds a log to the list (its file is made when it's first opened).
    // An empty name gets one; a name already used gets " 2", " 3" ...
    @discardableResult
    static func add(name: String, isTest: Bool, contest: String? = nil, autoUpload: Bool = true,
                    now: Date = Date()) -> LogInfo {
        var base = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        if base.isEmpty { base = isTest ? "Test log" : "New log" }
        let taken = Set(all.map { $0.name.lowercased() })
        var unique = base, number = 2
        while taken.contains(unique.lowercased()) {
            unique = "\(base) \(number)"
            number += 1
        }
        let log = LogInfo(id: UUID(), name: unique, isTest: isTest, created: now, contest: contest,
                          autoUpload: autoUpload)
        save(all + [log])
        return log
    }

    // Remembers the profile used with a log.
    static func setProfile(_ profileID: UUID, for logID: UUID) {
        var logs = all
        guard let index = logs.firstIndex(where: { $0.id == logID }), logs[index].profileID != profileID else { return }
        logs[index].profileID = profileID
        save(logs)
    }

    // Whether a log's contacts upload by themselves (LogInfo.autoUpload).
    static func setAutoUpload(_ on: Bool, for logID: UUID) {
        var logs = all
        guard let index = logs.firstIndex(where: { $0.id == logID }) else { return }
        logs[index].autoUpload = on
        save(logs)
    }

    // The saved choice, looked up each time, so a change from the menu
    // counts at once. A log not in the list (gone meanwhile) doesn't upload.
    static func uploadsAutomatically(_ logID: UUID) -> Bool {
        all.first { $0.id == logID }?.uploadsAutomatically ?? false
    }

    // Takes a log off the list (its folder is dealt with by the caller).
    // The main log can't be removed.
    static func remove(_ log: LogInfo) {
        guard !log.isMain else { return }
        save(all.filter { $0.id != log.id })
        if current.id == log.id { use(.main) }
    }

    // Where a log's file is, given Clearcopy's Application Support folder.
    static func fileURL(for log: LogInfo, in base: URL) -> URL {
        let folder = log.isMain ? base : base.appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent(log.id.uuidString, isDirectory: true)
        return folder.appendingPathComponent("Logbook.sqlite")
    }

    // Until 1.6.5 the app was called Solid Copy, and kept everything in
    // Application Support/Solid Copy. Called once at launch, before anything
    // else looks in that folder, this moves it to the new name, so the logs,
    // QSL cards and lists come along. Before the move, the whole folder is
    // copied to a backup beside it; the backup is removed only once the move
    // is complete and checked. If the new folder already exists, nothing
    // happens. What happened is kept in renameNotice for a note on first launch.
    static var renameNotice: String?

    static func takeRenameNotice() -> String? {
        defer { renameNotice = nil }
        return renameNotice
    }

    static func moveOldFolderIfNeeded() {
        let fileManager = FileManager.default
        guard let support = try? fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: false) else { return }
        let old = support.appendingPathComponent("Solid Copy", isDirectory: true)
        let new = support.appendingPathComponent("Clearcopy", isDirectory: true)
        let backup = support.appendingPathComponent("Solid Copy backup", isDirectory: true)
        guard fileManager.fileExists(atPath: old.path), !fileManager.fileExists(atPath: new.path) else { return }
        // A backup left by an earlier try that didn't finish. The original
        // folder is still in place, so it's replaced by a fresh copy.
        try? fileManager.removeItem(at: backup)
        do {
            try fileManager.copyItem(at: old, to: backup)
        } catch {
            // The original is untouched; drop the partial copy and try again next launch.
            try? fileManager.removeItem(at: backup)
            renameNotice = "Clearcopy used to be called Solid Copy, and its folder couldn't be copied, so nothing was moved. Your logs are still in the Solid Copy folder and nothing was changed. Please email sc_feedback@icloud.com with the message: \(error.localizedDescription)"
            NSLog("Clearcopy couldn't back up its Solid Copy folder: %@", error.localizedDescription)
            return
        }
        do {
            try fileManager.moveItem(at: old, to: new)
        } catch {
            renameNotice = "Clearcopy used to be called Solid Copy, and its folder couldn't be moved, so your logs are still in the Solid Copy folder. A backup copy is in Application Support/Solid Copy backup. Please email sc_feedback@icloud.com with the message: \(error.localizedDescription)"
            NSLog("Clearcopy couldn't move its Solid Copy folder: %@", error.localizedDescription)
            return
        }
        // Check the main log arrived before the backup is removed.
        let oldLog = old.appendingPathComponent("Logbook.sqlite")
        let movedLog = new.appendingPathComponent("Logbook.sqlite")
        if fileManager.fileExists(atPath: oldLog.path) && !fileManager.fileExists(atPath: movedLog.path) {
            renameNotice = "Clearcopy used to be called Solid Copy. Its folder was moved, but the main log wasn't found in the new folder, so a backup is kept in Application Support/Solid Copy backup. Please email sc_feedback@icloud.com before you change anything."
            NSLog("Clearcopy moved its folder, but the main log was missing afterwards")
            return
        }
        try? fileManager.removeItem(at: backup)
        renameNotice = "Clearcopy used to be called Solid Copy. Your logs, QSL cards and lookup lists have moved to the new Clearcopy folder. Before the move, the app made a backup of the whole folder, and it has removed that backup now that the move is complete. Your settings are unchanged. Saved passwords move to their new names the first time they're used."
    }

    // Clearcopy's own folder: Application Support/Clearcopy.
    static func baseFolder() throws -> URL {
        try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Clearcopy", isDirectory: true)
    }
}
