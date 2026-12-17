import Contacts
import Foundation
import Observation
import WerkbankCore

/// Het adresboek (⌘5 en de contactenkolom): alle adresboeken die macOS kent (iCloud, en Google of Exchange als die in
/// Systeeminstellingen › Internetaccounts met Contacten aan staan), elk met zijn eigen kaarten. Lezen gebeurt buiten
/// de hoofdthread; schrijven gaat per kaart via `CNSaveRequest`. In de testmodus verzonnen adresboeken in het geheugen.
@MainActor
@Observable
final class AddressBookStore {
    static let shared = AddressBookStore()

    struct Book: Identifiable, Hashable, Codable {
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

    struct Group: Identifiable, Hashable, Codable {
        let id: String
        let name: String
        let members: Set<String>
    }

    private(set) var books: [Book] = []
    private(set) var groups: [Group] = []
    private(set) var contacts: [ABContact] = [] {
        didSet { rebuildDerived() }
    }
    /// Op achternaam gesorteerd (voor de lijsten); bijgewerkt na elke wijziging, buiten de hoofddraad berekend.
    private(set) var sortedContacts: [ABContact] = []
    /// Per kaart de adresboeken waarin dezelfde persoon staat (voor de stippen en "Staat in").
    private(set) var sameBooks: [String: [String]] = [:]
    @ObservationIgnored private var index = ABIndex([])
    /// Hoeveel personen (met een naam) bij een bedrijf staan.
    @ObservationIgnored private(set) var peopleAtOrganization: [String: Int] = [:]
    @ObservationIgnored private var derivedTask: Task<Void, Never>?

    /// Telt op bij elke wijziging van de contacten (om berekeningen opnieuw te laten doen).
    private(set) var version = 0

    private func rebuildDerived() {
        suggestionCache = [:]
        version += 1
        let snapshot = contacts
        derivedTask?.cancel()
        derivedTask = Task {
            let derived = await Task.detached(priority: .userInitiated) { Self.derive(snapshot) }.value
            guard !Task.isCancelled else { return }
            index = derived.index
            peopleAtOrganization = derived.organizations
            sameBooks = derived.sameBooks
            sortedContacts = derived.sorted
        }
    }

    private nonisolated static func derive(_ contacts: [ABContact])
        -> (sorted: [ABContact], sameBooks: [String: [String]], index: ABIndex, organizations: [String: Int]) {
        var sameBooks: [String: [String]] = [:]
        for group in ABMatch.groups(contacts) {
            var seen: [String] = []
            for contact in group where !seen.contains(contact.container) { seen.append(contact.container) }
            for contact in group { sameBooks[contact.id] = seen }
        }
        var organizations: [String: Int] = [:]
        for contact in contacts where !contact.fullName.isEmpty && !contact.organization.isEmpty {
            organizations[contact.organization, default: 0] += 1
        }
        let keyed = contacts.map { contact -> (String, ABContact) in
            let key = contact.familyName.isEmpty ? contact.displayName : contact.familyName + " " + contact.givenName
            return (key.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil), contact)
        }
        let sorted = keyed.sorted { $0.0 < $1.0 }.map(\.1)
        return (sorted, sameBooks, ABIndex(contacts), organizations)
    }

    @ObservationIgnored private var suggestionCache: [String: [ABSuggestion]] = [:]

