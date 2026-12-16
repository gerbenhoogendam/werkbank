import Foundation

extension ContactCard {
    /// Alle tekstvelden, in de volgorde van het adresboek.
    static var allFields: [WritableKeyPath<ContactCard, String>] {
        [\.givenName, \.familyName, \.organization, \.jobTitle, \.email, \.workPhone, \.mobilePhone, \.website,
         \.street, \.postalCode, \.city, \.country]
    }

    public var isEmpty: Bool { Self.allFields.allSatisfy { self[keyPath: $0].isEmpty } }

    /// Vult lege velden met die van `other`; wat er al staat blijft.
    public mutating func fillEmpty(with other: ContactCard) {
        for field in Self.allFields where self[keyPath: field].isEmpty {
            self[keyPath: field] = other[keyPath: field].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Alles over de afzender zonder Claude: naam en adres uit het van-veld, de rest uit de handtekening. Geeft het
    /// van-veld geen naam, dan de naam uit de handtekening, of anders uit het mailadres (jan.de.vries@).
    /// `ownDomains`: je eigen mailboxen (adressen of domeinen); een handtekening daarvan is de jouwe of van een collega.
    public static func from(header: String, signature: String, ownDomains: [String] = []) -> ContactCard {
        var card = fromHeader(header)
        card.fillEmpty(with: parseSignature(signature, sender: card, ownDomains: ownDomains))
        if card.displayName.isEmpty { card.fillEmpty(with: nameFromAddress(card.email)) }
        if card.website.isEmpty { card.website = website(fromAddress: card.email) }
        return card
    }

    /// De website bij een zakelijk mailadres (jan@it.voorbeeld.nl → www.voorbeeld.nl); leeg bij gratis mail.
    static func website(fromAddress email: String) -> String {
        guard let host = ClientNaming.domain(ofAddress: email.lowercased()) else { return "" }
        let domain = ClientNaming.registrableDomain(of: host)
        guard domain.contains("."), let first = domain.split(separator: ".").first,
              !freeMail.contains(String(first)) else { return "" }
        return "www." + domain
    }

    /// Wat deze kaart toevoegt aan een contact dat er al is: alleen velden die daar leeg zijn. Een telefoonnummer dat
    /// er al staat (onder welk label ook, `knownPhones`) telt niet; het adres alleen als het contact er nog geen heeft.
    /// Een lege kaart betekent: het contact is al compleet.
    public func additions(to existing: ContactCard, knownPhones: [String] = []) -> ContactCard {
        let clean = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        var new = ContactCard()
        let existingName = existing.displayName.lowercased()
        for field: WritableKeyPath<ContactCard, String> in [\.givenName, \.familyName]
        where existing[keyPath: field].isEmpty && !existingName.contains(clean(self[keyPath: field]).lowercased()) {
            new[keyPath: field] = clean(self[keyPath: field])
        }
        for field: WritableKeyPath<ContactCard, String> in [\.organization, \.jobTitle, \.website]
        where existing[keyPath: field].isEmpty {
            new[keyPath: field] = clean(self[keyPath: field])
        }
        let known = Set((knownPhones + [existing.workPhone, existing.mobilePhone]).map(Self.phoneKey))
        for field: WritableKeyPath<ContactCard, String> in [\.workPhone, \.mobilePhone]
        where existing[keyPath: field].isEmpty && !known.contains(Self.phoneKey(self[keyPath: field])) {
            new[keyPath: field] = clean(self[keyPath: field])
        }
        if (existing.street + existing.postalCode + existing.city).isEmpty {
            for field: WritableKeyPath<ContactCard, String> in [\.street, \.postalCode, \.city, \.country] {
                new[keyPath: field] = clean(self[keyPath: field])
            }
        }
        return new
    }

    /// Een nummer vergelijkbaar maken: alleen cijfers, +31/0031 als 0.
    static func phoneKey(_ number: String) -> String {
        var digits = number.replacingOccurrences(of: "(0)", with: "").filter(\.isASCII).filter(\.isNumber)
        if number.trimmingCharacters(in: .whitespaces).hasPrefix("+") { digits = "00" + digits }
        if digits.hasPrefix("0031") { digits = "0" + digits.dropFirst(4) }
        return digits
    }

    // MARK: Handtekening

    /// Leest de handtekening (de tekst na "Met vriendelijke groet" en dergelijke, anders de laatste regels): naam,
    /// functie, bedrijf, telefoon, mobiel, website en adres. Onderdelen op één regel met | of • ertussen tellen apart.
    /// Alleen het deel van de afzender zelf: geciteerde of doorgestuurde berichten (met de handtekening van een ander)
    /// tellen niet, en een handtekening met een eigen domein (`ownDomains`) ook niet.
    public static func parseSignature(_ text: String, sender: ContactCard = ContactCard(),
                                      ownDomains: [String] = []) -> ContactCard {
        let separators = CharacterSet(charactersIn: "|•·")
        let trim = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—_*"))
        let all = ownPart(text).components(separatedBy: .newlines)
            .flatMap { $0.components(separatedBy: separators) }
            .map { $0.trimmingCharacters(in: trim) }
            .filter { !$0.isEmpty }
        let signOff = all.lastIndex(where: isSignOff)
        let lines = signOff.map { Array(all[($0 + 1)...]) } ?? Array(all.suffix(12))
        if isOwnSignature(lines, sender: sender, ownDomains: ownDomains) { return ContactCard() }

        var card = ContactCard()
        var nameFound = false
        var contactLineSeen = false
        let stem = domainStem(sender.email)
        let senderName = sender.displayName.lowercased()

        for (index, line) in lines.enumerated() {
            let lower = line.lowercased()
            if line.contains("@") || lower.range(of: #"\b(kvk|btw|iban|vat|coc|bic)\b"#, options: .regularExpression) != nil {
                contactLineSeen = true
                continue
            }
            var isContactLine = false
            for (number, mobile) in phones(in: line) {
                isContactLine = true
                if mobile, card.mobilePhone.isEmpty { card.mobilePhone = number }
                if !mobile, card.workPhone.isEmpty { card.workPhone = number }
            }
            if let site = website(in: line) {
                isContactLine = true
                if card.website.isEmpty { card.website = site }
            }
            if let address = postalAddress(in: line) {
                isContactLine = true
                if card.postalCode.isEmpty {
                    card.postalCode = address.postalCode
                    card.city = address.city
                    card.country = address.country
                    card.street = address.street
                    if card.street.isEmpty, index > 0, isStreet(lines[index - 1]) { card.street = lines[index - 1] }
                    if card.country.isEmpty, index + 1 < lines.count, let country = country(lines[index + 1]) {
                        card.country = country
                    }
                }
            }
            if isContactLine || isStreet(line) || country(line) != nil {
                contactLineSeen = true
                continue
            }
            // Wat overblijft is een korte regel tekst: naam, functie of bedrijf. Lange regels (disclaimer) niet.
            let words = line.split(whereSeparator: \.isWhitespace)
            guard line.count <= 50, words.count <= 6, !line.contains(where: \.isNumber) else { continue }
            if isCompany(line) || (!stem.isEmpty && letters(line).hasPrefix(stem)) {
                if card.organization.isEmpty { card.organization = line }
            } else if isJobTitle(lower) {
                if card.jobTitle.isEmpty { card.jobTitle = line }
            } else if !nameFound, looksLikeName(line),
                      signOff != nil || (!senderName.isEmpty && lower.hasPrefix(sender.givenName.lowercased())) {
                nameFound = true
                let split = splitName(line)
                card.givenName = split.given
                card.familyName = split.family
            } else if nameFound, !contactLineSeen, card.organization.isEmpty {
                card.organization = line
            }
        }
        return card
    }

    /// De tekst tot het eerste geciteerde of doorgestuurde bericht ("Op … schreef …:", "Van: … Verzonden: …").
    static func ownPart(_ text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        guard let first = QuoteLevels.headerLevels(lines).firstIndex(where: { $0 > 0 }) else { return text }
        return lines[..<first].joined(separator: "\n")
    }

    /// Een mailadres of website van een eigen domein in de handtekening, terwijl de afzender een ander domein heeft.
    static func isOwnSignature(_ lines: [String], sender: ContactCard, ownDomains: [String]) -> Bool {
        let senderDomain = ClientNaming.domain(ofAddress: sender.email.lowercased()).map(ClientNaming.registrableDomain)
        let own = ownDomains.map { $0.lowercased() }
            .map { $0.contains("@") ? ClientNaming.domain(ofAddress: $0).map(ClientNaming.registrableDomain) ?? "" : $0 }
            .filter { !$0.isEmpty }
            .filter { $0 != senderDomain && !freeMail.contains(String($0.split(separator: ".").first ?? "")) }
        guard !own.isEmpty else { return false }
        return lines.contains { line in
            own.contains { domain in
                line.lowercased().range(of: "(?<![a-z0-9-])" + NSRegularExpression.escapedPattern(for: domain) + "(?![a-z0-9-])",
                                        options: .regularExpression) != nil
            }
        }
    }

    /// "Jan.de.Vries@" → Jan / de Vries; rolladressen (info@) en één woord geven geen naam.
    public static func nameFromAddress(_ email: String) -> ContactCard {
        guard let local = email.split(separator: "@").first?.lowercased() else { return ContactCard() }
        let roles: Set<String> = ["info", "support", "noreply", "no", "contact", "hallo", "hello", "mail", "office",
                                  "admin", "sales", "service", "team", "post", "administratie", "factuur", "facturen",
                                  "billing", "notifications", "reply", "news", "nieuwsbrief", "receptie"]
        let parts = local.split(whereSeparator: { ".-_".contains($0) }).map(String.init)
        guard parts.count >= 2, parts.allSatisfy({ $0.allSatisfy(\.isLetter) }), parts[0].count >= 2,
              roles.isDisjoint(with: parts) else { return ContactCard() }
        let family = parts.dropFirst().enumerated().map { offset, part in
            offset < parts.count - 2 && tussenvoegsels.contains(part) ? part : part.capitalized
        }
        return ContactCard(givenName: parts[0].capitalized, familyName: family.joined(separator: " "))
    }

    // MARK: Herkennen

    private static let tussenvoegsels: Set<String> = ["van", "de", "der", "den", "het", "ter", "ten", "te", "in", "op",
                                                      "'t", "’t", "von", "le", "la", "du", "da", "di"]

    private static let freeMail: Set<String> = ["gmail", "googlemail", "hotmail", "outlook", "live", "icloud", "me",
                                                "mac", "yahoo", "ziggo", "kpnmail", "kpnplanet", "planet", "xs4all",
                                                "home", "hetnet", "casema", "telfort", "upcmail", "msn", "proton",
                                                "protonmail", "zonnet", "chello", "online", "quicknet", "caiway"]

    static func isSignOff(_ line: String) -> Bool {
        guard line.count <= 40 else { return false }
        let pattern = #"^(met\s+)?((vriendelijke|hartelijke|warme|zonnige|fijne|sportieve|beste)\s+)?groet(en|jes)?\b"#
            + #"|^(mvg|m\.v\.g\.?|gr\.?|grt\.?|groetjes|doei|tot\s+(snel|zo|ziens))\b"#
            + #"|^((kind|best|warm)\s+)?regards\b|^best,?$|^cheers\b|^thanks\b|^bedankt\b|^dank\s*(je|u)?\b"#
        return line.lowercased().range(of: pattern, options: .regularExpression) != nil
    }

    /// Telefoonnummers in een regel, met of het mobiel is (label m/mobiel, of 06 / +316).
    static func phones(in line: String) -> [(number: String, mobile: Bool)] {
        let pattern = #"(?<![\w+])(\+|00)?\d[\d \t().\-/]{7,}\d(?!\w)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = line as NSString
        var found: [(String, Bool)] = []
        var labelStart = 0
        for match in regex.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            let number = ns.substring(with: match.range).trimmingCharacters(in: .whitespaces)
            let key = phoneKey(number)
            defer { labelStart = match.range.location + match.range.length }
            guard (9...13).contains(key.count) else { continue }
            let label = ns.substring(with: NSRange(location: labelStart, length: match.range.location - labelStart))
                .lowercased()
            let labelled = label.range(of: #"\b(m|mob|mobiel|mobile|gsm|cell|cellphone)\b"#, options: .regularExpression)
            let work = label.range(of: #"\b(t|tel|telefoon|phone|vast|kantoor|office|p)\b"#, options: .regularExpression)
            found.append((number, labelled != nil || (work == nil && key.hasPrefix("06"))))
        }
        return found
    }

    /// Een webadres in de regel (www.voorbeeld.nl, https://voorbeeld.nl), geen mailadres of sociale media.
    static func website(in line: String) -> String? {
        let pattern = #"^(https?://)?(www\.)?[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}(/\S*)?$"#
        let social = ["linkedin.", "facebook.", "instagram.", "twitter.", "x.com", "youtube.", "tiktok."]
        for token in line.split(whereSeparator: \.isWhitespace) {
            let candidate = token.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[],;:.\"'"))
            let lower = candidate.lowercased()
            guard !lower.contains("@"), lower.contains("."),
                  lower.range(of: pattern, options: .regularExpression) != nil,
                  !social.contains(where: lower.contains) else { continue }
            return candidate
        }
        return nil
    }

    /// "Voorbeeldstraat 1, 1234 AB Plaats, Nederland" of alleen "1234 AB Plaats".
    static func postalAddress(in line: String) -> (street: String, postalCode: String, city: String, country: String)? {
        guard let range = line.range(of: #"(?<!\d)\d{4}\s?[A-Z]{2}(?![A-Za-z])"#, options: .regularExpression) else {
            return nil
        }
        let code = line[range].filter { !$0.isWhitespace }
        let postalCode = "\(code.prefix(4)) \(code.suffix(2))"
        let street = line[..<range.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: ", ").union(.whitespaces))
        let rest = line[range.upperBound...].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        var city = rest.first ?? ""
        if city == city.uppercased() { city = city.capitalized }
        let country = rest.dropFirst().compactMap(country).first ?? ""
        return (street.contains(where: \.isNumber) ? street : "", postalCode, city, country)
    }

