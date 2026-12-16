import SwiftUI
import WerkbankCore

/// De contacten onder de mail in de werkbank (de onderste helft van de linkerkolom). Een klik opent het contact in
/// het adresboek (⌘4).
struct ContactsColumn: View {
    private let store = AddressBookStore.shared
    @Bindable private var nav = AddressBookNavigation.shared
    @State private var search = ""
    @State private var searching = false
    @FocusState private var searchFocused: Bool

    private var shown: [ABContact] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return store.contacts
            .filter { nav.book == nil || $0.container == nav.book }
            .filter { query.isEmpty || ABLook.matches($0, query) }
            .sorted { ABLook.sortKey($0).localizedCaseInsensitiveCompare(ABLook.sortKey($1)) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Contacten")
                    .font(.werk(size: 30, weight: .bold))
                    .tracking(-1)
                    .foregroundStyle(ThingsColor.textPrimary)
                Text(store.contacts.count.formatted(.number.locale(Locale(identifier: "nl_NL"))))
                    .font(.werk(size: 13))
                    .foregroundStyle(ThingsColor.textSecondary)
                let fresh = SuggestionsCount.value
                if fresh > 0 {
                    Button { open(tab: .suggestions) } label: { ABBadge(text: "\(fresh) nieuw") }
                        .buttonStyle(.plain)
                        .help("Suggesties")
                }
                Spacer()
                ABRoundButton(systemImage: "magnifyingglass", size: 34, help: "Zoeken") {
                    searching.toggle()
                    if !searching { search = "" }
                    searchFocused = searching
                }
                ABRoundButton(systemImage: "plus", size: 34, help: "Nieuw contact") {
                    nav.editing = .some(nil)
                    open(tab: .contacts)
                }
            }
            if searching {
                TextField("", text: $search)
                    .textFieldStyle(.plain)
                    .font(.werk(size: 14))
                    .focused($searchFocused)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .abGlass(Capsule())
                    .onExitCommand { searching = false; search = "" }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ABChip(title: "Alles", on: nav.book == nil, size: 12.5, padding: 12, height: 30) { nav.book = nil }
                    ForEach(store.books) { book in
                        ABChip(title: book.isICloud ? "iCloud" : GmailSession.shortName(book.name).uppercased(),
                               on: nav.book == book.id, size: 12.5, padding: 12, height: 30) {
                            ABDot(color: nav.book == book.id ? .white : ABLook.dot(book), size: 7)
                        } action: { nav.book = book.id }
                    }
                    ABRoundButton(systemImage: "plus", size: 30, color: ThingsColor.accent, help: "Account toevoegen",
                                  action: ABActions.addAccount)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.never)
            .padding(.vertical, -6)
            ContactsList(contacts: shown, compact: true) { _ in open(tab: .contacts) }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .onAppear {
            store.loadIfNeeded()
            MailActivityStore.shared.preload()
        }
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
