import Contacts
import Foundation
import Observation
import WerkbankCore

/// Contacten op de iPhone: alle kaarten uit alle adresboeken, per persoon samengenomen (`ABMatch.groups`). Bijwerken
/// uit de mail en dubbele kaarten per adresboek samenvoegen gaan via `ContactsIO`, net als op de Mac.
@MainActor
@Observable
final class PhoneContacts {
    static let shared = PhoneContacts()

    struct Person: Identifiable {
        let cards: [ABContact]
        /// Alle kaarten samen, om te tonen.
        let shown: ABContact
        let searchText: String
        var id: String { cards[0].id }
        var name: String { shown.displayName }
        /// Kaarten per adresboek, in volgorde.
        var books: [(id: String, cards: [ABContact])] {
            var order: [String] = []
            var byBook: [String: [ABContact]] = [:]
            for card in cards {
                if byBook[card.container] == nil { order.append(card.container) }
                byBook[card.container, default: []].append(card)
            }
            return order.map { ($0, byBook[$0] ?? []) }
        }
    }

    private(set) var people: [Person] = []
    private(set) var bookNames: [String: String] = [:]
    private(set) var allowed = true
    /// iOS geeft apps de notitie niet: kaarten die alleen via de notitie samen kunnen, blijven apart.
    private(set) var notes = false
    @ObservationIgnored private var mailCards: [String: ABContact] = [:]

    func load() async {
        let store = CNContactStore()
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized, .limited: allowed = true
        case .notDetermined: allowed = (try? await store.requestAccess(for: .contacts)) ?? false
        default: allowed = false
        }
        guard allowed else { return }
        let read = await Task.detached(priority: .userInitiated) { () -> (people: [Person], names: [String: String], notes: Bool) in
            let read = ContactsIO.readBooks()
            let people = ABMatch.groups(read.books.flatMap(\.contacts)).compactMap { cards -> Person? in
                guard let shown = ABMerge.merge(cards), !shown.displayName.isEmpty else { return nil }
                let search = ([shown.displayName, shown.organization] + shown.emails.map(\.value) + shown.phones.map(\.value))
                    .joined(separator: " ").lowercased()
                return Person(cards: cards, shown: shown, searchText: search)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            return (people, Dictionary(read.books.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }), read.notes)
        }.value
        people = read.people
        bookNames = read.names
        notes = read.notes
    }

    func person(_ id: String) -> Person? { people.first { $0.id == id } }

    /// Wat er verandert als je de kaart uit de mail (of niets: alleen samenvoegen) in deze adresboeken verwerkt.
    func plan(_ person: Person, card: ABContact?, books: Set<String>) -> (update: [ABContact], remove: [ABContact]) {
        let selected = Set(person.cards.filter { books.contains($0.container) }.map(\.id))
        let plan = ABUpdatePlan.make(card: card ?? ABContact(), existing: person.cards, selected: selected,
                                     notesWritable: notes)
        // Ongewijzigde kaarten niet opnieuw schrijven.
        let update = plan.update.filter { new in person.cards.first { $0.id == new.id } != new }
        return (update, plan.remove)
    }

    /// Wat de nieuwste mail van dit adres over de afzender zegt; nil zonder mail.
    func mailCard(for address: String) async -> ABContact? {
        let key = ABMatch.emailKey(address)
        if let card = mailCards[key] { return card }
        let gmail = PhoneGmail.shared
        for account in gmail.accounts {
            guard let item = try? await gmail.list(query: "from:\(key)", account: account, max: 1).first,
                  let content = try? await gmail.content(item.id, account: account) else { continue }
            let signature = ContactCard.signatureText(html: content.displayHTML, subject: content.subject)
            let card = ContactsIO.mailCard(address: key, from: content.from, signature: signature,
                                           ownAccounts: gmail.accounts)
            mailCards[key] = card
            return card
        }
        return nil
    }

    /// Schrijft de wijzigingen en leest daarna opnieuw in. Fout: de melding.
    func apply(update: [ABContact], remove: [ABContact]) async -> Bool {
        let changes = update.map(ContactsIO.Change.update) + remove.map(ContactsIO.Change.remove)
        guard !changes.isEmpty else { return true }
        let notes = notes
        do {
            try await Task.detached(priority: .userInitiated) { try ContactsIO.write(changes, notes: notes) }.value
        } catch {
            AppState.shared.showToast("Opslaan in Contacten mislukt", seconds: 4)
            await load()
            return false
        }
        await load()
        return true
    }

    /// Wat er bij bijwerken uit de kaarten verdwijnt (zoals Outlook-links), als regels ("Website: …").
    nonisolated static func removals(_ update: [ABContact], from cards: [ABContact]) -> [String] {
        var lines: [String] = []
        for new in update {
            guard let old = cards.first(where: { $0.id == new.id }) else { continue }
            func gone(_ before: [ABContact.Labeled], _ after: [ABContact.Labeled], _ label: String) {
                for item in before where !after.contains(where: { $0.value == item.value }) {
                    let line = "\(label): \(item.value)"
                    if !lines.contains(line) { lines.append(line) }
                }
            }
            gone(old.emails, new.emails, "Mail")
            gone(old.phones, new.phones, "Telefoon")
            gone(old.urls, new.urls, "Website")
        }
        return lines
    }

    /// Wat de kaart uit de mail toevoegt aan wat er al staat, als regels ("Functie: …").
    nonisolated static func additions(_ card: ABContact, to shown: ABContact) -> [String] {
        let after = ABMerge.merge(shown, with: card)
        var lines: [String] = []
        for (label, path) in [("Voornaam", \ABContact.givenName), ("Achternaam", \.familyName),
                              ("Bedrijf", \.organization), ("Functie", \.jobTitle)]
        where shown[keyPath: path].isEmpty && !after[keyPath: path].isEmpty {
            lines.append("\(label): \(after[keyPath: path])")
        }
        lines += after.emails.dropFirst(shown.emails.count).map { "Mail: \($0.value)" }
        lines += after.phones.dropFirst(shown.phones.count).map { "Telefoon: \($0.value)" }
        lines += after.urls.dropFirst(shown.urls.count).map { "Website: \($0.value)" }
        lines += after.addresses.dropFirst(shown.addresses.count).map { "Adres: \($0.oneLine)" }
        return lines
    }
}
