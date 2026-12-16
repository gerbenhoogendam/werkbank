import Foundation

/// Links naar Google Agenda voor een afspraak die via CalDAV in de Agenda van de Mac staat.
public enum GoogleCalendarLink {
    /// Het id van de Google-agenda uit het CalDAV-pad van een agenda ("/calendar/dav/<id>/events/"); nil buiten Google.
    public static func calendarID(fromPath path: String) -> String? {
        let parts = path.split(separator: "/")
        guard parts.count >= 3, parts[0] == "calendar", parts[1] == "dav" else { return nil }
        return String(parts[2]).removingPercentEncoding
    }

    /// Het id van een afspraak bij Google uit de UID: in Google gemaakt is "<id>@google.com"; een UID die al een geldig
    /// id is blijft; anders zet Google er "_" plus de base32hex van de UID van (zo komen afspraken van buiten binnen).
    public static func eventID(uid: String) -> String {
        if uid.hasSuffix("@google.com") { return String(uid.dropLast("@google.com".count)) }
        let valid = uid.count >= 5 && uid.allSatisfy { ("a"..."v").contains($0) || ("0"..."9").contains($0) }
        return valid ? uid : "_" + base32hex(Array(uid.utf8))
    }

    /// De afspraak in Google Agenda. `occurrence`: de oorspronkelijke datum van één keer uit een herhaling.
    public static func event(uid: String, calendarID: String, occurrence: Date? = nil, allDay: Bool = false) -> URL? {
        guard !uid.isEmpty, !calendarID.isEmpty else { return nil }
        var id = eventID(uid: uid)
        if let occurrence {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = allDay ? .current : TimeZone(identifier: "UTC")
            format.dateFormat = allDay ? "yyyyMMdd" : "yyyyMMdd'T'HHmmss'Z'"
            id += "_" + format.string(from: occurrence)
        }
        let eid = Data("\(id) \(calendarID)".utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
            .replacingOccurrences(of: "+", with: "%2B")
            .replacingOccurrences(of: "/", with: "%2F")
        return URL(string: "https://calendar.google.com/calendar/event?eid=\(eid)")
    }

    /// De dag in Google Agenda.
    public static func day(_ date: Date, calendar: Calendar = .current) -> URL {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return URL(string: "https://calendar.google.com/calendar/r/day/\(parts.year ?? 0)/\(parts.month ?? 1)/\(parts.day ?? 1)")!
    }

    static func base32hex(_ bytes: [UInt8]) -> String {
        let alphabet = Array("0123456789abcdefghijklmnopqrstuv")
        var result = ""
        var buffer = 0, bits = 0
        for byte in bytes {
            buffer = buffer << 8 | Int(byte)
            bits += 8
            while bits >= 5 {
                result.append(alphabet[(buffer >> (bits - 5)) & 31])
                bits -= 5
            }
        }
        if bits > 0 { result.append(alphabet[(buffer << (5 - bits)) & 31]) }
        return result
    }
}
