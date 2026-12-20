import Foundation

/// Iets wat de tijdlijn zag en waar een klant bij hoort: een sessie van een venster, een TeamViewer-sessie of een gesprek.
public struct TimelineActivity: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case window, teamViewer, call }

    public var start: Date
    public var end: Date
    public var kind: Kind
    /// De venstertitel, de naam van de TeamViewer-sessie of wie er belde.
    public var name: String
    public var client: String

    public init(start: Date, end: Date, kind: Kind, name: String, client: String) {
        self.start = start
        self.end = end
        self.kind = kind
        self.name = name
        self.client = client
    }
}

/// Een voorgestelde tijdregel: werk voor één klant dat nog niet in Tijd schrijven staat.
public struct TimelineProposal: Equatable, Sendable, Identifiable {
    /// Klant en beginminuut: blijft gelijk zolang het voorstel hetzelfde is (om over te slaan).
    public var id: String
    public var client: String
    public var start: Date
    public var end: Date
    /// Hoe lang er gewerkt is (de stukken samen, zonder de gaten ertussen en zonder wat al geschreven is).
    public var seconds: TimeInterval
    public var what: String

    public init(id: String, client: String, start: Date, end: Date, seconds: TimeInterval, what: String) {
        self.id = id
        self.client = client
        self.start = start
        self.end = end
        self.seconds = seconds
        self.what = what
    }
}

extension Timeline {
    /// Voorstellen uit wat de tijdlijn zag. Werk voor dezelfde klant met minder dan `bridge` ertussen wordt één voorstel;
    /// wat al voor de helft onder een tijdregel valt (`booked`) of overgeslagen is (`skipped`, op id) valt weg.
    public static func proposals(_ activities: [TimelineActivity], booked: [ClosedRange<Date>],
                                 skipped: Set<String> = [], bridge: TimeInterval = 600) -> [TimelineProposal] {
        struct Group {
            var client: String
            var start: Date
            var end: Date
            var parts: [ClosedRange<Date>]
            var what: [String]
        }
        var groups: [Group] = []
        let open = activities
            .filter { !$0.client.isEmpty && $0.end > $0.start }
            .filter { covered($0.start...$0.end, by: booked) < $0.end.timeIntervalSince($0.start) / 2 }
            .sorted { $0.start < $1.start }
        for activity in open {
            let range = activity.start...activity.end
            let part = describe(activity)
            if let index = groups.lastIndex(where: { $0.client == activity.client }),
               activity.start.timeIntervalSince(groups[index].end) <= bridge {
                groups[index].end = max(groups[index].end, activity.end)
                groups[index].parts.append(range)
                if !groups[index].what.contains(where: { $0.lowercased() == part.lowercased() }) { groups[index].what.append(part) }
            } else {
                groups.append(Group(client: activity.client, start: activity.start, end: activity.end, parts: [range],
                                    what: [part]))
            }
        }
        return groups.compactMap { group in
            let id = group.client + "|" + String(Int(group.start.timeIntervalSinceReferenceDate / 60))
            guard !skipped.contains(id) else { return nil }
            let what = group.what.filter { !$0.isEmpty }.joined(separator: ", ")
            // Een hoofdletter vooraan, behalve als het eerste woord er al een heeft ("iMac receptie").
            let capital = what.prefix { !$0.isWhitespace }.contains(where: \.isUppercase) ? what
                : what.prefix(1).uppercased() + what.dropFirst()
            let written = union(group.parts.flatMap { part in booked.compactMap { overlap(part, $0) } })
            return TimelineProposal(id: id, client: group.client, start: group.start, end: group.end,
                                    seconds: union(group.parts) - written, what: capital)
        }
    }

    /// Wat er gedaan is, kort: "Kassa-pc via TeamViewer", "gebeld met Robin Smit", "kassa storing" (zonder de klantnaam
    /// en zonder Re:, Fwd: of Opstellen:, want de klant staat er al bij).
    public static func describe(_ activity: TimelineActivity) -> String {
        let name = strip(activity.name, client: activity.client)
        switch activity.kind {
        case .teamViewer: return (name.isEmpty ? activity.client : name) + " via TeamViewer"
        case .call: return "gebeld met " + (activity.name.isEmpty ? activity.client : activity.name)
        case .window: return name
        }
    }

    private static func strip(_ text: String, client: String) -> String {
        var result = text
        if !client.isEmpty { result = result.replacingOccurrences(of: client, with: " ", options: .caseInsensitive) }
        result = result.replacingOccurrences(of: #"^\s*((re|fw|fwd|antw|doorst|opstellen)\s*:\s*)+"#, with: "",
                                             options: [.regularExpression, .caseInsensitive])
        // Losse scheidingstekens die overblijven ("Microsoft 365-beheer – ", "Kassa-pc ").
        result = result.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return result.trimmingCharacters(in: CharacterSet(charactersIn: " –—-·|:,").union(.whitespaces))
    }

    /// Hoeveel van `range` onder de tijdregels valt.
    static func covered(_ range: ClosedRange<Date>, by booked: [ClosedRange<Date>]) -> TimeInterval {
        union(booked.compactMap { overlap(range, $0) })
    }

    private static func overlap(_ a: ClosedRange<Date>, _ b: ClosedRange<Date>) -> ClosedRange<Date>? {
        let lower = max(a.lowerBound, b.lowerBound), upper = min(a.upperBound, b.upperBound)
        return lower < upper ? lower...upper : nil
    }

    /// De lengte van stukken samen, zonder dubbel te tellen wat overlapt.
    static func union(_ ranges: [ClosedRange<Date>]) -> TimeInterval {
        var total: TimeInterval = 0
        var current: ClosedRange<Date>?
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let open = current, range.lowerBound <= open.upperBound {
                current = open.lowerBound...max(open.upperBound, range.upperBound)
            } else {
                if let open = current { total += open.upperBound.timeIntervalSince(open.lowerBound) }
                current = range
            }
        }
        if let open = current { total += open.upperBound.timeIntervalSince(open.lowerBound) }
        return total
    }
}