    /// "Voorbeeldstraat 12a", "Postbus 123".
    static func isStreet(_ line: String) -> Bool {
        line.range(of: #"^[A-Za-zÀ-ÿ'’.\- ]{3,}\s\d{1,5}(\s?[a-zA-Z]{1,2}|\s?-\s?\d+)?$"#, options: .regularExpression)
            != nil
    }

    static func country(_ line: String) -> String? {
        let countries = ["nederland", "the netherlands", "netherlands", "holland", "belgië", "belgie", "belgium",
                         "duitsland", "germany", "deutschland"]
        return countries.contains(line.lowercased().trimmingCharacters(in: .whitespaces)) ? line : nil
    }

    static func isCompany(_ line: String) -> Bool {
        line.range(of: #"(^|\s)(b\.?v\.?|n\.?v\.?|v\.?o\.?f\.?|gmbh|ltd\.?|inc\.?|llc|holding|groep|group)(\s|$)"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func isJobTitle(_ lower: String) -> Bool {
        let words = ["directeur", "director", "eigenaar", "owner", "manager", "adviseur", "advisor", "consultant",
                     "medewerker", "developer", "ontwikkelaar", "ontwerper", "designer", "projectleider",
                     "founder", "oprichter", "partner", "secretar", "assistent", "assistant", "coördinator",
                     "coordinator", "specialist", "engineer", "hoofd ", "teamleider", "advocaat", "notaris",
                     "makelaar", "architect", "accountant", "boekhoud", "planner", "werkvoorbereider",
                     "marketeer", "redacteur", "editor", "fotograaf", "trainer", "coach", "docent", "beheerder",
                     "stagiair", "verkoper", "accountmanager", "office"]
        return words.contains(where: lower.contains)
            || lower.range(of: #"\b(ceo|cto|cfo|coo|cmo)\b"#, options: .regularExpression) != nil
    }

    /// Eén tot vijf woorden met hoofdletters (tussenvoegsels klein), zonder cijfers of tekens.
    static func looksLikeName(_ line: String) -> Bool {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard (1...5).contains(words.count), let first = words.first?.first, first.isUppercase,
              !line.contains(where: { ":/()&+".contains($0) }) else { return false }
        return words.allSatisfy { word in
            tussenvoegsels.contains(word.lowercased()) || (word.first?.isUppercase ?? false)
        }
    }

    /// Het eerste deel van het domein van een zakelijk mailadres, alleen letters ("voorbeeld-media.nl" → voorbeeldmedia).
    static func domainStem(_ email: String) -> String {
        guard let domain = email.split(separator: "@").last, email.contains("@"),
              let first = domain.split(separator: ".").first else { return "" }
        let stem = letters(String(first))
        return freeMail.contains(stem) || stem.count < 4 ? "" : stem
    }

    private static func letters(_ text: String) -> String { text.lowercased().filter(\.isLetter) }
}
