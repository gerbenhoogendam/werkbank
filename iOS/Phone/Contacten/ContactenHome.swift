import Contacts
import SwiftUI

/// Contacten op de iPhone: alle kaarten uit Contacten (alleen lezen), zoeken, en per kaart de adressen en nummers.
/// Een adres aantikken begint een mail, een nummer belt.
struct ContactenHome: View {
    @State private var cards: [PhoneContact] = []
    @State private var allowed = true
    @State private var query = ""
    @State private var open: PhoneContact?

    private var shown: [PhoneContact] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return cards }
        return cards.filter { card in words.allSatisfy { card.searchText.contains($0) } }
    }

    var body: some View {
        let shown = self.shown
        VStack(alignment: .leading, spacing: 12) {
            PhHeader(eyebrow: "\(shown.count) contacten", title: "Contacten")
            search
            if !allowed {
                Text("Geen toegang tot Contacten")
                    .font(Ph.text(PhSize.body)).foregroundStyle(Ph.ink2)
                    .padding(.horizontal, PhSize.pad)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { card in
                        Button { open = card } label: { row(card) }
                            .buttonStyle(.plain)
                    }
                }
                .phFieldCard()
                .padding(.horizontal, PhSize.pad)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .phScreen()
        .task { await load() }
        .phPanel(item: $open) { card in
            ContactDetail(card: card)
        }
    }

    /// Een veld van één regel, rond, met alleen een vergrootglas.
    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Ph.ink3)
            TextField("", text: $query)
                .font(Ph.text(PhSize.body)).foregroundStyle(Ph.ink)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityLabel("Zoeken")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Ph.ink3) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Wissen")
            }
        }
        .padding(.horizontal, 18)
        .frame(height: PhSize.row)
        .phFieldCard()
        .padding(.horizontal, PhSize.pad)
    }

    private func row(_ card: PhoneContact) -> some View {
        HStack(spacing: 12) {
            PhAvatar(name: card.name, size: 34, address: card.emails.first ?? "")
            VStack(alignment: .leading, spacing: 1) {
                Text(card.name).font(Ph.text(PhSize.body, .medium)).foregroundStyle(Ph.ink).lineLimit(1)
                if let detail = card.organization ?? card.emails.first ?? card.phones.first {
                    Text(detail).font(Ph.text(PhSize.caption)).foregroundStyle(Ph.ink2).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
        .phRowLine()
    }

    private func load() async {
        let store = CNContactStore()
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized, .limited: allowed = true
        case .notDetermined: allowed = (try? await store.requestAccess(for: .contacts)) ?? false
        default: allowed = false
        }
        guard allowed else { return }
        cards = await PhoneContact.loadAll()
    }
}

struct PhoneContact: Identifiable, Sendable {
    let id: String
    let name: String
    let organization: String?
    let emails: [String]
    let phones: [String]
    let searchText: String

    nonisolated static func loadAll() async -> [PhoneContact] {
        await Task.detached(priority: .userInitiated) {
            let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey,
                        CNContactEmailAddressesKey, CNContactPhoneNumbersKey].map { $0 as CNKeyDescriptor }
            let request = CNContactFetchRequest(keysToFetch: keys)
            request.sortOrder = .userDefault
            var result: [PhoneContact] = []
            try? CNContactStore().enumerateContacts(with: request) { contact, _ in
                let person = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                let organization = contact.organizationName.isEmpty ? nil : contact.organizationName
                let emails = contact.emailAddresses.map { String($0.value) }
                let phones = contact.phoneNumbers.map { $0.value.stringValue }
                guard let name = [person, organization, emails.first].compactMap({ $0 }).first(where: { !$0.isEmpty })
                else { return }
                let search = ([name, organization ?? ""] + emails + phones).joined(separator: " ").lowercased()
                result.append(PhoneContact(id: contact.identifier, name: name,
                                           organization: person.isEmpty ? nil : organization,
                                           emails: emails, phones: phones, searchText: search))
            }
            return result
        }.value
    }
}

/// Een kaart: naam bovenaan, daaronder de adressen (mail opstellen) en nummers (bellen).
private struct ContactDetail: View {
    let card: PhoneContact
    @Environment(\.phClose) private var phClose
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var compose: PhoneComposeRequest?

    var body: some View {
        VStack(spacing: 0) {
            PhSheetTitle(title: card.name, detail: card.organization)
            PhSheetBody {
                VStack(spacing: 0) {
                    ForEach(card.emails, id: \.self) { email in
                        line(email, symbol: "envelope") {
                            compose = PhoneComposeRequest(mode: .new, to: email)
                        }
                    }
                    ForEach(card.phones, id: \.self) { phone in
                        line(phone, symbol: "phone") {
                            let digits = phone.filter { $0.isNumber || $0 == "+" }
                            if let url = URL(string: "tel:\(digits)") { openURL(url) }
                        }
                    }
                }
                .phFieldCard()
                .padding(.horizontal, PhSize.pad)
            }
            PhSheetBar(close: { if let phClose { phClose() } else { dismiss() } })
        }
        .phSheetFrame()
        .phFlipCover(item: $compose) { request in
            PhoneComposeView(request: request)
        }
    }

    private func line(_ text: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(text).font(Ph.text(PhSize.body)).foregroundStyle(Ph.ink).lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: symbol).foregroundStyle(Ph.ink2)
            }
            .padding(.horizontal, 20)
            .frame(minHeight: PhSize.row)
            .contentShape(Rectangle())
            .phRowLine()
        }
        .buttonStyle(.plain)
    }
}
