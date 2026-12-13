import Foundation

/// Fuzzy zoeken voor het zoekveld: zonder hoofdletters of accenten. Volgorde van treffers: het begin van de tekst,
/// dan het begin van een woord, dan ergens in de tekst, dan alle letters op volgorde (met gaten). Meerdere woorden in
/// de zoekopdracht moeten allemaal ergens passen.
public enum FuzzyMatch {
    /// Hoe goed `query` op `text` past (hoger is beter), of `nil` als het niet past.
    public static func score(_ query: String, in text: String) -> Int? {
        let words = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return nil }
        let haystack = fold(text)
        var total = 0
        for word in words {
            guard let s = wordScore(word, in: haystack) else { return nil }
            total += s
        }
        // Kortere teksten iets hoger bij gelijke treffer ("Esmee" boven "Esmee bellen over …").
        return total * 10 - min(haystack.count, 200) / 20
    }

    /// De beste score over meerdere velden (titel weegt zwaarder dan de rest).
    public static func best(_ query: String, title: String, other: [String] = []) -> Int? {
        let main = score(query, in: title).map { $0 + 5 }
        let rest = other.compactMap { score(query, in: $0) }.max().map { $0 - 200 }
        return [main, rest].compactMap { $0 }.max()
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "nl_NL"))
    }

    private static func wordScore(_ word: String, in haystack: String) -> Int? {
        if haystack.hasPrefix(word) { return 100 }
        if let range = haystack.range(of: word) {
            let before = range.lowerBound == haystack.startIndex ? nil : haystack[haystack.index(before: range.lowerBound)]
            if let before, !before.isLetter && !before.isNumber { return 80 }
            // Ergens anders een woordbegin met deze tekst?
            var search = range.upperBound
            while let next = haystack.range(of: word, range: search..<haystack.endIndex) {
                let b = haystack[haystack.index(before: next.lowerBound)]
                if !b.isLetter && !b.isNumber { return 80 }
                search = next.upperBound
            }
            return 60
        }
        // Alle letters op volgorde; hoe minder gaten, hoe beter. Minstens drie letters, anders past bijna alles.
        guard word.count >= 3 else { return nil }
        var gaps = 0
        var index = haystack.startIndex
        var started = false
        for char in word {
            var skipped = 0
            while index < haystack.endIndex, haystack[index] != char {
                index = haystack.index(after: index)
                skipped += 1
            }
            guard index < haystack.endIndex else { return nil }
            if started { gaps += skipped }
            started = true
            index = haystack.index(after: index)
        }
        guard gaps <= word.count * 3 else { return nil }
        return max(1, 40 - gaps * 2)
    }
}
