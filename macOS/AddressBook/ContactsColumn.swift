import SwiftUI
import WerkbankCore

/// De contacten onder de mail in de werkbank (de onderste helft van de linkerkolom). Een klik opent het contact in
/// het adresboek (⌘4).
struct ContactsColumn: View {
    private let store = AddressBookStore.shared
    @Bindable private var nav = AddressBookNavigation.shared
    @State private var search = ""

    private var shown: [ABContact] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return store.contacts
            .filter { nav.book == nil || $0.container == nav.book }
            .filter { query.isEmpty || ([$0.displayName, $0.organization] + $0.emails.map(\.value)).contains { $0.lowercased().contains(query) } }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Contacten")
                    .font(.werk(size: 15, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                let fresh = SuggestionsCount.value
                if fresh > 0 {
                    Button { open(tab: .suggestions) } label: {
                        Text("\(fresh) nieuw")
                            .font(.werk(size: 11, weight: .semibold))
                            .foregroundStyle(ThingsColor.onAccent)
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .background(ThingsColor.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button { open(tab: .contacts) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(.plain)
                    .foregroundStyle(ThingsColor.textSecondary)
                    .help("Adresboek (⌘4)")
            }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    chip(nil, "Alles")
                    ForEach(store.books) { chip($0.id, $0.isICloud ? "iCloud" : GmailSession.shortName($0.name)) }
                }
            }
            .scrollIndicators(.never)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(ThingsColor.textTertiary)
                TextField("", text: $search).textFieldStyle(.plain)
            }
            .font(.werk(size: 13))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(ThingsColor.textPrimary.opacity(0.06), in: Capsule())
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { contact in
                        Button {
                            nav.selectedID = contact.id
                            open(tab: .contacts)
                        } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(contact.displayName)
                                    .font(.werk(size: 13, weight: .medium))
                                    .foregroundStyle(ThingsColor.textPrimary)
                                if !contact.organization.isEmpty && !contact.fullName.isEmpty {
                                    Text(contact.organization)
                                        .font(.werk(size: 11.5))
                                        .foregroundStyle(ThingsColor.textSecondary)
                                }
                            }
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(nav.selectedID == contact.id ? ThingsColor.selection : .clear,
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .onAppear {
            store.loadIfNeeded()
            MailActivityStore.shared.preload()
        }
    }

    private func chip(_ id: String?, _ title: String) -> some View {
        let on = nav.book == id
        return Button { nav.book = id } label: {
            Text(title)
                .font(.werk(size: 12, weight: .semibold))
                .foregroundStyle(on ? ThingsColor.onAccent : ThingsColor.textPrimary)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(on ? ThingsColor.accent : ThingsColor.textPrimary.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func open(tab: AddressBookNavigation.Tab) {
        nav.tab = tab
        WindowRouter.openAddressBook?()
    }
}

/// Het aantal suggesties van de laatste 30 dagen, voor het "nieuw"-bolletje.
enum SuggestionsCount {
    @MainActor static var value: Int {
        let activity = MailActivityStore.shared
        let store = AddressBookStore.shared
        guard !store.contacts.isEmpty || !store.books.isEmpty else { return 0 }
        return ABSuggestions.build(records: activity.records, names: activity.names,
                                   own: GmailSession.shared.ownAddresses, known: store.knownEmails, days: 30,
                                   now: Date()).count
    }
}
