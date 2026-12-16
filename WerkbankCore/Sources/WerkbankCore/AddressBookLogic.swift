import Foundation

/// Een contact zoals het adresboek (⌘4) ermee werkt, los van Contacten: om te matchen, samen te voegen en te
/// synchroniseren. Velden met meer waarden (e-mail, telefoon, website, adres) zijn lijsten; de rest is één waarde.
public struct ABContact: Equatable, Sendable, Identifiable, Codable {
    public struct Labeled: Equatable, Sendable, Codable {
        public var label: String
        public var value: String
        public init(label: String = "", value: String) {
            self.label = label
            self.value = value
        }
    }

    public struct Address: Equatable, Sendable, Codable {
        public var label: String
        public var street: String
        public var postalCode: String
        public var city: String
        public var country: String
        public init(label: String = "", street: String = "", postalCode: String = "", city: String = "",
                    country: String = "") {
            self.label = label
            self.street = street
            self.postalCode = postalCode
            self.city = city
            self.country = country
        }

        public var isEmpty: Bool { (street + postalCode + city).trimmingCharacters(in: .whitespaces).isEmpty }
        var key: String { ABMatch.letters(street) + "|" + ABMatch.letters(city) }
        public var oneLine: String {
            [street, [postalCode, city].filter { !$0.isEmpty }.joined(separator: " "), country]
                .filter { !$0.isEmpty }.joined(separator: ", ")
        }

        /// Terug uit één regel zoals `oneLine` hem schrijft: "Straat 1, 1234 AB Plaats, Land".
        public static func parse(_ line: String, label: String = "") -> Address {
            let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            var address = Address(label: label, street: parts.first ?? "")
            guard parts.count > 1 else { return address }
            let place = parts[1]
            if let match = place.firstMatch(of: #/^(\d{4}\s?[A-Za-z]{2}|\d{4,5})\s+(.+)$/#) {
                address.postalCode = String(match.1)
                address.city = String(match.2)
            } else {
                address.city = place
            }
            address.country = parts.dropFirst(2).joined(separator: ", ")
            return address
        }
    }

    public var id: String
    /// Het adresboek (container) waar het contact in staat.
    public var container: String
    public var givenName: String
    public var familyName: String
    public var organization: String
    public var jobTitle: String
    public var emails: [Labeled]
    public var phones: [Labeled]
    public var urls: [Labeled]
    public var addresses: [Address]
    public var note: String

    public init(id: String = UUID().uuidString, container: String = "", givenName: String = "", familyName: String = "",
                organization: String = "", jobTitle: String = "", emails: [Labeled] = [], phones: [Labeled] = [],
                urls: [Labeled] = [], addresses: [Address] = [], note: String = "") {
        self.id = id
        self.container = container
        self.givenName = givenName
        self.familyName = familyName
        self.organization = organization
        self.jobTitle = jobTitle
        self.emails = emails
        self.phones = phones
        self.urls = urls
        self.addresses = addresses
        self.note = note
    }

    public var fullName: String { [givenName, familyName].filter { !$0.isEmpty }.joined(separator: " ") }
    /// Naam, anders bedrijf, anders het eerste adres.
    public var displayName: String {
        if !fullName.isEmpty { return fullName }
        if !organization.isEmpty { return organization }
        return emails.first?.value ?? phones.first?.value ?? ""
    }

    /// Hoe compleet: naam, bedrijf, functie, e-mail, telefoon, website, adres (0…7).
    public var filledFields: Int {
        [!fullName.isEmpty, !organization.isEmpty, !jobTitle.isEmpty, !emails.isEmpty, !phones.isEmpty, !urls.isEmpty,
         !addresses.isEmpty].filter { $0 }.count
    }
}

// MARK: - Dezelfde persoon

public enum ABMatch {
    static func letters(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }

