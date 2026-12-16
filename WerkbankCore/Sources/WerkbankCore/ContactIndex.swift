import Foundation

/// Het alfabet langs de lijst met contacten: A–Z, dan 0 (begint met een cijfer) en # (begint met iets anders).
public enum ContactIndex {
    public static let letters = (65...90).map { String(UnicodeScalar($0)) } + ["0", "#"]

    /// De letter van een naam: de eerste letter zonder accent (É → E), een cijfer → 0, anders #.
    public static func letter(for name: String) -> String {
        guard let first = name.trimmingCharacters(in: .whitespaces).first else { return "#" }
        if first.isNumber { return "0" }
        let plain = String(first).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).uppercased()
        return letters.prefix(26).contains(plain) ? plain : "#"
    }

    /// Plaats in `letters`, om de lijst in dezelfde volgorde te zetten als het alfabet ernaast.
    public static func rank(of name: String) -> Int { letters.firstIndex(of: letter(for: name)) ?? letters.count }
}
