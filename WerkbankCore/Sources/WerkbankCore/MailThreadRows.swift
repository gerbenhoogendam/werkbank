import Foundation

/// Een gesprek in de maillijst openklikken (zoals in Outlook): onder de bovenste regel staan dan de andere mails van het
/// gesprek, elk op een eigen regel.
public enum MailThreadRows {
    /// De mails onder de bovenste regel (`head`), nieuwste eerst. `messages` zoals Gmail ze geeft (oudste eerst).
    public static func earlier(_ messages: [GmailThreadMessage], head: String) -> [GmailThreadMessage] {
        messages.filter { $0.id != head }.sorted { $0.date > $1.date }
    }

    /// Een regel in de lijst: de bovenste van een gesprek (`earlier` nil) of een mail eronder.
    public struct Position: Equatable {
        public var head: String
        public var earlier: String?

        public init(head: String, earlier: String? = nil) {
            self.head = head
            self.earlier = earlier
        }
    }

    /// De regels zoals ze onder elkaar staan: per gesprek de bovenste (`heads`, de ids uit de lijst) en daaronder wat
    /// `earlier` geeft (leeg als het gesprek dicht is).
    public static func positions(heads: [String], earlier: (String) -> [String]) -> [Position] {
        heads.flatMap { head in [Position(head: head)] + earlier(head).map { Position(head: head, earlier: $0) } }
    }

    /// Volgende of vorige regel (j/k), tot de eerste of laatste. Een eerdere mail die niet meer in beeld is (gesprek
    /// dicht) telt als de bovenste regel van zijn gesprek; staat ook die er niet, dan de eerste regel.
    public static func step(_ current: Position?, by delta: Int, in positions: [Position]) -> Position? {
        guard !positions.isEmpty else { return nil }
        guard let current,
              let index = positions.firstIndex(of: current) ?? positions.firstIndex(of: Position(head: current.head))
        else { return positions.first }
        return positions[min(max(index + delta, 0), positions.count - 1)]
    }
}