    public static func emailKey(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Cijfers van een nummer, landcode van Nederland en België weggelaten (+31 6… en 06… zijn hetzelfde).
    public static func phoneKey(_ number: String) -> String {
        var digits = number.filter(\.isNumber)
        for prefix in ["0031", "0032"] where digits.hasPrefix(prefix) { digits = "0" + digits.dropFirst(4) }
        if number.trimmingCharacters(in: .whitespaces).hasPrefix("+"), digits.hasPrefix("31") || digits.hasPrefix("32") {
            digits = "0" + digits.dropFirst(2)
        }
        // "+31 (0)6…" geeft "006…".
        if digits.hasPrefix("00"), !digits.hasPrefix("000") { digits = String(digits.dropFirst()) }
        return digits
    }

    public static func nameKey(_ contact: ABContact) -> String { letters(contact.fullName) }

    /// Zelfde persoon: een gedeeld e-mailadres of telefoonnummer (minstens 8 cijfers), of dezelfde volledige naam
    /// (voor- en achternaam) met hetzelfde bedrijf of bij een van beide geen bedrijf.
    public static func samePerson(_ a: ABContact, _ b: ABContact) -> Bool {
        let emailsA = Set(a.emails.map { emailKey($0.value) }.filter { $0.contains("@") })
        if b.emails.contains(where: { emailsA.contains(emailKey($0.value)) }) { return true }
        let phonesA = Set(a.phones.map { phoneKey($0.value) }.filter { $0.count >= 8 })
        if b.phones.contains(where: { phonesA.contains(phoneKey($0.value)) }) { return true }
        guard !a.givenName.isEmpty, !a.familyName.isEmpty, nameKey(a) == nameKey(b) else { return false }
        let orgA = letters(a.organization), orgB = letters(b.organization)
        return orgA.isEmpty || orgB.isEmpty || orgA == orgB
    }

    /// Groepen van dezelfde persoon (op volgorde van de lijst; een groep van één is geen dubbel).
    public static func groups(_ contacts: [ABContact]) -> [[ABContact]] {
        var parent = Array(contacts.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        // Eerst op sleutel samenbrengen (snel), daarna op naam binnen dezelfde naam.
        var byKey: [String: Int] = [:]
        for (index, contact) in contacts.enumerated() {
            let keys = contact.emails.map { "e:" + emailKey($0.value) }.filter { $0.contains("@") }
                + contact.phones.map { "p:" + phoneKey($0.value) }.filter { $0.count >= 10 }
            for key in keys {
                if let other = byKey[key] { parent[root(index)] = root(other) } else { byKey[key] = index }
            }
        }
        var byName: [String: [Int]] = [:]
        for (index, contact) in contacts.enumerated() where !contact.givenName.isEmpty && !contact.familyName.isEmpty {
            byName[nameKey(contact), default: []].append(index)
        }
        for indices in byName.values where indices.count > 1 {
            for i in indices.dropFirst() where samePerson(contacts[indices[0]], contacts[i]) {
                parent[root(i)] = root(indices[0])
            }
        }
        var order: [Int] = []
        var members: [Int: [ABContact]] = [:]
        for index in contacts.indices {
            let r = root(index)
            if members[r] == nil { order.append(r) }
            members[r, default: []].append(contacts[index])
        }
        return order.compactMap { members[$0] }
    }
}

/// Snel opzoeken wie dezelfde persoon is (op e-mail, telefoon en naam), voor duizenden kaarten tegelijk.
public struct ABIndex: Sendable {
    private let contacts: [ABContact]
    private var byKey: [String: [Int]] = [:]

    public init(_ contacts: [ABContact]) {
        self.contacts = contacts
        for (index, contact) in contacts.enumerated() {
            for key in Self.keys(contact) where byKey[key]?.last != index { byKey[key, default: []].append(index) }
        }
    }

    private static func keys(_ contact: ABContact) -> [String] {
        contact.emails.map { "e:" + ABMatch.emailKey($0.value) }.filter { $0.contains("@") }
            + contact.phones.map { "p:" + ABMatch.phoneKey($0.value) }.filter { $0.count >= 10 }
            + (contact.givenName.isEmpty || contact.familyName.isEmpty ? [] : ["n:" + ABMatch.nameKey(contact)])
    }

    /// Alle kaarten die dezelfde persoon zijn, op volgorde van de lijst.
    public func all(_ contact: ABContact) -> [ABContact] {
        Set(Self.keys(contact).flatMap { byKey[$0] ?? [] }).sorted().map { contacts[$0] }
            .filter { ABMatch.samePerson($0, contact) }
    }

    /// Het eerste contact (op volgorde van de lijst) dat dezelfde persoon is; een gedeeld e-mailadres gaat voor.
    public func match(_ contact: ABContact) -> ABContact? {
        let emails = contact.emails.map { "e:" + ABMatch.emailKey($0.value) }
        if let index = emails.compactMap({ byKey[$0]?.first }).min() { return contacts[index] }
        let candidates = Set(Self.keys(contact).flatMap { byKey[$0] ?? [] }).sorted()
        return candidates.lazy.map { contacts[$0] }.first { ABMatch.samePerson($0, contact) }
    }
}

/// Een kaart uit de mail in gekozen adresboeken verwerken: per adresboek de kaarten van die persoon eerst tot één
/// samenvoegen (de eerste blijft, de rest gaat weg), daarna aanvullen met wat de mail zegt.
/// Wat je in een geopende suggestie aan een bestaande kaart veranderde: per soort veld en oude waarde de nieuwe tekst;
/// leeg betekent dat het veld weggaat.
public enum ABFieldEdit {
    public enum Kind: Hashable, Sendable { case organization, jobTitle, email, phone, url, address }

    public struct Key: Hashable, Sendable {
        public let kind: Kind
        public let value: String
        public init(_ kind: Kind, _ value: String) {
            self.kind = kind
            self.value = value.lowercased().filter { $0.isLetter || $0.isNumber }
        }
    }

    public static func apply(_ edits: [Key: String], to contact: ABContact) -> ABContact {
        guard !edits.isEmpty else { return contact }
        var result = contact
        func edited(_ kind: Kind, _ value: String) -> String? {
            edits[Key(kind, value)].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        if let new = edited(.organization, result.organization) { result.organization = new }
        if let new = edited(.jobTitle, result.jobTitle) { result.jobTitle = new }
        func list(_ items: [ABContact.Labeled], _ kind: Kind) -> [ABContact.Labeled] {
            items.compactMap { item in
                guard let new = edited(kind, item.value) else { return item }
                return new.isEmpty ? nil : ABContact.Labeled(label: item.label, value: new)
            }
        }
        result.emails = list(result.emails, .email)
        result.phones = list(result.phones, .phone)
        result.urls = list(result.urls, .url)
        result.addresses = result.addresses.compactMap { address in
            guard let new = edited(.address, address.oneLine) else { return address }
            return new.isEmpty ? nil : ABContact.Address.parse(new, label: address.label)
        }
        return result
    }
}

public enum ABUpdatePlan {
    /// Zonder schrijfbare notitie (`notesWritable` false) gaat twijfel niet weg: dan worden kaarten met verschillende
    /// gegevens niet samengevoegd en alleen elk aangevuld.
    public static func make(card: ABContact, existing: [ABContact], selected: Set<String>, notesWritable: Bool = true)
        -> (update: [ABContact], remove: [ABContact]) {
        var update: [ABContact] = []
        var remove: [ABContact] = []
        var order: [String] = []
        var byBook: [String: [ABContact]] = [:]
        for contact in existing where selected.contains(contact.id) {
            if byBook[contact.container] == nil { order.append(contact.container) }
            byBook[contact.container, default: []].append(contact)
        }
        for book in order {
            guard let group = byBook[book], let merged = ABMerge.merge(group) else { continue }
            if !notesWritable && merged.note != group[0].note {
                for contact in group {
                    var single = ABMerge.merge(contact, with: card)
                    single.note = contact.note
                    update.append(single)
                }
                continue
            }
            var result = ABMerge.merge(merged, with: card)
            if !notesWritable { result.note = group[0].note }
            update.append(result)
            remove += group.dropFirst()
        }
        return (update, remove)
    }
}

// MARK: - Samenvoegen

public enum ABMerge {
    /// `other` in `base`: lijsten worden aangevuld (niets dubbel), lege velden ingevuld. Staat er bij één waarde al
    /// iets anders, dan blijft dat staan en gaat de andere waarde naar de notitie ("Functie: …"). Outlook-links gaan eruit.
    public static func merge(_ base: ABContact, with other: ABContact) -> ABContact {
        var result = base
        var noteLines: [String] = []
        func single(_ path: WritableKeyPath<ABContact, String>, _ label: String) {
            let mine = result[keyPath: path].trimmingCharacters(in: .whitespaces)
            let theirs = other[keyPath: path].trimmingCharacters(in: .whitespaces)
            guard !theirs.isEmpty else { return }
            if mine.isEmpty {
                result[keyPath: path] = theirs
            } else if ABMatch.letters(mine) != ABMatch.letters(theirs) {
                noteLines.append("\(label): \(theirs)")
            }
        }
        single(\.givenName, "Voornaam")
        single(\.familyName, "Achternaam")
        single(\.organization, "Bedrijf")
        single(\.jobTitle, "Functie")

        for email in other.emails where !result.emails.contains(where: {
            ABMatch.emailKey($0.value) == ABMatch.emailKey(email.value) }) {
            result.emails.append(email)
        }
        for phone in other.phones where !result.phones.contains(where: {
            ABMatch.phoneKey($0.value) == ABMatch.phoneKey(phone.value) }) {
            result.phones.append(phone)
        }
        for url in other.urls where !result.urls.contains(where: {
            ABMatch.letters(urlKey($0.value)) == ABMatch.letters(urlKey(url.value)) }) {
            result.urls.append(url)
        }
        for address in other.addresses where !address.isEmpty && !result.addresses.contains(where: { $0.key == address.key }) {
            result.addresses.append(address)
        }

        var note = result.note
        for line in other.note.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            noteLines.append(line)
        }
        note = appendLines(noteLines, to: note)
        result.note = note
        return ABOutlook.stripped(result).contact
    }

    /// Een hele groep tot één contact; de eerste blijft de basis.
    public static func merge(_ group: [ABContact]) -> ABContact? {
        guard var result = group.first else { return nil }
        for other in group.dropFirst() { result = merge(result, with: other) }
        return result
    }

    /// Regels achter de notitie die er nog niet in staan (lege regels niet).
    static func appendLines(_ lines: [String], to note: String) -> String {
        var existing = note.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var result = note
        for line in lines.map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty && !existing.contains(line) {
            result += (result.isEmpty || result.hasSuffix("\n") ? "" : "\n") + line
            existing.append(line)
        }
        return result
    }

    static func urlKey(_ url: String) -> String {
        var text = url.lowercased()
        for prefix in ["https://", "http://", "www."] where text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        return text.hasSuffix("/") ? String(text.dropLast()) : text
    }
}

// MARK: - Outlook-links

/// De `ms-outlook://people/…`-links die een oude Outlook-koppeling bij elk contact zette.
public enum ABOutlook {
    public static func isOutlookLink(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("ms-outlook:")
    }

    /// Het contact zonder Outlook-links (bij de websites en als regel in de notitie), met het aantal dat eruit ging.
    public static func stripped(_ contact: ABContact) -> (contact: ABContact, removed: Int) {
        var result = contact
        let urls = contact.urls.filter { !isOutlookLink($0.value) }
        var removed = contact.urls.count - urls.count
        result.urls = urls
        let lines = contact.note.components(separatedBy: "\n")
        let kept = lines.filter { line in
            let outlook = line.split(whereSeparator: \.isWhitespace).contains { isOutlookLink(String($0)) }
            if outlook { removed += 1 }
            return !outlook
        }
        result.note = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if result.note == contact.note.trimmingCharacters(in: .whitespacesAndNewlines), removed == 0 { result.note = contact.note }
        return (result, removed)
    }
}

// MARK: - Synchroniseren

/// Twee adresboeken naast elkaar: wat er aan beide kanten bij moet komen, wat aangevuld wordt en welke dubbele
/// contacten binnen een kant samengaan. Niets gaat weg behalve dubbele kaarten, en die gaan eerst in hun groep op.
public struct ABSyncPlan: Equatable, Sendable {
    public struct Side: Equatable, Sendable {
        /// Nieuw in dit adresboek (uit het andere).
        public var create: [ABContact] = []
        /// Bestaande kaarten met hun nieuwe inhoud.
        public var update: [ABContact] = []
        /// Dubbele kaarten die in een andere zijn opgegaan.
        public var remove: [ABContact] = []
    }

    public var left = Side()
    public var right = Side()
    /// Wat bij twijfel naar de notitie ging: contact, en de regels.
    public var doubts: [(name: String, lines: [String])] = []
    /// Groepen die niet zijn samengevoegd omdat de twijfel nergens heen kon.
    public var skipped = 0

    public static func == (a: ABSyncPlan, b: ABSyncPlan) -> Bool {
        a.left == b.left && a.right == b.right && a.skipped == b.skipped && a.doubts.map(\.name) == b.doubts.map(\.name)
            && a.doubts.map(\.lines) == b.doubts.map(\.lines)
    }

    public var isEmpty: Bool {
        left.create.isEmpty && left.update.isEmpty && left.remove.isEmpty
            && right.create.isEmpty && right.update.isEmpty && right.remove.isEmpty
    }

    /// - Parameter notesWritable: kan de notitie niet geschreven worden, dan blijft een groep met twijfel zoals hij is
    ///   (liever dubbel dan iets kwijt); hij staat dan wel bij `doubts`, in `skipped`.
    public static func make(left: [ABContact], right: [ABContact], leftContainer: String,
                            rightContainer: String, notesWritable: Bool = true) -> ABSyncPlan {
        var plan = ABSyncPlan()
        let groups = ABMatch.groups(left + right)
        for group in groups {
            let lefts = group.filter { $0.container == leftContainer }
            let rights = group.filter { $0.container == rightContainer }
            guard let merged = ABMerge.merge(group) else { continue }
            let added = noteAdditions(merged.note, over: group.map(\.note))
            if !added.isEmpty {
                plan.doubts.append((merged.displayName, added))
                if !notesWritable {
                    plan.skipped += 1
                    continue
                }
            }
            apply(merged, to: lefts, container: leftContainer, side: &plan.left)
            apply(merged, to: rights, container: rightContainer, side: &plan.right)
        }
        return plan
    }

    private static func apply(_ merged: ABContact, to existing: [ABContact], container: String, side: inout Side) {
        guard let keep = existing.first else {
            var copy = merged
            copy.id = UUID().uuidString
            copy.container = container
            side.create.append(copy)
            return
        }
        var updated = merged
        updated.id = keep.id
        updated.container = container
        if updated != keep { side.update.append(updated) }
        side.remove += existing.dropFirst()
    }

    /// Regels die in de samengevoegde notitie staan en in geen van de oorspronkelijke.
    static func noteAdditions(_ note: String, over originals: [String]) -> [String] {
        let before = Set(originals.flatMap { $0.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) } })
        return note.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !before.contains($0) }
    }
}

