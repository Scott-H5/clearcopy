// LogBackups.swift
//
// Reads the backups kept in a log's Backups folder (LogDatabase.swift makes
// them): listing them, checking a file really is a log, reading the
// contacts out of one, and naming a new copy. Used by File > Restore from
// Backup and by the Backups window (BackupsWindow.swift).
//
// Nothing here changes a backup. Reading one goes through a copy, because
// opening a log upgrades its table layout, and a backup made by an older
// version must stay exactly as it was.

import Foundation

enum LogBackups {
    // One backup in the folder. `made` comes from its name, in UTC.
    struct Backup {
        let url: URL
        let made: Date
        let size: Int
    }

    // The backups in `folder`, newest first. Names start with the date, so
    // sorting by name sorts by age (the same rule LogDatabase uses).
    static func list(in folder: URL) -> [Backup] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files
            .filter { isBackupName($0.lastPathComponent) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .map { file in
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return Backup(url: file, made: madeDate(of: file), size: size)
            }
    }

    // A file the app may offer as a backup: "Logbook …" ending in ".sqlite".
    static func isBackupName(_ name: String) -> Bool {
        name.hasPrefix("Logbook ") && name.hasSuffix(".sqlite")
    }

    // The date and time in a backup's name, or the distant past if the name
    // doesn't have one (an imported file gets a name with a date too).
    static func madeDate(of file: URL) -> Date {
        let name = file.lastPathComponent
        guard isBackupName(name) else { return .distantPast }
        let middle = name.dropFirst("Logbook ".count).dropLast(".sqlite".count)
        return LogDatabase.backupName.date(from: String(middle)) ?? .distantPast
    }

    // "2026-12-15 09:05 UTC", as shown in the lists.
    static func label(for made: Date) -> String {
        labelFormat.string(from: made)
    }

    private static let labelFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm 'UTC'"
        return formatter
    }()

    // True if the file opens, passes SQLite's check, and has a contacts table.
    // Text files, other databases and damaged files are all refused.
    static func isLog(_ file: URL) -> Bool {
        guard LogDatabase.isIntact(file),
              let database = try? Database(readOnlyURL: file),
              let tables = try? database.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'qso'")
        else { return false }
        return !tables.isEmpty
    }

    // Every contact in a backup, oldest first. Opened from a copy in a
    // temporary folder, which is deleted afterwards, so the backup itself
    // is never changed.
    static func contacts(in file: URL) throws -> [QSO] {
        guard isLog(file) else {
            throw DatabaseError(message: "\(file.lastPathComponent) isn't a Clearcopy log, so it wasn't read.")
        }
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let copy = folder.appendingPathComponent("Logbook.sqlite")
        try manager.copyItem(at: file, to: copy)
        return try LogDatabase(fileURL: copy).loadAll()
    }

    // A name for a new file in `folder` (an imported backup): the current
    // time, moved on a second at a time until no file has that name, so an
    // existing backup is never replaced.
    static func newFile(in folder: URL, now: Date = Date()) -> URL {
        var moment = now
        var candidate = folder.appendingPathComponent("Logbook \(LogDatabase.backupName.string(from: moment)).sqlite")
        while FileManager.default.fileExists(atPath: candidate.path) {
            moment.addTimeInterval(1)
            candidate = folder.appendingPathComponent("Logbook \(LogDatabase.backupName.string(from: moment)).sqlite")
        }
        return candidate
    }
}
