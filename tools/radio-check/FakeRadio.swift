// FakeRadio.swift
//
// A pretend Kenwood or Elecraft on a pretend serial port (a "pty": two
// ends, one held here, the other opened by KenwoodClient as if it were a
// USB port). It answers the questions a zero beat asks and moves its
// frequency when told to, so the whole exchange is checked with no radio.

import Foundation

final class FakeRadio: @unchecked Sendable {
    let path: String
    private let end: Int32
    private let lock = NSLock()
    private let elecraft: Bool
    private var values: [String: String]
    private var heard: [String] = []
    private var cwt = false
    private var extended = false
    // How far off the signal is, or nil for none.
    private let signalOffset: Int?
    // The button that turns CWT on does nothing (a radio that won't).
    private let cwtStuck: Bool
    private var tuningUntil = Date.distantPast

    var isKX3: Bool { elecraft }
    var commands: [String] { lock.withLock { heard } }
    var cwtIsOn: Bool { lock.withLock { cwt } }
    var isExtended: Bool { lock.withLock { extended } }

    init(elecraft: Bool, signalOffset: Int?, mode: String = "3", rit: Bool = false, menu: String = "255",
         cwtStuck: Bool = false) {
        self.elecraft = elecraft
        self.signalOffset = signalOffset
        self.cwtStuck = cwtStuck
        values = ["ID": elecraft ? "017" : "023", "FR": "0", "FA": "00014060000", "MD": mode,
                  "RT": rit ? "1" : "0", "MN": menu]
        if elecraft {
            values["OM"] = "AP---F-----02"
            values["RO"] = "+0000"
        }
        var other: Int32 = -1
        var ours: Int32 = -1
        var name = [CChar](repeating: 0, count: 128)
        guard openpty(&ours, &other, &name, nil, nil) == 0 else { fatalError("no pretend port") }
        // Raw before anything is sent, or the pty echoes it back.
        var settings = termios()
        tcgetattr(other, &settings)
        cfmakeraw(&settings)
        tcsetattr(other, TCSANOW, &settings)
        end = ours
        path = String(cString: name)
        // `other` stays open, so the port is there between connections.
        Thread.detachNewThread { [self] in listen() }
    }

    private func listen() {
        var word: [UInt8] = []
        var byte: UInt8 = 0
        while read(end, &byte, 1) == 1 {
            if byte != UInt8(ascii: ";") {
                word.append(byte)
                continue
            }
            let answer = lock.withLock { take(String(decoding: word, as: UTF8.self)) }
            word = []
            if let answer { _ = answer.withUnsafeBufferPointer { write(end, $0.baseAddress, $0.count) } }
        }
    }

    // One command, without its ";". Returns the answer's bytes, or nil for
    // a change (which gets none).
    private func take(_ command: String) -> [UInt8]? {
        func say(_ text: String) -> [UInt8] { Array((text + ";").utf8) }
        heard.append(command)
        switch command {
        case "CA" where !elecraft: return say("CA" + (Date() < tuningUntil ? "1" : "0"))
        case "CA0" where !elecraft: tuningUntil = .distantPast
        case "CA1" where !elecraft:
            // With no signal it looks for longer than Clearcopy waits.
            tuningUntil = Date().addingTimeInterval(signalOffset == nil ? 60 : 0.4)
            move()
        case "SWH28" where elecraft: if !cwtStuck { cwt.toggle() }
        case "SWT28" where elecraft: if cwt { move() }
        case "K3" where elecraft: return say("K3" + (extended ? "1" : "0"))
        case "K30" where elecraft: extended = false
        case "K31" where elecraft: extended = true
        case "DS" where elecraft:
            return Array("DS@1406000".utf8) + [0x80, 0x80 | (extended && cwt ? 0x08 : 0) | 0x04, UInt8(ascii: ";")]
        default:
            return say(values[command].map { command + $0 } ?? "?")
        }
        return nil
    }

    private func move() {
        guard let signalOffset else { return }
        if values["RT"] == "1" {
            if elecraft { values["RO"] = String(format: "%+05d", signalOffset) }
        } else {
            values["FA"] = String(format: "%011d", 14_060_000 + signalOffset)
        }
    }
}