// MARK: - Suggesties uit je mail

public struct ABSuggestion: Equatable, Sendable, Identifiable {
    public var address: String
    public var name: String?
    /// Mails aan dit adres (door jou verstuurd) en mails in totaal.
    public var sent: Int
    public var total: Int
    public var last: Date
    public var id: String { address }

    public init(address: String, name: String?, sent: Int, total: Int, last: Date) {
        self.address = address
        self.name = name
        self.sent = sent
        self.total = total
        self.last = last
    }
}

public enum ABSuggestions {
    /// "Jan Vos | Bedrijf" of "Jan Vos - Bedrijf" in het van-veld: de naam en het bedrijf apart.
    public static func splitDisplayName(_ name: String) -> (name: String, organization: String) {
        for separator in [" | ", " - ", " – "] {
            let parts = name.components(separatedBy: separator)
            if parts.count == 2 {
                return (parts[0].trimmingCharacters(in: .whitespaces), parts[1].trimmingCharacters(in: .whitespaces))
            }
        }
        return (name, "")
    }

    /// Adressen die niets met een persoon te maken hebben.
    public static func isAutomatic(_ address: String) -> Bool {
        let local = address.split(separator: "@").first.map(String.init) ?? address
        let markers = ["noreply", "no-reply", "donotreply", "do-not-reply", "mailer-daemon", "postmaster", "bounce",
                       "notification", "notificaties", "newsletter", "nieuwsbrief", "calendar-notification"]
        return markers.contains { local.contains($0) }
    }

