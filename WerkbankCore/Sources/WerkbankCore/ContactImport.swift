import Foundation

public extension ContactCard {
    /// Als kaart voor het adresboek (alleen de gevulde velden).
    func contact(container: String = "") -> ABContact {
        var contact = ABContact(container: container, givenName: givenName, familyName: familyName,
                                organization: organization, jobTitle: jobTitle)
        if !email.isEmpty { contact.emails = [.init(label: "werk", value: email)] }
        if !workPhone.isEmpty { contact.phones.append(.init(label: "werk", value: workPhone)) }
        if !mobilePhone.isEmpty { contact.phones.append(.init(label: "mobiel", value: mobilePhone)) }
        if !website.isEmpty { contact.urls = [.init(label: "werk", value: website)] }
        let address = ABContact.Address(label: "werk", street: street, postalCode: postalCode, city: city, country: country)
        if !address.isEmpty { contact.addresses = [address] }
        return contact
    }
}

/// Contacten uit een bestand om te importeren: een tabel (CSV, Excel, ook het VoIP-telefoonboek) met kolomnamen in het
/// Nederlands of Engels, of losse tekst (uit een pdf of afbeelding) in blokken zoals een handtekening.
public enum ContactImport {
    /// CSV met `;`, tab of `,` (wat het vaakst in de eerste regel staat), aanhalingstekens zoals gebruikelijk.
    public static func table(csv raw: String) -> [[String]] {
        let text = raw.hasPrefix("\u{FEFF}") ? String(raw.dropFirst()) : raw
        let first = text.prefix { !$0.isNewline }
        let delimiter: Character = [";", "\t", ","].max { a, b in
            first.filter { $0 == a }.count < first.filter { $0 == b }.count
        } ?? ";"
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var chars = text.makeIterator()
        var pending: Character? = nil
        while let c = pending ?? chars.next() {
            pending = nil
            if quoted {
                if c == "\"" {
                    let next = chars.next()
                    if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                } else {
                    field.append(c)
                }
            } else if c == "\"" && field.isEmpty {
                quoted = true
            } else if c == delimiter {
                row.append(field)
                field = ""
            } else if c.isNewline {
                row.append(field)
                field = ""
                if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
                row = []
            } else {
                field.append(c)
            }
        }
        row.append(field)
        if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
        return rows
    }

    enum Column: Equatable { case given, prefix, family, name, org, title, email, mobile, work, home, fax, phone, website,
                             street, postal, city, country, note }

    /// Welk veld een kolomnaam is; nil voor kolommen die er niet toe doen (snelkeuze, omschrijving, initialen).
    static func column(_ header: String) -> Column? {
        let h = header.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        func has(_ words: String...) -> Bool { words.contains { h.contains($0) } }
        if h.isEmpty || has("snelkeuze", "omschrijving", "initia", "type", "label", "gender", "geslacht") { return nil }
        if has("voorvoegsel", "tussenvoegsel") { return .prefix }
        if has("voornaam", "first name", "firstname", "given name") { return .given }
        if has("achternaam", "last name", "lastname", "family name", "surname") { return .family }
        if has("mail") { return .email }
        if has("straat", "street", "adres", "address") { return .street }
        if has("postcode", "zip", "postal") { return .postal }
        if has("woonplaats", "plaats", "city", "stad") { return .city }
        if h == "land" || has("country") { return .country }
        if has("fax") { return .fax }
        if has("mobiel", "mobile", "gsm", "cell") { return .mobile }
        let phone = has("telefoon", "phone", "tel", "nummer") || h.last?.isNumber == true
            || ["werk", "work", "thuis", "home", "privé", "prive"].contains(h)
        if phone && has("thuis", "home", "privé", "prive") { return .home }
        if phone && has("werk", "work", "business", "zakelijk") { return .work }
        if has("telefoon", "phone", "tel") { return .phone }
        if has("bedrijf", "company", "organi", "relatie", "firma") { return .org }
        if has("functie", "job title", "jobtitle") { return .title }
        if has("website", "web", "url", "homepage", "site") { return .website }
        if has("memo", "notitie", "note", "opmerking") { return .note }
        if has("naam", "name") { return .name }
        return nil
    }

