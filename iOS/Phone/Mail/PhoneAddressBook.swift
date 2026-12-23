import Contacts
import SwiftUI
import WerkbankCore

/// De adressen om aan te vullen bij het opstellen op de iPhone: de mailadressen uit Contacten (de eerste keer vraagt iOS
/// toestemming) en wie er in de geladen mailboxen mailde of gemaild werd, het vaakst eerst.
@MainActor
final class PhoneAddressBook {
    static let shared = PhoneAddressBook()

    private var contacts: [AddressCandidate] = []
    private var requested = false

    /// Bij het eerste adresveld.
    func prepare() async {
        guard !requested else { return }
        requested = true
        let store = CNContactStore()
        var allowed: Bool
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized, .limited: allowed = true
        case .notDetermined: allowed = (try? await store.requestAccess(for: .contacts)) ?? false
        default: allowed = false
        }
        guard allowed else { return }
        contacts = await Self.loadContacts()
    }

    func candidates() -> [AddressCandidate] {
        let gmail = PhoneGmail.shared
        let own = Set(gmail.accounts.map { $0.lowercased() })
        var byAddress: [String: AddressCandidate] = [:]
        func add(_ address: String?, name: String?) {
            guard let address = address?.lowercased(), address.contains("@"), !own.contains(address) else { return }
            var candidate = byAddress[address] ?? AddressCandidate(name: name, address: address)
            if candidate.name == nil { candidate.name = name }
            candidate.score += 1
            byAddress[address] = candidate
        }
        for item in gmail.inbox.values.joined() {
            add(item.fromAddress, name: item.fromName)
            item.recipients.forEach { add($0, name: nil) }
        }
        for contact in contacts {
            // De naam uit Contacten heb je zelf zo genoteerd: die gaat voor.
            var candidate = byAddress[contact.address] ?? contact
            if contact.name != nil { candidate.name = contact.name }
            candidate.score = max(candidate.score, 0.1)
            byAddress[contact.address] = candidate
        }
        return Array(byAddress.values)
    }

    private nonisolated static func loadContacts() async -> [AddressCandidate] {
        await Task.detached(priority: .utility) {
            let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactEmailAddressesKey].map { $0 as CNKeyDescriptor }
            var result: [AddressCandidate] = []
            try? CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
                let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                for email in contact.emailAddresses {
                    result.append(AddressCandidate(name: name.isEmpty ? nil : name, address: email.value as String))
                }
            }
            return result
        }.value
    }
}

/// De suggesties onder een adresveld (Aan, Cc) terwijl je typt: het stuk na de laatste komma wordt gezocht; een tik zet
/// de naam en het adres op die plek, met een komma erachter voor de volgende.
struct PhoneAddressSuggestions: View {
    @Binding var text: String

    private var term: String {
        let last = text.split(separator: ",", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        return last.trimmingCharacters(in: .whitespaces)
    }

    private var matches: [AddressCandidate] {
        let term = self.term
        guard !term.isEmpty else { return [] }
        let present = Set(MailAddress.parse(text).valid.map { $0.address.lowercased() })
        let found = AddressSuggestions.search(term, in: PhoneAddressBook.shared.candidates(), excluding: present, limit: 4)
        if found.count == 1, found[0].address == term.lowercased() { return [] }
        return found
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(matches, id: \.address) { candidate in
                Button { pick(candidate) } label: {
                    HStack(spacing: 12) {
                        // Een lege veldnaam: het voorstel staat zo recht onder wat je typt.
                        PhFieldLabel(text: "").phNameColumn()
                        VStack(alignment: .leading, spacing: 2) {
                            if let name = candidate.name {
                                Text(name).font(Ph.text(15, .semibold)).foregroundStyle(Ph.ink)
                            }
                            Text(candidate.address).font(Ph.text(13)).foregroundStyle(Ph.ink2)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, Ph.isGlas ? 20 : 14)
                    .contentShape(PhRect())
                }
                .buttonStyle(.plain)
                .phRowLine()
            }
        }
        .task { await PhoneAddressBook.shared.prepare() }
    }

    private func pick(_ candidate: AddressCandidate) {
        var parts = text.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        parts.removeLast()
        let chosen = AddressSuggestions.fieldString(MailAddress(name: candidate.name, address: candidate.address))
        text = (parts.map { $0.trimmingCharacters(in: .whitespaces) } + [chosen]).joined(separator: ", ") + ", "
    }
}
