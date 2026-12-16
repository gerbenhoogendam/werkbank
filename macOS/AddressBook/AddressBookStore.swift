import Contacts
import Foundation
import Observation
import WerkbankCore

/// Het adresboek (⌘4 en de contactenkolom): alle adresboeken die macOS kent (iCloud, en Google of Exchange als die in
/// Systeeminstellingen › Internetaccounts met Contacten aan staan), elk met zijn eigen kaarten. Lezen gebeurt buiten
/// de hoofdthread; schrijven gaat per kaart via `CNSaveRequest`. In de testmodus verzonnen adresboeken in het geheugen.
@MainActor
@Observable
final class AddressBookStore {
    static let shared = AddressBookStore()

    struct Book: Identifiable, Hashable {
        let id: String
        let name: String
        var count: Int
        /// iCloud blauw, de rest groen (Google, Exchange, op deze Mac).
        var isICloud: Bool { name.lowercased().contains("icloud") }
        /// Het kopje in de lijst met adresboeken.
        var kind: String {
            if isICloud { return "iCloud" }
            let lower = name.lowercased()
            if lower.contains("@") || lower.contains("google") || lower.contains("gmail") { return "Google" }
            return "Overig"
        }
    }

    struct Group: Identifiable, Hashable {
        let id: String
        let name: String
        let members: Set<String>
    }

    private(set) var books: [Book] = []
    private(set) var groups: [Group] = []
    private(set) var contacts: [ABContact] = [] {
        didSet { sameBooks = Self.sameBooks(contacts) }
    }
    /// Per kaart de adresboeken waarin dezelfde persoon staat (voor de stippen en "Staat in").
    private(set) var sameBooks: [String: [String]] = [:]

