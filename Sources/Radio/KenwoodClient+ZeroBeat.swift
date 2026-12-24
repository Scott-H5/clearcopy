// KenwoodClient+ZeroBeat.swift
//
// Radio > Zero Beat through the built-in driver: the radio tunes itself
// onto the CW signal you're hearing, so its pitch matches your sidetone
// and your signal lands on the other station's frequency. The radio does
// the listening and the tuning; Clearcopy starts it, waits, and reads back
// how far it moved.
//
// The two families start it differently (KenwoodRadio.ZeroBeatStyle):
//
// Kenwood has a command for it: CA1 starts, CA0 stops, and "CA;" answers 1
// while it's still tuning. (Kenwood's TS-990S command reference, "CW Auto
// Tune", which also names the band, CA01. The TS-590's CA names none:
// radio-tested on the TS-590SG, 24 December 2026.)
//
// Elecraft has none, so its buttons are pressed from here: "SWTnn" is a
// tap and "SWHnn" a hold (K3S/K3/KX3/KX2 Programmer's Reference G5, tables
// 7 and 8). SPOT tunes by itself only while CWT, the tuning aid, is on.
// With CWT off, SPOT starts a steady tone for tuning by ear and leaves it
// on. So CWT is read first, switched on if need be, and read again: SPOT
// is never tapped unless CWT is known to be on. CWT is left on, so the
// next zero beat is quicker and nothing is pressed while the radio tunes.
// (Not yet checked on a KX3 or K3.)

import Foundation

// What a zero beat did.
struct ZeroBeatResult: Equatable, Sendable {
    // How far it moved, in hertz; up is positive. nil if the radio doesn't
    // say (the TS-590 has no question for its RIT offset).
    var moved: Int?
    // With RIT on, the radio moves the RIT offset and not the frequency.
    var byRIT = false
    // False if the radio was still looking when time ran out.
    var finished = true
}

extension KenwoodClient {
    // The longest a zero beat may take. Under RadioMonitor's grace for a
    // silent radio (4 seconds), as nothing else is read meanwhile.
    private static let longest: TimeInterval = 3

    func zeroBeat() throws -> ZeroBeatResult {
        guard let style = radio.zeroBeat else { throw RadioFailure.rejected }
        // CW only: in other modes SPOT and CA mean nothing, or are refused.
        guard let mode = KenwoodCAT.mode(try ask("MD"), radio), mode.hasPrefix("CW") else { throw RadioFailure.rejected }
        let byRIT = (try? ask("RT")).map(KenwoodCAT.isOn) ?? false
        let before = try place(byRIT: byRIT)
        let finished: Bool
        switch style {
        case .command(let band):
            finished = try commandZeroBeat(band)
        case .switches(let spot, let cwt):
            try turnOnCWT(cwt)
            try change([spot])
            try waitUntilStill(byRIT: byRIT)
            finished = true
        }
        let after = try place(byRIT: byRIT)
        return ZeroBeatResult(moved: before.flatMap { was in after.map { $0 - was } }, byRIT: byRIT, finished: finished)
    }

    // Kenwood: start, then ask until it says it has stopped. True if it
    // did; false if it was stopped here, out of time.
    private func commandZeroBeat(_ band: String) throws -> Bool {
        try change(["CA\(band)1"])
        let deadline = Date().addingTimeInterval(Self.longest)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
            if try !KenwoodCAT.isOn(ask("CA\(band)")) { return true }
        }
        try change(["CA\(band)0"])
        return false
    }

    // What a zero beat moves: the RIT offset or the frequency of
    // the VFO that receives. nil if the radio has no question for it.
    private func place(byRIT: Bool) throws -> Int? {
        if byRIT { return (try? ask("RO")).flatMap(KenwoodCAT.offset) }
        let vfoB = (try? ask("FR")) == "1"
        return KenwoodCAT.hertz(try ask(vfoB ? "FB" : "FA"))
    }

    // Elecraft: switches CWT on if it's off, and throws unless the radio
    // then says it's on.
    private func turnOnCWT(_ cwt: String) throws {
        // In the radio's menu the same buttons are number keys, so nothing
        // is pressed there. (255 is "not in the menu".)
        guard try ask("MN") == "255" else { throw RadioFailure.rejected }
        if try readCWT() { return }
        try change([cwt])
        // The radio needs a moment to act on a button (Elecraft's reference).
        Thread.sleep(forTimeInterval: 0.3)
        guard try readCWT() else {
            // Not on, or not told truly: put the button back as it was.
            try change([cwt])
            throw RadioFailure.rejected
        }
    }

    // Whether CWT is on. Only the "extended" (K31) form of the display
    // question says so; the radio is put back in the form it was in.
    private func readCWT() throws -> Bool {
        let extended = try ask("K3") == "1"
        if !extended { try change(["K31"]) }
        defer { if !extended { try? change(["K30"]) } }
        guard let on = KenwoodCAT.cwtOn(try ask("DS")) else { throw RadioFailure.rejected }
        return on
    }

    // Elecraft radios don't say when SPOT has finished, so it's over when
    // the radio has stopped moving: at least a second, then no change for
    // over half a second.
    private func waitUntilStill(byRIT: Bool) throws {
        let start = Date()
        var last = try place(byRIT: byRIT)
        var stillSince = start
        while Date().timeIntervalSince(start) < Self.longest {
            Thread.sleep(forTimeInterval: 0.15)
            let now = try place(byRIT: byRIT)
            if now != last {
                last = now
                stillSince = Date()
            } else if Date().timeIntervalSince(start) >= 1, Date().timeIntervalSince(stillSince) >= 0.6 {
                return
            }
        }
    }
}
