import Contacts
import Foundation
import WerkbankCore

/// Lezen en schrijven van Contacten, voor de Mac (`AddressBookStore`) en de iPhone (`PhoneContacts`): per adresboek
/// de losse kaarten (niet samengevoegd), en wijzigingen per honderd kaarten, met eerst een reservekopie als vCard.
enum ContactsIO {
    enum Change {
        case create(ABContact)
        case update(ABContact)
        case remove(ABContact)
    }

    struct Book {
        let id: String
        let name: String
        let contacts: [ABContact]
    }

    nonisolated static func keys(notes: Bool) -> [CNKeyDescriptor] {
        var keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey, CNContactJobTitleKey,
                    CNContactEmailAddressesKey, CNContactPhoneNumbersKey, CNContactUrlAddressesKey,
                    CNContactPostalAddressesKey]
        if notes { keys.append(CNContactNoteKey) }
        return keys.map { $0 as CNKeyDescriptor }
    }

    /// Alle adresboeken met hun kaarten; `notes`: of de notitie gelezen (en dus geschreven) mag worden.
    nonisolated static func readBooks(store: CNContactStore = CNContactStore())
        -> (books: [Book], notes: Bool, defaultID: String?) {
        let containers = (try? store.containers(matching: nil)) ?? []
        var books: [Book] = []
        // Zonder het recht op notities weigert het systeem de hele vraag; dan zonder.
        var notes = true
        for container in containers {
            let predicate = CNContact.predicateForContactsInContainer(withIdentifier: container.identifier)
            // Per kaart, niet samengevoegd: het systeem koppelt dezelfde persoon in twee adresboeken aan elkaar.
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
            #if os(macOS)
            let name = container.name.isEmpty ? "Op deze Mac" : container.name
            #else
            let name = container.name.isEmpty ? "Op deze iPhone" : container.name
            #endif
            // Zonder entitlement valt de notitie stil weg (lezen geeft dan een uitzondering): per kaart nagaan.
            if found.contains(where: { !$0.isKeyAvailable(CNContactNoteKey) }) { notes = false }
            books.append(Book(id: container.identifier, name: name, contacts: found.map {
                contact(from: $0, container: container.identifier, notes: notes && $0.isKeyAvailable(CNContactNoteKey))
            }))
        }
        // Zonder één kaart is niet te zien of de notitie mag: dan niet.
        return (books, notes && books.contains { !$0.contacts.isEmpty }, store.defaultContainerIdentifier())
    }

    nonisolated static func contact(from c: CNContact, container: String, notes: Bool) -> ABContact {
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

    /// Voert de wijzigingen uit. Eerst een reservekopie; lukt die niet, dan wordt er niets gewijzigd.
    nonisolated static func write(_ changes: [Change], notes: Bool) throws {
        let store = CNContactStore()
        try backup(changes, store: store, notes: notes)
        // Per honderd kaarten één opslag: een fout houdt dan niet alles tegen.
        for chunk in stride(from: 0, to: changes.count, by: 100).map({ Array(changes[$0..<min($0 + 100, changes.count)]) }) {
            let request = CNSaveRequest()
            for change in chunk { _ = add(change, to: request, store: store, notes: notes) }
            do {
                try store.execute(request)
            } catch {
                #if os(macOS)
                // macOS 26 weigert kaarten met een notitie (zie `ContactsScript`): dan per kaart, en wat geweigerd
                // wordt in één keer via Contacten zelf. shortcut: neemt aan dat een geweigerde opslag niets half bewaart.
                guard ContactsScript.isNoteRefusal(error) else { throw error }
                var updates: [(old: CNContact, new: ABContact)] = []
                var removals: [String] = []
                for change in chunk {
                    let single = CNSaveRequest()
                    let existing = add(change, to: single, store: store, notes: notes)
                    do {
                        try store.execute(single)
                    } catch where ContactsScript.isNoteRefusal(error) {
                        switch change {
                        case .create: throw error
                        case .update(let contact): if let existing { updates.append((existing, contact)) }
                        case .remove(let contact): removals.append(contact.id)
                        }
                    }
                }
                try ContactsScript.update(updates)
                try ContactsScript.remove(removals)
                #else
                throw error
                #endif
            }
        }
    }

    /// Zet één wijziging in de opslagvraag; geeft de kaart zoals die nu is (bij bijwerken en weghalen).
    private nonisolated static func add(_ change: Change, to request: CNSaveRequest, store: CNContactStore, notes: Bool) -> CNContact? {
        switch change {
        case .create(let contact):
            let new = CNMutableContact()
            fill(new, from: contact, notes: notes)
            request.add(new, toContainerWithIdentifier: contact.container)
            return nil
        case .update(let contact):
            guard let existing = card(contact.id, store: store, notes: notes),
                  let mutable = existing.mutableCopy() as? CNMutableContact else { return nil }
            fill(mutable, from: contact, notes: notes)
            request.update(mutable)
            return existing
        case .remove(let contact):
            guard let existing = card(contact.id, store: store, notes: notes),
                  let mutable = existing.mutableCopy() as? CNMutableContact else { return nil }
            request.delete(mutable)
            return existing
        }
    }

    /// Voor elke wijziging of verwijdering eerst de kaarten zoals ze waren als JSON in Application Support
    /// (Werkbank/Adresboek-reservekopie), zodat niets echt kwijt kan. Geen vCard: die vraagt ook de notitie op, en
    /// zonder recht daarop weigert het systeem dan de hele vraag (en werd er niets meer bijgewerkt).
    private nonisolated static func backup(_ changes: [Change], store: CNContactStore, notes: Bool) throws {
        let ids = changes.compactMap { change -> String? in
            switch change {
            case .create: nil
            case .update(let contact), .remove(let contact): contact.id
            }
        }
        guard !ids.isEmpty,
              let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let request = CNContactFetchRequest(keysToFetch: keys(notes: notes))
        request.predicate = CNContact.predicateForContacts(withIdentifiers: ids)
        request.unifyResults = false
        var cards: [CNContact] = []
        try store.enumerateContacts(with: request) { contact, _ in cards.append(contact) }
        let folder = base.appendingPathComponent("Werkbank/Adresboek-reservekopie", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let old = cards.map { contact(from: $0, container: "", notes: notes && $0.isKeyAvailable(CNContactNoteKey)) }
        try JSONEncoder().encode(old).write(to: folder.appendingPathComponent("\(stamp).json"), options: .atomic)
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

    /// Wat een mail over de afzender zegt (naam uit het van-veld, de rest uit de handtekening), als kaart.
    nonisolated static func contact(from card: ContactCard, container: String = "") -> ABContact {
        card.contact(container: container)
    }

    /// De kaart uit een mail: "Jan Vos | Bedrijf <jan@…>" geeft het bedrijf apart, met voorrang boven de handtekening.
    nonisolated static func mailCard(address: String, from header: String, signature: String,
                                     ownAccounts: [String] = []) -> ABContact {
        let key = ABMatch.emailKey(address)
        let display = header.split(separator: "<").first.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"")) } ?? ""
        let split = ABSuggestions.splitDisplayName(display.contains("@") ? "" : display)
        var card = ContactCard.from(header: split.name.isEmpty ? key : "\(split.name) <\(key)>", signature: signature,
                                    ownDomains: ownAccounts)
        card.email = key
        if !split.organization.isEmpty { card.organization = split.organization }
        return contact(from: card)
    }
}
