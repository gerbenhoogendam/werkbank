import Foundation

/// Het adresboek als import-CSV voor het VoIP-telefoonboek (nummerherkenning op het toestel). Regels van de eigenaar:
/// personen met een 06-nummer in Mobiel Zakelijk, vaste nummers als aparte bedrijfsregel (voor- en achternaam = het
/// bedrijf) in Werk, elk nummer één keer, achternaam zonder tussenvoegsel, alleen geldige mailadressen.
public enum VoIPExport {
    public static let header = "Initialen;Voornaam;Voorvoegsel;Achternaam;Bedrijf;E-mail;Memo;Mobiel Zakelijk;Mobiel Zakelijk snelkeuze;Mobiel Zakelijk Omschrijving;Werk;Werk snelkeuze;Werk Omschrijving;Fax;Fax snelkeuze;Fax Omschrijving;Mobiel Prive;Mobiel Prive snelkeuze;Mobiel Prive Omschrijving;Thuis;Thuis snelkeuze;Thuis Omschrijving;Work2;Work2 snelkeuze;Work2 Omschrijving;Home2;Home2 snelkeuze;Home2 Omschrijving"
    public static let skippedHeader = "Voornaam;Achternaam;Bedrijf;E-mail;Telefoon;Reden"

    public struct Result: Equatable, Sendable {
        /// nieuwe_contacten.csv (met kop, LF, zonder BOM).
        public var csv: String
        /// niet_geplaatste_contacten.csv.
        public var skipped: String
        public var people = 0
        public var companies = 0
        public var reasons: [String: Int] = [:]
        public var sources = 0
    }

    /// Reden voor een contact waarvan elk nummer al in het huidige VoIP-adresboek staat (regel 10).
    public static let knownReason = "Staat al in het huidige VoIP-adresboek"

    /// Alle nummers van een contact, alleen cijfers (een veld kan er meer bevatten). Ook om de nummers uit het huidige
    /// VoIP-adresboek te halen (`existing`).
    public static func numbers(of contact: ABContact) -> [String] {
        contact.phones.flatMap { ContactImport.numbers($0.value).isEmpty ? [$0.value] : ContactImport.numbers($0.value) }
            .map(normalize)
    }

    /// `existing`: nummers die al in het huidige VoIP-adresboek staan; die worden overgeslagen.
    public static func make(_ contacts: [ABContact], existing: Set<String> = []) -> Result {
        var used = existing
        var lines = [header]
        var skipped = [skippedHeader]
        var result = Result(csv: "", skipped: "", sources: contacts.count)
        for contact in contacts {
            let org = clean(contact.organization)
            let given = clean(contact.givenName).isEmpty ? org : clean(contact.givenName)
            let family = surname(clean(contact.familyName)).isEmpty ? org : surname(clean(contact.familyName))
            let email = contact.emails.map { clean($0.value) }.first(where: isValidEmail) ?? ""
            let numbers = numbers(of: contact)
            var placed = false
            var reason = ""
            func fail(_ text: String) { if reason.isEmpty { reason = text } }
            func taken(_ number: String) -> String { existing.contains(number) ? knownReason : "Nummer staat al in het adresboek" }
            if numbers.isEmpty { fail("Geen telefoonnummer") }
            if given.isEmpty || family.isEmpty { fail(org.isEmpty && clean(contact.givenName).isEmpty ? "Naam én bedrijfsnaam ontbreken" : "Achternaam en bedrijfsnaam ontbreken") }
            for number in numbers {
                if isMobile(number) {
                    guard !given.isEmpty, !family.isEmpty else { continue }
                    guard !used.contains(number) else { fail(taken(number)); continue }
                    used.insert(number)
                    lines.append(row(given: given, family: family, org: org, email: email, mobile: number))
                    result.people += 1
                    placed = true
                } else if isLandline(number) {
                    guard !org.isEmpty else { fail("Vast nummer zonder bedrijfsnaam"); continue }
                    guard !used.contains(number) else { fail(taken(number)); continue }
                    used.insert(number)
                    lines.append(row(given: org, family: org, org: org, email: "", work: number))
                    result.companies += 1
                    placed = true
                } else {
                    fail("Ongeldig of buitenlands nummer")
                }
            }
            if !placed {
                result.reasons[reason, default: 0] += 1
                skipped.append([clean(contact.givenName), clean(contact.familyName), org,
                                contact.emails.map { clean($0.value) }.joined(separator: " "),
                                contact.phones.map { clean($0.value) }.joined(separator: " "), reason].joined(separator: ";"))
            }
        }
        result.csv = lines.joined(separator: "\n") + "\n"
        result.skipped = skipped.joined(separator: "\n") + "\n"
        return result
    }

    private static func row(given: String, family: String, org: String, email: String, mobile: String = "",
                            work: String = "") -> String {
        var fields = [String](repeating: "", count: 28)
        fields[1] = given
        fields[3] = family
        fields[4] = org
        fields[5] = email
        fields[7] = mobile
        fields[10] = work
        return fields.joined(separator: ";")
    }

    /// Geen `;`, regels of onzichtbare tekens in een veld (het bestand heeft geen aanhalingstekens).
    static func clean(_ text: String) -> String {
        let visible = text.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint && $0.properties.generalCategory != .format }
        return String(String.UnicodeScalarView(visible))
            .replacingOccurrences(of: ";", with: " ")
            .components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    static let prefixes: Set<String> = ["van", "de", "der", "den", "het", "'t", "ter", "ten", "te", "in", "op", "von",
                                        "la", "le", "du", "da", "di", "del", "des", "'s", "uit", "aan", "bij", "onder",
                                        "voor", "over", "d'", "l'", "vd", "v.d."]

    /// "van den Top" → "Top"; alleen voorvoegsels blijft wat er stond.
    static func surname(_ family: String) -> String {
        let words = family.split(separator: " ")
        let rest = words.drop { prefixes.contains($0.lowercased()) }
        return rest.isEmpty ? family : rest.joined(separator: " ")
    }

    /// Alleen cijfers; +31 en 0031 worden 0, "+31 (0)6" ook.
    static func normalize(_ number: String) -> String {
        var text = number.replacingOccurrences(of: "(0)", with: "")
        if text.trimmingCharacters(in: .whitespaces).hasPrefix("+") {
            text = text.trimmingCharacters(in: .whitespaces)
            text.removeFirst()
            text = "00" + text
        }
        var digits = text.filter { $0.isASCII && $0.isNumber }
        if digits.hasPrefix("0031") { digits = "0" + digits.dropFirst(4) }
        return digits
    }

    static func isMobile(_ digits: String) -> Bool { digits.count == 10 && digits.hasPrefix("06") }

    static func isLandline(_ digits: String) -> Bool {
        if digits.hasPrefix("0800") || digits.hasPrefix("0900") { return (8...11).contains(digits.count) }
        return digits.count == 10 && digits.hasPrefix("0") && !digits.hasPrefix("06") && !digits.hasPrefix("00")
    }

    static func isValidEmail(_ text: String) -> Bool {
        text.range(of: #"^[A-Za-z0-9._%+'-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$"#, options: .regularExpression) != nil
    }
}