    /// De suggesties uit de mail; één keer berekend tot de contacten of de mail veranderen.
    func suggestions(days: Int) -> [ABSuggestion] {
        let activity = MailActivityStore.shared
        let key = "\(days)-\(activity.records.count)-\(activity.records.last?.id ?? "")-\(GmailSession.shared.ownAddresses.count)"
        if let cached = suggestionCache[key] { return cached }
        let result = ABSuggestions.build(records: activity.records, names: activity.names,
                                         own: GmailSession.shared.ownAddresses, known: knownEmails, days: days, now: Date())
        suggestionCache[key] = result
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

    /// Een lopende lezing; wie tijdens het lezen opnieuw vraagt, wacht erop en krijgt er nog één ronde achteraan
    /// (opslaan, Contacten-melding en vastleggen tegelijk lazen anders elk alle contacten).
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var loadAgain = false

    func reload() async {
        if let loading { loadAgain = true; await loading.value; return }
        let task = Task { repeat { loadAgain = false; await load() } while loadAgain }
        loading = task
        await task.value
        loading = nil
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        if TestMode.isOn {
            if contacts.isEmpty { applyTestData() }
            return
        }
        // Eerst wat de vorige keer gelezen is (meteen te zien), daarna vers uit Contacten.
        if contacts.isEmpty, let cached = await Task.detached(priority: .userInitiated, operation: { Self.readCache() }).value {
            hasAccess = true
            use(cached)
        }
        if mailCards.isEmpty {
            let stored = await Task.detached(priority: .utility) { Self.readMailCache() }.value
            for (key, entry) in stored where mailCards[key] == nil {
                mailCards[key] = entry.card
                mailSources[key] = entry.source
                mailFetched[key] = entry.fetched
            }
        }
        guard await ContactBook.access() else {
            hasAccess = false
            return
        }
        hasAccess = true
        let result = await Task.detached(priority: .userInitiated) { Self.readAll() }.value
        let snapshot = Snapshot(books: result.books, groups: result.groups, contacts: result.contacts, notes: result.notes,
                                systemDefault: result.systemDefault)
        use(snapshot)
        Task.detached(priority: .utility) { Self.writeCache(snapshot) }
    }

    // MARK: Bewaard op schijf

    /// Wat er de vorige keer uit Contacten kwam, om niet elke keer vanaf nul te beginnen.
    struct Snapshot: Codable, Sendable {
        var books: [Book]
        var groups: [Group]
        var contacts: [ABContact]
        var notes: Bool
        var systemDefault: String?
    }

    private func use(_ snapshot: Snapshot) {
        books = snapshot.books
        groups = snapshot.groups
        contacts = snapshot.contacts
        notesAvailable = snapshot.notes
        systemDefault = snapshot.systemDefault
        var seen = Set<String>()
        ClientDirectory.shared.companies = snapshot.contacts.map { $0.organization.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    private nonisolated static func cacheFile(_ name: String) -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Werkbank/\(name)")
    }

    private nonisolated static func readCache() -> Snapshot? {
        guard let url = cacheFile("Adresboek-cache.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    private nonisolated static func writeCache(_ snapshot: Snapshot) {
        guard let url = cacheFile("Adresboek-cache.json"), let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    struct StoredMailCard: Codable, Sendable {
        var card: ABContact
        var source: MailSource?
        var fetched: Date
    }

    /// -2: opnieuw gelezen sinds handtekeningen uit citaten en van eigen domeinen niet meer meetellen (16 dec).
    private nonisolated static let mailCacheName = "Adresboek-mailkaarten-2.json"

    /// Kaarten uit de mail, twee weken bewaard.
    private nonisolated static func readMailCache() -> [String: StoredMailCard] {
        guard let url = cacheFile(mailCacheName), let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode([String: StoredMailCard].self, from: data) else { return [:] }
        let since = Date().addingTimeInterval(-14 * 86_400)
        return stored.filter { $0.value.fetched > since }
    }

    @ObservationIgnored private var mailFetched: [String: Date] = [:]
    @ObservationIgnored private var mailSaveTask: Task<Void, Never>?

    private func saveMailCardsSoon() {
        guard !TestMode.isOn, readSignatures else { return }
        mailSaveTask?.cancel()
        mailSaveTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            var stored: [String: StoredMailCard] = [:]
            for (key, card) in mailCards {
                stored[key] = StoredMailCard(card: card, source: mailSources[key], fetched: mailFetched[key] ?? Date())
            }
            Task.detached(priority: .utility) {
                guard let url = Self.cacheFile(Self.mailCacheName), let data = try? JSONEncoder().encode(stored)
                else { return }
                try? data.write(to: url, options: [.atomic, .completeFileProtection])
            }
        }
    }

    // MARK: Synchroniseren

    static let dailySyncKey = "addressBook.dailySync"
    static let lastSyncKey = "addressBook.lastSync"
    static let syncLeftKey = "addressBook.syncLeft"
    static let syncRightKey = "addressBook.syncRight"

    func syncPlan(left: String, right: String) -> ABSyncPlan? {
        guard !left.isEmpty, !right.isEmpty, left != right else { return nil }
        return ABSyncPlan.make(left: contacts.filter { $0.container == left },
                               right: contacts.filter { $0.container == right },
                               leftContainer: left, rightContainer: right, notesWritable: notesAvailable)
    }

    func sync(_ plan: ABSyncPlan) async throws {
        try await apply([plan.left, plan.right].flatMap { side in
            side.create.map { .create($0) } + side.update.map { .update($0) } + side.remove.map { .remove($0) }
        })
        UserDefaults.standard.set(Date(), forKey: Self.lastSyncKey)
    }

    @ObservationIgnored private var dailyTask: Task<Void, Never>?

    /// Elke dag vanzelf (Synchroniseren › Regels): elk uur kijken of de laatste sync een dag geleden is.
    func startDailySync() {
        guard dailyTask == nil, !TestMode.isOn else { return }
        dailyTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.syncIfDue()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private func syncIfDue() async {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Self.dailySyncKey) else { return }
        let last = defaults.object(forKey: Self.lastSyncKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 23 * 3600,
              let left = defaults.string(forKey: Self.syncLeftKey), let right = defaults.string(forKey: Self.syncRightKey)
        else { return }
        if contacts.isEmpty { await reload() }
        guard hasAccess, book(left) != nil, book(right) != nil, let plan = syncPlan(left: left, right: right) else { return }
        do {
            let count = [plan.left, plan.right].reduce(0) { $0 + $1.create.count + $1.update.count + $1.remove.count }
            try await sync(plan)
            if count > 0 { AppState.shared.announce("Adresboek gesynchroniseerd: \(count) \(count == 1 ? "kaart" : "kaarten")") }
        } catch {
            AppState.shared.announce("Synchroniseren mislukt: \(error.localizedDescription)", seconds: 4)
        }
    }

    // MARK: Lezen

    private nonisolated static func readAll() -> (books: [Book], groups: [Group], contacts: [ABContact], notes: Bool, systemDefault: String?) {
        let store = CNContactStore()
        let read = ContactsIO.readBooks(store: store)
        let books = read.books.map { Book(id: $0.id, name: $0.name, count: $0.contacts.count) }
        let all = read.books.flatMap(\.contacts)
        var groups: [Group] = []
        for group in (try? store.groups(matching: nil)) ?? [] {
            let request = CNContactFetchRequest(keysToFetch: [CNContactIdentifierKey as CNKeyDescriptor])
            request.predicate = CNContact.predicateForContactsInGroup(withIdentifier: group.identifier)
            request.unifyResults = false
            var members = Set<String>()
            try? store.enumerateContacts(with: request) { contact, _ in members.insert(contact.identifier) }
            groups.append(Group(id: group.identifier, name: group.name, members: members))
        }
        return (books, groups.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }, all,
                read.notes, read.defaultID)
    }

    // MARK: Schrijven

    typealias Change = ContactsIO.Change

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
        try await Task.detached(priority: .userInitiated) { try ContactsIO.write(changes, notes: notes) }.value
        await reload()
    }

    private func recount() {
        for index in books.indices { books[index].count = contacts.filter { $0.container == books[index].id }.count }
    }

    // MARK: Uit de mail

    /// Waar een kaart uit de mail vandaan kwam: onderwerp en datum van de mail, en of er een handtekening was.
    struct MailSource: Hashable, Codable {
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
            return ContactsIO.mailCard(address: key, from: header, signature: signature,
                                       ownAccounts: GmailSession.shared.accounts)
        }
        mailCardTasks[key] = task
        let card = await task.value
        mailCards[key] = card
        mailFetched[key] = Date()
        mailCardTasks[key] = nil
        saveMailCardsSoon()
        return card
    }

    /// De kaart uit de mail als die al is opgehaald (zonder te wachten).
    func cachedMailCard(_ address: String) -> ABContact? { mailCards[ABMatch.emailKey(address)] }

    nonisolated static func contact(from card: ContactCard, container: String = "") -> ABContact {
        ContactsIO.contact(from: card, container: container)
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
    func match(_ contact: ABContact) -> ABContact? { index.match(contact) }

    /// Alle kaarten van deze persoon, in alle adresboeken.
    func cards(of contact: ABContact) -> [ABContact] { index.all(contact) }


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
