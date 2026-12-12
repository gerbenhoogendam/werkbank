import Foundation

/// Zoeken in de snippets van de mail (`/` en Tab in het opstelveld): op titel én inhoud, zonder op hoofdletters of
/// accenten te letten. Treffers in de titel eerst (begint ermee vóór staat erin), daarna die in de inhoud; verder de
/// volgorde zoals gegeven (op titel).
public enum SnippetSearch {
    public static func matches(_ query: String, titles: [String], texts: [String]) -> [Int] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return Array(titles.indices) }
        var ranked: [(rank: Int, index: Int)] = []
        for index in titles.indices {
            let title = titles[index]
            if let hit = find(query, in: title) {
                ranked.append((hit.lowerBound == title.startIndex ? 0 : 1, index))
            } else if index < texts.count, find(query, in: texts[index]) != nil {
                ranked.append((2, index))
            }
        }
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.map(\.index)
    }

    /// Het stuk `/zoektekst` vóór de cursor als je een snippet zoekt (iPhone): een `/` aan het begin of na witruimte,
    /// daarna hooguit 40 tekens zonder regeleinde. `nil`: niet aan het zoeken.
    public static func trigger(in text: String, cursor: String.Index) -> Range<String.Index>? {
        let before = text[..<cursor]
        guard let slash = before.lastIndex(of: "/") else { return nil }
        let query = before[before.index(after: slash)...]
        guard query.count <= 40, !query.contains(where: \.isNewline) else { return nil }
        if slash > text.startIndex, !text[text.index(before: slash)].isWhitespace { return nil }
        return slash..<cursor
    }

    /// Waar `query` in `text` staat (zonder op hoofdletters of accenten te letten).
    public static func find(_ query: String, in text: String) -> Range<String.Index>? {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return nil }
        return text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
    }

    /// De inhoud op één regel (witruimte samengevoegd, zonder het teken van een afbeelding), en staat de treffer ver
    /// weg, dan vanaf iets ervoor met "…" ervoor: zo is de treffer in één regel te zien.
    public static func excerpt(_ text: String, around query: String, lead: Int = 24) -> String {
        let flat = text.replacingOccurrences(of: "\u{FFFC}", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let hit = find(query, in: flat) else { return flat }
        let offset = flat.distance(from: flat.startIndex, to: hit.lowerBound)
        guard offset > lead + 6 else { return flat }
        return "…" + flat[flat.index(hit.lowerBound, offsetBy: -lead)...].drop(while: { $0 != " " }).dropFirst()
    }
}
