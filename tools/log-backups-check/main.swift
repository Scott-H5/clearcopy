// tools/log-backups-check/main.swift (named main.swift because Swift
// only runs top-level code from a file with that name)
//
// Checks the backup reading and restore code (LogBackups.swift, and
// LogDatabase.replaceAll) on its own, in a temporary folder, without
// opening the app. Run it with:  bash tools/check-log-backups.sh
// Every line should start with PASS.

import Foundation
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { exit(1) } }
let t = Date(timeIntervalSince1970: 1_800_000_000)
do {
  let database = try LogDatabase(fileURL: dir.appendingPathComponent("Logbook.sqlite"))
  for (index, call) in ["W1AW", "K1ABC", "N2XYZ"].enumerated() {
    try database.insert(QSO(call: call, timeOn: t.addingTimeInterval(Double(index) * 60),
                            rstSent: "59", rstReceived: "57", comment: "note \(index)"))
  }

  // A backup is made, named with its time, and listed with it.
  let made = try database.backUp()
  check(LogBackups.isBackupName(made.lastPathComponent), "a new backup has a Clearcopy name")
  let listed = LogBackups.list(in: database.backupsFolder)
  check(listed.count == 1 && listed[0].url.lastPathComponent == made.lastPathComponent, "the backup is listed")
  check(abs(listed[0].made.timeIntervalSinceNow) < 120, "the listed date comes from the backup's name")
  check(listed[0].size > 0, "the listed size is the file's size")
  check(LogBackups.isLog(made), "a backup is recognised as a log")

  // Contacts are read back from the backup, oldest first, with their fields.
  let fromBackup = try LogBackups.contacts(in: made)
  check(fromBackup.map(\.call) == ["W1AW", "K1ABC", "N2XYZ"], "contacts are read from the backup, oldest first")
  check(fromBackup.first?.comment == "note 0", "fields come back from the backup")

  // Reading a backup leaves the file as it was.
  let sizeBefore = try FileManager.default.attributesOfItem(atPath: made.path)[.size] as? Int
  let readAgain = try LogBackups.contacts(in: made)
  let sizeAfter = try FileManager.default.attributesOfItem(atPath: made.path)[.size] as? Int
  check(sizeBefore == sizeAfter && readAgain.count == 3, "reading a backup leaves it unchanged")

  // A restore replaces every contact; a failed one changes nothing.
  try database.insert(QSO(call: "W9QQ", timeOn: t.addingTimeInterval(600)))
  try database.replaceAll(fromBackup)
  check(try database.loadAll().map(\.call) == ["W1AW", "K1ABC", "N2XYZ"], "a restore replaces the whole log")
  do {
    try database.replaceAll([fromBackup[0], fromBackup[0]])  // the same contact twice: the second insert fails
    check(false, "a restore with a repeated contact is refused")
  } catch {
    check(try database.loadAll().map(\.call) == ["W1AW", "K1ABC", "N2XYZ"], "a failed restore keeps the log as it was")
  }

  // A file that isn't a log is refused, and nothing is read from it.
  let text = dir.appendingPathComponent("Notes.sqlite")
  try "just some text".write(to: text, atomically: true, encoding: .utf8)
  check(!LogBackups.isLog(text), "a text file named .sqlite isn't a log")
  do {
    _ = try LogBackups.contacts(in: text)
    check(false, "reading a text file is refused")
  } catch {
    check(true, "reading a text file is refused")
  }
  let empty = dir.appendingPathComponent("Empty.sqlite")
  _ = try Database(url: empty)
  check(!LogBackups.isLog(empty), "a database with no contacts table isn't a log")
  check(!LogBackups.isLog(dir.appendingPathComponent("Missing.sqlite")), "a missing file isn't a log")

  // Older backups sort after newer ones, and show their own date.
  let old = database.backupsFolder.appendingPathComponent("Logbook 2026-11-01 090000Z.sqlite")
  try FileManager.default.copyItem(at: made, to: old)
  let both = LogBackups.list(in: database.backupsFolder)
  check(both.count == 2 && both[0].url.lastPathComponent == made.lastPathComponent && both[1].url.lastPathComponent == old.lastPathComponent, "the newest backup is listed first")
  check(LogBackups.label(for: LogBackups.madeDate(of: old)) == "2026-11-01 09:00 UTC", "an old backup's date is read from its name")
  check(LogBackups.list(in: dir.appendingPathComponent("Nowhere", isDirectory: true)).isEmpty, "a missing folder has no backups")
  check(!LogBackups.isBackupName("Logbook imported.txt") && !LogBackups.isBackupName("Notes.sqlite"), "only Logbook … .sqlite names are backups")

  // A new name for an import never replaces an existing backup.
  let next = LogBackups.newFile(in: database.backupsFolder, now: t)
  try FileManager.default.copyItem(at: made, to: next)
  let after = LogBackups.newFile(in: database.backupsFolder, now: t)
  check(after != next && !FileManager.default.fileExists(atPath: after.path), "a new import name is free")
  print("ALLDONE")
} catch {
  print("FAIL error:", error)
  exit(1)
}
