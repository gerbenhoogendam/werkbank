import Foundation

/// Klantversie: alleen Google-accounts van de domeinen in de build (`KLANT_DOMEINEN` in Config/Local.xcconfig, niet in
/// git). Een domein erbij is een nieuwe build.
public enum License {
    /// De domeinen uit de build-instelling: gescheiden door komma's of spaties, zonder "@", in kleine letters.
    public static func domains(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0.isWhitespace })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "@")).lowercased() }
            .filter { !$0.isEmpty }
    }

    /// Hoort het mailadres bij een van de domeinen: precies dat domein, zonder subdomeinen; hoofdletters tellen niet.
    public static func allows(email: String, domains: [String]) -> Bool {
        guard let at = email.lastIndex(of: "@") else { return false }
        let own = email[email.index(after: at)...].lowercased()
        return domains.contains { $0.lowercased() == own }
    }
}