    /// Iedereen aan wie je in de laatste `days` dagen mailde (of die jou mailde als `includeReceived`), die nog niet in
    /// het adresboek staat. Meeste mails eerst.
    public static func build(records: [MailActivityRecord], names: [String: String], own: Set<String>,
                             known: Set<String>, days: Int, now: Date, includeReceived: Bool = false) -> [ABSuggestion] {
        let since = now.addingTimeInterval(-Double(days) * 86_400)
        var byAddress: [String: ABSuggestion] = [:]
        for record in records where record.date >= since {
            let others = record.addresses.filter { !own.contains($0) }
            // Afzender staat eerst; bij een verzonden mail zijn de anderen ontvangers.
            let people = record.isSent ? others : (includeReceived ? Array(others.prefix(1)) : [])
            for address in people where address.contains("@") && !known.contains(address) && !isAutomatic(address) {
                var entry = byAddress[address] ?? ABSuggestion(address: address, name: names[address], sent: 0,
                                                               total: 0, last: record.date)
                entry.total += 1
                if record.isSent { entry.sent += 1 }
                entry.last = max(entry.last, record.date)
                byAddress[address] = entry
            }
        }
        return byAddress.values.sorted {
            ($0.total, $0.last, $1.address) > ($1.total, $1.last, $0.address)
        }
    }
}