    private static func sameBooks(_ contacts: [ABContact]) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for group in ABMatch.groups(contacts) {
            var seen: [String] = []
            for contact in group where !seen.contains(contact.container) { seen.append(contact.container) }
            for contact in group { result[contact.id] = seen }
        }
        return result
    }
    private(set) var isLoading = false
    private(set) var hasAccess = true
    /// Kan de notitie gelezen en geschreven worden (macOS geeft die niet aan elke app).
    private(set) var notesAvailable = true
    @ObservationIgnored private var loaded = false

    static let defaultBookKey = "addressBook.defaultBook"

    /// Waar nieuwe contacten in komen: gekozen, anders het standaardadresboek van macOS.
    var defaultBook: String? {
        get {
            let stored = UserDefaults.standard.string(forKey: Self.defaultBookKey)
            if let stored, books.contains(where: { $0.id == stored }) { return stored }
            return systemDefault ?? books.first?.id
        }
        set { UserDefaults.standard.set(newValue, forKey: Self.defaultBookKey) }
    }
    @ObservationIgnored private var systemDefault: String?

    func book(_ id: String) -> Book? { books.first { $0.id == id } }

    /// Alle e-mailadressen in het adresboek (kleine letters).
    var knownEmails: Set<String> { Set(contacts.flatMap { $0.emails.map { ABMatch.emailKey($0.value) } }) }

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        Task { await reload() }
    }

    func reload() async {
        isLoading = true
        defer { isLoading = false }
        if TestMode.isOn {
            if contacts.isEmpty { applyTestData() }
            return
        }
        guard await ContactBook.access() else {
            hasAccess = false
            return
        }
        hasAccess = true
        let result = await Task.detached(priority: .userInitiated) { Self.readAll() }.value
        books = result.books
        groups = result.groups
        contacts = result.contacts
        notesAvailable = result.notes
        systemDefault = result.systemDefault
    }

    // MARK: Lezen

    private nonisolated static func keys(notes: Bool) -> [CNKeyDescriptor] {
        var keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey, CNContactJobTitleKey,
                    CNContactEmailAddressesKey, CNContactPhoneNumbersKey, CNContactUrlAddressesKey,
                    CNContactPostalAddressesKey]
        if notes { keys.append(CNContactNoteKey) }
        return keys.map { $0 as CNKeyDescriptor }
    }

    private nonisolated static func readAll() -> (books: [Book], groups: [Group], contacts: [ABContact], notes: Bool, systemDefault: String?) {
        let store = CNContactStore()
        let containers = (try? store.containers(matching: nil)) ?? []
        var books: [Book] = []
        var all: [ABContact] = []
        // Zonder het recht op notities weigert macOS de hele vraag; dan zonder.
        var notes = true
        for container in containers {
            let predicate = CNContact.predicateForContactsInContainer(withIdentifier: container.identifier)
            // Per kaart, niet samengevoegd: macOS koppelt dezelfde persoon in twee adresboeken aan elkaar.
            func fetch(_ withNotes: Bool) throws -> [CNContact] {
                let request = CNContactFetchRequest(keysToFetch: keys(notes: withNotes))
                request.predicate = predicate
                request.unifyResults = false
                var result: [CNContact] = []
                try store.enumerateContacts(with: request) { contact, _ in result.append(contact) }
                return result
            }
            var found: [CNContact]
            do {
                found = try fetch(notes)
            } catch {
                notes = false
                found = (try? fetch(false)) ?? []
            }
            let name = container.name.isEmpty ? "Op deze Mac" : container.name
            // macOS laat de notitie zonder entitlement stil weg (lezen geeft dan een uitzondering): per kaart nagaan.
            if found.contains(where: { !$0.isKeyAvailable(CNContactNoteKey) }) { notes = false }
            books.append(Book(id: container.identifier, name: name, count: found.count))
            all += found.map { contact(from: $0, container: container.identifier, notes: notes && $0.isKeyAvailable(CNContactNoteKey)) }
        }
        var groups: [Group] = []
        for group in (try? store.groups(matching: nil)) ?? [] {
            let request = CNContactFetchRequest(keysToFetch: [CNContactIdentifierKey as CNKeyDescriptor])
            request.predicate = CNContact.predicateForContactsInGroup(withIdentifier: group.identifier)
            request.unifyResults = false
            var members = Set<String>()
            try? store.enumerateContacts(with: request) { contact, _ in members.insert(contact.identifier) }
            groups.append(Group(id: group.identifier, name: group.name, members: members))
        }
        // Zonder één kaart is niet te zien of de notitie mag: dan niet.
        return (books, groups.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }, all,
                notes && !all.isEmpty, store.defaultContainerIdentifier())
    }

    private nonisolated static func contact(from c: CNContact, container: String, notes: Bool) -> ABContact {
        // Het label zoals Contacten het bewaart (_$!<Work>!$_), zodat het bij terugschrijven hetzelfde blijft.
        func label(_ raw: String?) -> String { raw ?? "" }
        return ABContact(
            id: c.identifier, container: container, givenName: c.givenName, familyName: c.familyName,
            organization: c.organizationName, jobTitle: c.jobTitle,
            emails: c.emailAddresses.map { .init(label: label($0.label), value: $0.value as String) },
            phones: c.phoneNumbers.map { .init(label: label($0.label), value: $0.value.stringValue) },
            urls: c.urlAddresses.map { .init(label: label($0.label), value: $0.value as String) },
            addresses: c.postalAddresses.map {
                .init(label: label($0.label), street: $0.value.street, postalCode: $0.value.postalCode,
                      city: $0.value.city, country: $0.value.country)
            },
            note: notes ? c.note : "")
    }

    // MARK: Schrijven

    enum Change {
        case create(ABContact)
        case update(ABContact)
        case remove(ABContact)
    }

    /// Voert de wijzigingen uit en leest daarna opnieuw in. Fout: de melding, de rest is dan niet gedaan.
    func apply(_ changes: [Change]) async throws {
        guard !changes.isEmpty else { return }
        if TestMode.isOn {
            for change in changes {
                switch change {
                case .create(let contact): contacts.append(contact)
                case .update(let contact): if let i = contacts.firstIndex(where: { $0.id == contact.id }) { contacts[i] = contact }
                case .remove(let contact): contacts.removeAll { $0.id == contact.id }
                }
            }
            recount()
            return
        }
        let notes = notesAvailable
        try await Task.detached(priority: .userInitiated) {
            let store = CNContactStore()
            try Self.backup(changes, store: store)
            // Per honderd kaarten één opslag: een fout houdt dan niet alles tegen.
            for chunk in stride(from: 0, to: changes.count, by: 100).map({ Array(changes[$0..<min($0 + 100, changes.count)]) }) {
                let request = CNSaveRequest()
                for change in chunk {
                    switch change {
                    case .create(let contact):
                        let new = CNMutableContact()
                        Self.fill(new, from: contact, notes: notes)
                        request.add(new, toContainerWithIdentifier: contact.container)
                    case .update(let contact):
                        guard let existing = Self.card(contact.id, store: store, notes: notes),
                              let mutable = existing.mutableCopy() as? CNMutableContact else { continue }
                        Self.fill(mutable, from: contact, notes: notes)
                        request.update(mutable)
                    case .remove(let contact):
                        guard let existing = Self.card(contact.id, store: store, notes: notes),
                              let mutable = existing.mutableCopy() as? CNMutableContact else { continue }
                        request.delete(mutable)
                    }
                }
                try store.execute(request)
            }
        }.value
        await reload()
    }

    /// Voor elke wijziging of verwijdering eerst de kaarten zoals ze waren als vCard in Application Support
    /// (Werkbank/Adresboek-reservekopie), zodat niets echt kwijt kan. Lukt dat niet, dan wordt er niets gewijzigd.
    private nonisolated static func backup(_ changes: [Change], store: CNContactStore) throws {
        let ids = changes.compactMap { change -> String? in
            switch change {
            case .create: nil
            case .update(let contact), .remove(let contact): contact.id
            }
        }
        guard !ids.isEmpty,
              let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let request = CNContactFetchRequest(keysToFetch: [CNContactVCardSerialization.descriptorForRequiredKeys()])
        request.predicate = CNContact.predicateForContacts(withIdentifiers: ids)
        request.unifyResults = false
        var cards: [CNContact] = []
        try store.enumerateContacts(with: request) { contact, _ in cards.append(contact) }
        let folder = base.appendingPathComponent("Werkbank/Adresboek-reservekopie", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        try CNContactVCardSerialization.data(with: cards)
            .write(to: folder.appendingPathComponent("\(stamp).vcf"), options: .atomic)
    }

    /// Eén kaart, niet samengevoegd met gekoppelde kaarten in andere adresboeken.
    private nonisolated static func card(_ id: String, store: CNContactStore, notes: Bool) -> CNContact? {
        let request = CNContactFetchRequest(keysToFetch: keys(notes: notes))
        request.predicate = CNContact.predicateForContacts(withIdentifiers: [id])
        request.unifyResults = false
        var found: CNContact?
        try? store.enumerateContacts(with: request) { contact, stop in
            found = contact
            stop.pointee = true
        }
        return found
    }

    private nonisolated static func fill(_ target: CNMutableContact, from contact: ABContact, notes: Bool) {
        func label(_ text: String, fallback: String) -> String {
            // Wat uit de mail komt heeft "werk" of "mobiel"; de rest is het label uit Contacten zelf.
            switch text {
            case "werk": CNLabelWork
            case "mobiel": CNLabelPhoneNumberMobile
            case "": fallback
            default: text
            }
        }
        target.givenName = contact.givenName
        target.familyName = contact.familyName
        target.organizationName = contact.organization
        target.jobTitle = contact.jobTitle
        target.emailAddresses = contact.emails.map { CNLabeledValue(label: label($0.label, fallback: CNLabelWork), value: $0.value as NSString) }
        target.phoneNumbers = contact.phones.map {
            CNLabeledValue(label: label($0.label, fallback: CNLabelWork), value: CNPhoneNumber(stringValue: $0.value))
        }
        target.urlAddresses = contact.urls.map { CNLabeledValue(label: label($0.label, fallback: CNLabelWork), value: $0.value as NSString) }
        target.postalAddresses = contact.addresses.map { address in
            let postal = CNMutablePostalAddress()
            postal.street = address.street
            postal.postalCode = address.postalCode
            postal.city = address.city
            postal.country = address.country
            return CNLabeledValue<CNPostalAddress>(label: label(address.label, fallback: CNLabelWork), value: postal)
        }
        if notes && target.isKeyAvailable(CNContactNoteKey) { target.note = contact.note }
    }

    private func recount() {
        for index in books.indices { books[index].count = contacts.filter { $0.container == books[index].id }.count }
    }

    // MARK: Uit de mail

    /// Waar een kaart uit de mail vandaan kwam: onderwerp en datum van de mail, en of er een handtekening was.
    struct MailSource: Hashable {
        var subject = ""
        var date = ""
        var signature = false
    }
    @ObservationIgnored private(set) var mailSources: [String: MailSource] = [:]
    @ObservationIgnored private var mailCards: [String: ABContact] = [:]
    @ObservationIgnored private var mailCardTasks: [String: Task<ABContact?, Never>] = [:]

    /// Wat de nieuwste mail van dit adres zegt: naam uit het van-veld, de rest uit de handtekening. Zonder mail van
    /// dit adres alleen wat het adres zelf geeft. Eén keer per adres opgehaald.
    func mailCard(for address: String, name: String? = nil) async -> ABContact? {
        let key = ABMatch.emailKey(address)
        if let card = mailCards[key] { return card }
        if let running = mailCardTasks[key] { return await running.value }
        let task = Task<ABContact?, Never> {
            var header = name ?? ""
            var signature = ""
            if !TestMode.isOn, readSignatures, let found = await GmailSession.shared.latestMessage(with: key),
               let raw = try? await GmailSession.shared.rawMessageData(id: found.id) {
                let content = await Task.detached(priority: .utility) { MailContentParser.parse(raw) }.value
                signature = ContactCard.signatureText(html: content.displayHTML, subject: content.subject)
                header = content.from
                mailSources[key] = MailSource(subject: content.subject, date: content.date, signature: !signature.isEmpty)
            }
            // "Jan Vos | Bedrijf <jan@…>": het bedrijf apart, en voorrang boven wat de handtekening zegt.
            let display = header.split(separator: "<").first.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"")) } ?? ""
            let split = ABSuggestions.splitDisplayName(display.contains("@") ? "" : display)
            var card = ContactCard.from(header: split.name.isEmpty ? key : "\(split.name) <\(key)>", signature: signature)
            card.email = key
            if !split.organization.isEmpty { card.organization = split.organization }
            return Self.contact(from: card)
        }
        mailCardTasks[key] = task
        let card = await task.value
        mailCards[key] = card
        mailCardTasks[key] = nil
        return card
    }

    /// De kaart uit de mail als die al is opgehaald (zonder te wachten).
    func cachedMailCard(_ address: String) -> ABContact? { mailCards[ABMatch.emailKey(address)] }

    nonisolated static func contact(from card: ContactCard, container: String = "") -> ABContact {
        var contact = ABContact(container: container, givenName: card.givenName, familyName: card.familyName,
                                organization: card.organization, jobTitle: card.jobTitle)
        if !card.email.isEmpty { contact.emails = [.init(label: "werk", value: card.email)] }
        if !card.workPhone.isEmpty { contact.phones.append(.init(label: "werk", value: card.workPhone)) }
        if !card.mobilePhone.isEmpty { contact.phones.append(.init(label: "mobiel", value: card.mobilePhone)) }
        if !card.website.isEmpty { contact.urls = [.init(label: "werk", value: card.website)] }
        let address = ABContact.Address(label: "werk", street: card.street, postalCode: card.postalCode,
                                        city: card.city, country: card.country)
        if !address.isEmpty { contact.addresses = [address] }
        return contact
    }

    /// Uit mail bijwerken › Kijken naar › Handtekeningen: uit, dan alleen naam en adres uit het van-veld.
    @ObservationIgnored var readSignatures = true {
        didSet { if oldValue != readSignatures { mailCards = [:] } }
    }

    // MARK: Nieuw uit mail

    private static let fromMailKey = "addressBook.fromMail"
    /// Per contact de velden die de laatste 14 dagen uit de mail zijn aangevuld (voor "nieuw uit mail").
    private(set) var fromMail: [String: [String]] = {
        let stored = UserDefaults.standard.dictionary(forKey: AddressBookStore.fromMailKey) as? [String: [String: Any]] ?? [:]
        let since = Date().addingTimeInterval(-14 * 86_400).timeIntervalSince1970
        return stored.compactMapValues { entry in
            guard (entry["date"] as? Double ?? 0) > since else { return nil }
            return entry["fields"] as? [String]
        }
    }()

    func noteFromMail(_ fields: [String], contactID: String) {
        guard !fields.isEmpty else { return }
        fromMail[contactID] = Array(Set((fromMail[contactID] ?? []) + fields))
        guard !TestMode.isOn else { return }
        var stored = UserDefaults.standard.dictionary(forKey: Self.fromMailKey) as? [String: [String: Any]] ?? [:]
        stored[contactID] = ["fields": fromMail[contactID] ?? [], "date": Date().timeIntervalSince1970]
        UserDefaults.standard.set(stored, forKey: Self.fromMailKey)
    }

    /// De laatste mail met dit contact (uit `MailActivityStore`).
    func lastMail(_ contact: ABContact) -> Date? {
        let emails = Set(contact.emails.map { ABMatch.emailKey($0.value) })
        guard !emails.isEmpty else { return nil }
        return MailActivityStore.shared.records.lazy.filter { $0.addresses.contains(where: emails.contains) }.map(\.date).max()
    }

    /// Het contact met dit adres, of anders (zelfde volledige naam) wie het waarschijnlijk is.
    func match(_ contact: ABContact) -> ABContact? {
        let emails = Set(contact.emails.map { ABMatch.emailKey($0.value) })
        if let byEmail = contacts.first(where: { $0.emails.contains { emails.contains(ABMatch.emailKey($0.value)) } }) {
            return byEmail
        }
        return contacts.first { ABMatch.samePerson($0, contact) }
    }

    // MARK: Testmodus

    private func applyTestData() {
        let icloud = "test-icloud", google = "test-google"
        books = [Book(id: icloud, name: "iCloud", count: 0), Book(id: google, name: "gh@voorbeeld.nl", count: 0)]
        systemDefault = icloud
        typealias L = ABContact.Labeled
        contacts = [
            ABContact(container: icloud, givenName: "Lotte", familyName: "de Vries", organization: "Bakkerij Zon",
                      jobTitle: "Eigenaar", emails: [L(label: "werk", value: "lotte@voorbeeld.nl")],
                      phones: [L(label: "mobiel", value: "06 98 76 54 32")],
                      addresses: [.init(label: "werk", street: "Dorpsstraat 2", postalCode: "1234 AB", city: "Zonhoven")]),
            ABContact(container: icloud, givenName: "Robin", familyName: "Smit", organization: "Studio Licht",
                      emails: [L(label: "werk", value: "robin@voorbeeld.nl")],
                      phones: [L(label: "mobiel", value: "06 55 44 33 22")],
                      urls: [L(value: "ms-outlook://people/AAMkVOORBEELD=?accountKey=0")]),
            ABContact(container: icloud, givenName: "Jan", familyName: "Vos", organization: "Hoveniers Vos",
                      jobTitle: "Eigenaar", emails: [L(label: "werk", value: "jan@voorbeeld.nl")],
                      addresses: [.init(label: "werk", street: "Tuinpad 1", city: "Hasselt")]),
            ABContact(container: icloud, givenName: "Mila", familyName: "Stam", phones: [L(value: "0612345678")]),
            ABContact(container: icloud, givenName: "Mila", familyName: "Stam", organization: "Hoveniers Vos",
                      emails: [L(label: "werk", value: "mila@voorbeeld.nl")]),
            ABContact(container: google, givenName: "Jan", familyName: "Vos", jobTitle: "Hovenier",
                      emails: [L(label: "werk", value: "jan@voorbeeld.nl")], phones: [L(label: "werk", value: "0475 44 55 66")],
                      addresses: [.init(label: "werk", street: "Tuinpad 11", city: "Hasselt")]),
            ABContact(container: google, givenName: "Eva", familyName: "Kok", organization: "Kok Administratie",
                      emails: [L(label: "werk", value: "eva@voorbeeld.nl")], phones: [L(label: "werk", value: "010 765 43 21")]),
            ABContact(container: google, organization: "Bakkerij Zon", emails: [L(value: "info@voorbeeld.nl")],
                      note: "ms-outlook://people/AAMkVOORBEELD2=?accountKey=0"),
        ]
        groups = [Group(id: "test-klanten", name: "Klanten",
                        members: Set(contacts.filter { !$0.organization.isEmpty }.prefix(4).map(\.id)))]
        if let robin = contacts.first(where: { $0.givenName == "Robin" }) { fromMail[robin.id] = ["Telefoon", "Functie"] }
        recount()
    }
}
