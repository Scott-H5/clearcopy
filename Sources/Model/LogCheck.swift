// LogCheck.swift
//
// Checks each contact against what LoTW and POTA need before you send the log.
// Read only: it says what's missing or wrong, and changes nothing. Fixing is
// done in Edit Contact, and the check can be run again afterwards.
//
// The rules, and where they come from:
//   LoTW (ARRL's "Developer Information: Submitting QSOs to LoTW"):
//     CALL, QSO_DATE and TIME_ON are required, and MODE. BAND or FREQ must be
//     there, for the band. The dates are UTC, as QSO_DATE 8 digits and
//     TIME_ON 4 or 6.
//   POTA (docs.pota.app, "ADIF for POTA reference"):
//     a contact made from a park has MY_SIG set to POTA and MY_SIG_INFO set to
//     the park's reference (such as US-1234). A contact with another station's
//     park (park to park) has SIG POTA and SIG_INFO set to that park.
//     Clearcopy keeps the park in its own fields (My POTA park, POTA park), so
//     a contact with a park but without the POTA fields is reported. Whether
//     POTA's own upload reads the park fields Clearcopy exports is worth
//     confirming with a real upload before relying on this check.
//
// SOTA is not checked: the rules found for it weren't from its own documents.
//
// Pure Foundation logic, so tools/check-logcheck.sh can test it on its own.

import Foundation

enum LogCheck {
    enum Service: String, CaseIterable {
        case lotw = "LoTW"
        case pota = "POTA"
    }

    struct Problem: Equatable {
        let contact: UUID
        let call: String
        let when: String      // the contact's UTC date and time, as shown in the log
        let service: Service
        let text: String      // what's missing, in plain words
    }

    static func problems(in contacts: [QSO], for services: Set<Service> = Set(Service.allCases)) -> [Problem] {
        contacts.flatMap { qso in
            Service.allCases.filter(services.contains).flatMap { service in
                problems(for: qso, service: service).map { text in
                    Problem(contact: qso.id, call: qso.call, when: whenText(qso), service: service, text: text)
                }
            }
        }
    }

    // What's wrong with one contact for one service, in the order you'd fix it. Empty if none.
    static func problems(for qso: QSO, service: Service) -> [String] {
        switch service {
        case .lotw: return lotwProblems(qso)
        case .pota: return potaProblems(qso)
        }
    }

    private static func lotwProblems(_ qso: QSO) -> [String] {
        var found: [String] = []
        if qso.call.isEmpty { found.append("No callsign.") }
        if QSO.date(adifDate: qso["qso_date"], adifTime: qso["time_on"]) == nil {
            found.append("The date or time is missing or not in the form LoTW needs.")
        }
        if qso["mode"].isEmpty { found.append("No mode.") }
        if qso["band"].trimmingCharacters(in: .whitespaces).isEmpty && qso["freq"].isEmpty {
            found.append("No band or frequency.")
        }
        return found
    }

    private static func potaProblems(_ qso: QSO) -> [String] {
        var found: [String] = []
        let myPark = qso["my_pota_ref"].trimmingCharacters(in: .whitespaces)
        if !myPark.isEmpty {
            if qso["my_sig"].uppercased() != "POTA" {
                found.append("Your park is \(myPark), but My special interest group is not POTA.")
            }
            if qso["my_sig_info"].trimmingCharacters(in: .whitespaces).isEmpty {
                found.append("Your park is \(myPark), but My special interest information is empty.")
            }
        }
        let theirPark = qso["pota_ref"].trimmingCharacters(in: .whitespaces)
        if !theirPark.isEmpty {
            if qso["sig"].uppercased() != "POTA" {
                found.append("Their park is \(theirPark), but Special interest group is not POTA.")
            }
            if qso["sig_info"].trimmingCharacters(in: .whitespaces).isEmpty {
                found.append("Their park is \(theirPark), but Special interest information is empty.")
            }
        }
        return found
    }

    // The contact's UTC date and time as the log shows them.
    static func whenText(_ qso: QSO) -> String {
        let date = qso["qso_date"]
        let time = qso["time_on"]
        guard date.count == 8 else { return "\(date) \(time)" }
        let year = date.prefix(4), month = date.dropFirst(4).prefix(2), day = date.suffix(2)
        let clock = time.count >= 4 ? "\(time.prefix(2)):\(time.dropFirst(2).prefix(2))" : time
        return "\(year)-\(month)-\(day) \(clock) UTC"
    }
}