    /// Een rij namen is een kop als er minstens twee velden in herkend worden.
    public static func isHeader(_ row: [String]) -> Bool { row.compactMap(column).count >= 2 }

    /// Elke rij onder de kop als contact; lege rijen vallen weg.
    public static func contacts(table rows: [[String]]) -> [ABContact] {
        guard let header = rows.first, isHeader(header) else { return [] }
        let columns = header.map(column)
        return rows.dropFirst().compactMap { row in
            var contact = ABContact()
            var prefix = ""
            var street = ABContact.Address(label: "werk")
            for (index, raw) in row.enumerated() where index < columns.count {
                let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let column = columns[index], !value.isEmpty else { continue }
                switch column {
                case .given: contact.givenName = value
                case .prefix: prefix = value
                case .family: contact.familyName = value
                case .name:
                    if contact.givenName.isEmpty && contact.familyName.isEmpty {
                        (contact.givenName, contact.familyName) = ContactCard.splitName(value)
                    }
                case .org: contact.organization = value
                case .title: contact.jobTitle = value
                case .email:
                    contact.emails += value.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace })
                        .map { .init(label: "werk", value: String($0)) }
                case .mobile, .work, .home, .fax, .phone:
                    let label = [Column.mobile: "mobiel", .work: "werk", .home: "thuis", .fax: "fax"][column] ?? ""
                    contact.phones += numbers(value).map { .init(label: label, value: $0) }
                case .website: contact.urls.append(.init(label: "werk", value: value))
                case .street: street.street = value
                case .postal: street.postalCode = value
                case .city: street.city = value
                case .country: street.country = value
                case .note: contact.note = value
                }
            }
            // Een bedrijfsregel (zoals in het VoIP-telefoonboek: voor- en achternaam zijn het bedrijf) is geen persoon.
            if !contact.organization.isEmpty, contact.givenName == contact.organization,
               contact.familyName == contact.organization {
                contact.givenName = ""
                contact.familyName = ""
            }
            if !prefix.isEmpty { contact.familyName = [prefix, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ") }
            if !street.isEmpty { contact.addresses = [street] }
            let empty = contact.displayName.isEmpty && contact.emails.isEmpty && contact.phones.isEmpty
            return empty ? nil : contact
        }
    }

    /// Losse nummers in één veld (gescheiden door een regel, `/`, `;` of `,`).
    static func numbers(_ value: String) -> [String] {
        value.split(whereSeparator: { $0.isNewline || $0 == "/" || $0 == ";" || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.filter(\.isNumber).count >= 6 }
    }

    /// Tekst uit een pdf of afbeelding: een tabel als de eerste regel een kop is, anders elk blok (tussen lege regels)
    /// als handtekening, alleen blokken met een mailadres of nummer.
    public static func contacts(text: String) -> [ABContact] {
        let rows = table(csv: text)
        if rows.count > 1, isHeader(rows[0]) { return contacts(table: rows) }
        var blocks: [[String]] = [[]]
        for line in text.components(separatedBy: .newlines) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { blocks.append([]) } else { blocks[blocks.count - 1].append(line) }
        }
        return blocks.filter { !$0.isEmpty }.compactMap { lines in
            let block = lines.joined(separator: "\n")
            let email = block.split(whereSeparator: { $0.isWhitespace || $0 == "<" || $0 == ">" || $0 == "," || $0 == ";" })
                .map(String.init).first { $0.contains("@") && $0.contains(".") }
            let card = ContactCard.from(header: email ?? "", signature: block)
            guard !card.email.isEmpty || !card.workPhone.isEmpty || !card.mobilePhone.isEmpty else { return nil }
            return card.contact()
        }
    }
}
