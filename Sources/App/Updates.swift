// Updates.swift
//
// Clearcopy updating itself, with Sparkle (sparkle-project.org; MIT
// licence, docs/CREDITS.md), so testers and users needn't fetch each new
// version from GitHub (the author, 3 December 2026).
//
// How it works:
//   - Each release on GitHub carries appcast.xml, a small feed naming the
//     newest version and its download (release.sh makes it). Info.plist's
//     SUFeedURL points at the latest release's copy.
//   - Clearcopy reads the feed once a day unless you choose otherwise
//     (Clearcopy > Automatic Updates: Ask Before Installing, Install
//     Automatically, or Never Check by Itself), or when you choose
//     Clearcopy > Check for Updates….
//   - A newer version is offered in Sparkle's own window, with its release
//     notes; Install downloads it, checks it, replaces Clearcopy and
//     opens it again.
//   - The download must carry a signature made with the author's private
//     key (kept in the Keychain), which Info.plist's SUPublicEDKey
//     checks, and it's checked before it's even unpacked
//     (SUVerifyUpdateBeforeExtraction). Sparkle also checks it's signed by
//     the same Apple developer as the copy it replaces. So a download that
//     isn't the author's is refused, even if the feed were tampered with.
//   - Clearcopy is sandboxed, so it can't replace itself: Sparkle's own
//     helper does the install (SUEnableInstallerLauncherService, and the
//     two entitlements that let Clearcopy reach it).
//
// For trying an update before it's published: a feed address given when
// Clearcopy is opened is used instead of the real one, for that launch
// only (Clearcopy is sandboxed, so `defaults write` from Terminal can't
// reach its settings; a launch option can):
//   open -a "Clearcopy" --args -updates.testFeed http://127.0.0.1:8765/appcast.xml
// The signature checks still apply, so only an update signed with the
// author's key installs.

import AppKit
import Sparkle

@MainActor
final class Updates: NSObject, SPUUpdaterDelegate, NSMenuItemValidation {
    static let shared = Updates()
    static let testFeedKey = "updates.testFeed"

    // Sparkle's standard controller: its windows, and the daily check.
    // Started at launch (start), not on creation, so a problem starting it
    // is said in words rather than in Sparkle's own alert at an odd moment.
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)

    func start() {
        do {
            try controller.updater.start()
        } catch {
            // Updates can't run (a damaged copy, say); Clearcopy works on
            // without them, and Activity says why.
            Activity.shared.record("Updates", "Updates", ok: false,
                                   latest: "Checking for updates isn't available: \(error.localizedDescription)")
        }
    }

    // Clearcopy > Check for Updates…: now, with Sparkle's window saying
    // what it found (a newer version, or "You're up to date").
    @objc func checkForUpdates(_ sender: Any?) {
        controller.checkForUpdates(sender)
    }

    // What Clearcopy does about updates. Its state is kept by Sparkle itself
    // (two settings), so there's no second copy to fall out of step.
    enum Mode: Int, CaseIterable {
        // The default: checked once a day, shown in Sparkle's window, and
        // installed only when you choose Install.
        case askFirst = 0
        // Checked once a day, downloaded and installed by themselves.
        case installAutomatically = 1
        // Never checked by themselves; Check for Updates still works.
        case neverCheck = 2

        var title: String {
            switch self {
            case .askFirst: return "Ask Before Installing"
            case .installAutomatically: return "Install Automatically"
            case .neverCheck: return "Never Check by Itself"
            }
        }
    }

    var mode: Mode {
        let updater = controller.updater
        if !updater.automaticallyChecksForUpdates { return .neverCheck }
        return updater.automaticallyDownloadsUpdates ? .installAutomatically : .askFirst
    }

    // Clearcopy > Automatic Updates: the choice in the submenu.
    @objc func setUpdateMode(_ sender: NSMenuItem) {
        guard let chosen = Mode(rawValue: sender.tag) else { return }
        let updater = controller.updater
        switch chosen {
        case .askFirst:
            updater.automaticallyChecksForUpdates = true
            updater.automaticallyDownloadsUpdates = false
        case .installAutomatically:
            updater.automaticallyChecksForUpdates = true
            updater.automaticallyDownloadsUpdates = true
        case .neverCheck:
            updater.automaticallyChecksForUpdates = false
            updater.automaticallyDownloadsUpdates = false
        }
        Speaker.announce(chosen == .neverCheck
            ? "Clearcopy doesn't check for updates by itself. Check for Updates in the Clearcopy menu checks now."
            : chosen == .askFirst
                ? "Clearcopy checks for updates once a day and asks before it installs one."
                : "Clearcopy checks for updates once a day and installs them by itself.")
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(checkForUpdates(_:)):
            return controller.updater.canCheckForUpdates
        case #selector(setUpdateMode(_:)):
            item.state = item.tag == mode.rawValue ? .on : .off
            return true
        default:
            return true
        }
    }

    // The feed: a test one if set (see the top of this file), otherwise
    // Info.plist's. The test feed counts only when the app was started with
    // "-updates.testFeed" on its command line. Why: a value saved in
    // preferences (anything running as the user can write one) would
    // otherwise point updates at another appcast. A command-line flag can't
    // be left behind, so only someone who starts the app that way gets it.
    // Sparkle's signature check still stops unsigned code either way.
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        guard ProcessInfo.processInfo.arguments.contains("-" + Self.testFeedKey) else { return nil }
        let test = UserDefaults.standard.string(forKey: Self.testFeedKey) ?? ""
        return test.isEmpty ? nil : test
    }
}
