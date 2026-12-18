import AppKit
import Contacts
import SwiftUI
import WerkbankCore

/// Wat het adresboekvenster laat zien; ook de contactenkolom stuurt het hierheen.
@MainActor
@Observable
final class AddressBookNavigation {
    static let shared = AddressBookNavigation()

    enum Tab: String, CaseIterable {
        case contacts = "Contacten"
        case suggestions = "Suggesties"
        case update = "Uit mail bijwerken"
        case sync = "Synchroniseren"
    }

    var tab: Tab = .contacts
    var selectedID: String?
    /// Met ⌘-klik gekozen om samen te voegen (vanaf twee verschijnt de pil "Samenvoegen").
    var picked: Set<String> = []
    /// Samenvoegen: deze kaarten gaan weg zodra de samengevoegde kaart in de editor bewaard is.
    var mergeRemoving: [ABContact] = []
    /// Links gekozen: een adresboek, een groep, of (beide nil) alle contacten.
    var book: String?
    var group: String?
    /// Bewerken of nieuw (`ContactEditor`): nil dicht, `.some(nil)` nieuw.
    var editing: ABContact??
    /// Contacten als raster (`ContactsGrid`), met de nog niet bewaarde wijzigingen per contact.
    var grid = false
    var gridDrafts: [String: ContactCard] = [:]
}

// MARK: - Venster (⌘5)

struct AddressBookWindow: View {
    @Bindable private var nav = AddressBookNavigation.shared
    private let store = AddressBookStore.shared

    var body: some View {
        VStack(spacing: 12) {
            if !store.hasAccess {
                NoContactsAccess()
            } else {
                switch nav.tab {
                case .contacts: ContactsTab()
                case .suggestions: SuggestionsTab()
                case .update: UpdateFromMailTab()
                case .sync: SyncTab()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            if ThemeStore.shared.look == .glas {
                WindowGradientView(gradient: WindowGradient.current).ignoresSafeArea()
            } else {
                ThingsColor.window.ignoresSafeArea()
            }
        }
        .sheet(item: Binding(get: { nav.editing.map { EditorItem(contact: $0) } }, set: { if $0 == nil { nav.editing = nil } })) { item in
            ContactEditor(original: item.contact, removing: nav.mergeRemoving) {
                nav.editing = nil
                nav.mergeRemoving = []
            }
        }
        .onAppear {
            // Testmodus: `-adresboekTab Synchroniseren` opent op dat tabblad.
            if TestMode.isOn, let tab = UserDefaults.standard.string(forKey: "adresboekTab").flatMap(AddressBookNavigation.Tab.init) {
                nav.tab = tab
            }
            store.loadIfNeeded()
            // Testmodus: `-adresboekKies "Mila Stam"` kiest alle kaarten met die naam, als met ⌘-klik.
            if TestMode.isOn, let name = UserDefaults.standard.string(forKey: "adresboekKies") {
                nav.picked = Set(store.contacts.filter { $0.fullName == name }.map(\.id))
            }
            MailActivityStore.shared.loadIfNeeded()
        }
    }

    private struct EditorItem: Identifiable {
        let contact: ABContact?
        var id: String { contact?.id ?? "nieuw" }
    }
}

/// De kop van elk tabblad: titel, de vier tabbladen, en rechts wat bij dat tabblad hoort plus sluiten.
struct ABHeader<Trailing: View>: View {
    var detail: String?
    @ViewBuilder var trailing: Trailing
    @Bindable private var nav = AddressBookNavigation.shared
    var body: some View {
        HStack(spacing: 14) {
            Text("Adresboek")
                .font(.werk(size: 34, weight: .bold))
                .tracking(-1.2)
                .foregroundStyle(ThingsColor.textPrimary)
            if let detail {
                Text(detail).font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary).padding(.top, 8)
            }
            ABSegment(options: AddressBookNavigation.Tab.allCases.map { ($0, $0.rawValue) }, selection: $nav.tab,
                      badge: nav.tab == .contacts ? [.suggestions: SuggestionsCount.value] : [:],
                      icon: [.suggestions: "sparkles"])
                .fixedSize()
                .padding(.leading, 18)
            Spacer(minLength: 0)
            trailing
            ABRoundButton(systemImage: "xmark", help: "Sluiten") { WindowViews.shared.addressBook = nil }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }
}

private struct NoContactsAccess: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("Geen toegang tot Contacten")
                .font(.werk(size: 15, weight: .semibold))
                .foregroundStyle(ThingsColor.textPrimary)
            ABGlassButton(title: "Systeeminstellingen") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts")!)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Contacten

private struct ContactsTab: View {
    @Bindable private var nav = AddressBookNavigation.shared
    private let store = AddressBookStore.shared
    @State private var search = ""

    private var shown: [ABContact] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let members = nav.group.flatMap { id in store.groups.first { $0.id == id }?.members }
        return store.sortedContacts
            .filter { nav.book == nil || $0.container == nav.book }
            .filter { members == nil || members!.contains($0.id) }
            .filter { query.isEmpty || ABLook.matches($0, query) }
    }

    var body: some View {
        let list = shown
        ABHeader(detail: "\(store.contacts.count.formatted(.number.locale(Locale(identifier: "nl_NL")))) contacten · \(store.books.count) \(store.books.count == 1 ? "account" : "accounts")") {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.werk(size: 13, weight: .semibold))
                    .foregroundStyle(ThingsColor.textSecondary)
                TextField("", text: $search).textFieldStyle(.plain).font(.werk(size: 14))
            }
            .padding(.horizontal, 14)
            .frame(minWidth: 140, maxWidth: 280)
            .frame(height: 38)
            .abGlass(Capsule())
            // Export naar het VoIP-platform van de eigenaar; niet in de klantversie.
            if !Klantversie.aan {
                Menu {
                    Button("Alleen wat nog niet in VoIP staat…") { VoIPExportAction.runBesideCurrentBook(list) }
                    Button("Alles") { VoIPExportAction.run(list) }
                } label: {
                    Image(systemName: "phone.arrow.up.right")
                        .font(.werk(size: 38 * 0.38, weight: .semibold))
                        .foregroundStyle(ThingsColor.textPrimary)
                        .frame(width: 38, height: 38)
                        .abGlass(Circle())
                        .contentShape(Circle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("VoIP-telefoonboek naar Downloads")
                .accessibilityLabel("VoIP-telefoonboek")
            }
            ABRoundButton(systemImage: nav.grid ? "list.bullet" : "tablecells", help: nav.grid ? "Lijst" : "Raster") {
                nav.grid.toggle()
            }
            ABRoundButton(systemImage: "plus", help: "Nieuw contact") { nav.editing = .some(nil) }
        }
        HStack(spacing: 12) {
            AccountsList()
                .frame(width: 250)
            if nav.grid {
                ContactsGrid(contacts: list)
            } else {
                ContactsList(contacts: list)
                    .frame(width: 400)
                Group {
                    if let contact = store.contacts.first(where: { $0.id == nav.selectedID }) ?? list.first {
                        ContactDetail(contact: contact)
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .abPanel(white: true)
            }
        }
    }
}

private struct AccountsList: View {
    @Bindable private var nav = AddressBookNavigation.shared
    private let store = AddressBookStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row(title: "Alle contacten", count: store.contacts.count, on: nav.book == nil && nav.group == nil, bold: true) {
                nav.book = nil
                nav.group = nil
            }
            ForEach(["iCloud", "Google", "Overig"], id: \.self) { kind in
                let books = store.books.filter { $0.kind == kind }
                if !books.isEmpty {
                    ABLabel(kind).padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4)
                    ForEach(books) { book in
                        row(title: book.isICloud ? "Contacten" : book.name, count: book.count, on: nav.book == book.id,
                            dot: ABLook.dot(book)) {
                            nav.book = book.id
                            nav.group = nil
                        }
                        .contextMenu { Button("Nieuwe contacten hierin") { store.defaultBook = book.id } }
                    }
                }
            }
            if !store.groups.isEmpty {
                ABLabel("Groepen").padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4)
                ForEach(store.groups) { group in
                    row(title: group.name, count: group.members.count, on: nav.group == group.id) {
                        nav.group = group.id
                        nav.book = nil
                    }
                }
            }
            Spacer(minLength: 0)
            ABDropZone().padding(.bottom, 6)
            ABGlassButton(title: "Account toevoegen", leading: "plus", fullWidth: true, action: ABActions.addAccount)
        }
        .padding(16)
        .frame(maxHeight: .infinity)
        .abPanel()
    }

    private func row(title: String, count: Int, on: Bool, bold: Bool = false, dot: Color? = nil,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let dot { ABDot(color: dot) }
                Text(title).lineLimit(1).font(.werk(size: 14, weight: bold ? .semibold : .regular))
                Spacer(minLength: 4)
                Text(count.formatted(.number.locale(Locale(identifier: "nl_NL"))))
                    .font(.werk(size: 14)).foregroundStyle(ThingsColor.textSecondary)
            }
            .foregroundStyle(ThingsColor.textPrimary)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(on ? ThingsColor.selection : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// De lijst met letters erboven; gedeeld met de contactenkolom (`compact`).
struct ContactsList: View {
    let contacts: [ABContact]
    var compact = false
    var onSelect: ((ABContact) -> Void)?
    @Bindable private var nav = AddressBookNavigation.shared
    private let store = AddressBookStore.shared

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    ABLabel(section.letter).padding(.horizontal, compact ? 8 : 10).padding(.vertical, compact ? 4 : 6)
                    ForEach(section.contacts) { contact in row(contact) }
                }
            }
            .padding(compact ? 0 : 12)
        }
        .scrollIndicators(.never)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if nav.picked.count >= 2 {
                MergePill(count: nav.picked.count, action: mergePicked)
                    .padding(.bottom, 16)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: nav.picked.count >= 2)
        .modifier(PanelIf(on: !compact))
    }

    /// De gekozen kaarten als één: de volste is de basis, wat afwijkt gaat naar de notitie (`ABMerge`). Opent in de
    /// editor; bewaren (↩) voegt samen en haalt de andere kaarten weg.
    private func mergePicked() {
        let group = store.contacts.filter { nav.picked.contains($0.id) }.sorted { $0.filledFields > $1.filledFields }
        guard group.count >= 2, let merged = ABMerge.merge(group) else { return }
        nav.mergeRemoving = Array(group.dropFirst())
        nav.selectedID = merged.id
        nav.picked = []
        nav.editing = .some(merged)
    }

    private var sections: [(letter: String, contacts: [ABContact])] {
        var result: [(letter: String, contacts: [ABContact])] = []
        for contact in contacts {
            let letter = ABLook.letter(contact)
            if result.last?.letter == letter { result[result.count - 1].contacts.append(contact) }
            else { result.append((letter, [contact])) }
        }
        return result
    }

    private func subtitle(_ contact: ABContact) -> String {
        if contact.fullName.isEmpty, !contact.organization.isEmpty {
            let people = store.peopleAtOrganization[contact.organization] ?? 0
            return people > 0 ? "Bedrijf · \(people) \(people == 1 ? "persoon" : "personen")" : "Bedrijf"
        }
        let second = compact ? (contact.emails.first?.value ?? contact.phones.first?.value ?? "") : ""
        return [contact.organization, second].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func row(_ contact: ABContact) -> some View {
        let fresh = store.fromMail[contact.id]?.count ?? 0
        return Button {
            if NSEvent.modifierFlags.contains(.command) {
                // ⌘-klik: erbij of eraf; de kaart die al gekozen was telt mee.
                if nav.picked.isEmpty, let current = nav.selectedID, current != contact.id { nav.picked.insert(current) }
                if nav.picked.contains(contact.id) { nav.picked.remove(contact.id) } else { nav.picked.insert(contact.id) }
                return
            }
            nav.picked = []
            nav.selectedID = contact.id
            onSelect?(contact)
        } label: {
            HStack(spacing: compact ? 10 : 11) {
                ABAvatar(contact: contact, size: compact ? 34 : 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(contact.displayName).font(.werk(size: 14, weight: .medium)).foregroundStyle(ThingsColor.textPrimary)
                    let sub = subtitle(contact)
                    if !sub.isEmpty { Text(sub).font(.werk(size: 12.5)).foregroundStyle(ThingsColor.textSecondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                if fresh > 0 {
                    ABBadge(text: "\(fresh) nieuw", white: true)
                } else {
                    HStack(spacing: 3) {
                        ForEach(store.sameBooks[contact.id] ?? [contact.container], id: \.self) { id in
                            ABDot(color: ABLook.dot(store.book(id)), size: compact ? 7 : 8)
                        }
                    }
                }
            }
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 7 : 8)
            .background(nav.selectedID == contact.id || nav.picked.contains(contact.id) ? ThingsColor.selection : .clear,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private struct PanelIf: ViewModifier {
        let on: Bool
        func body(content: Content) -> some View {
            if on { content.abPanel() } else { content }
        }
    }
}

private struct ContactDetail: View {
    let contact: ABContact
    private let store = AddressBookStore.shared
    @Bindable private var nav = AddressBookNavigation.shared

    private struct Field: Identifiable {
        let id = UUID()
        let label: String
        let value: String
        var fresh = false
        var crossed = false
    }

    private var fields: [Field] {
        let fresh = Set(store.fromMail[contact.id] ?? [])
        var result: [Field] = []
        for email in contact.emails { result.append(Field(label: ABLook.titled("E-mail", email.label), value: email.value, fresh: fresh.contains("E-mail"))) }
        for phone in contact.phones { result.append(Field(label: ABLook.phoneTitle(phone.label), value: phone.value, fresh: fresh.contains("Telefoon"))) }
        for url in contact.urls {
            result.append(Field(label: "Website", value: url.value, fresh: fresh.contains("Website"),
                                crossed: ABOutlook.isOutlookLink(url.value)))
        }
        for address in contact.addresses {
            let lines = [address.street, [address.postalCode, address.city].filter { !$0.isEmpty }.joined(separator: " "), address.country]
                .filter { !$0.isEmpty }.joined(separator: "\n")
            result.append(Field(label: ABLook.titled("Adres", address.label), value: lines, fresh: fresh.contains("Adres")))
        }
        if !contact.jobTitle.isEmpty { result.append(Field(label: "Functie", value: contact.jobTitle, fresh: fresh.contains("Functie"))) }
        if !contact.note.isEmpty { result.append(Field(label: "Notitie", value: contact.note)) }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 18) {
                    ABAvatar(contact: contact, size: 72, fill: ThingsColor.backgroundContent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(contact.displayName).font(.werk(size: 28, weight: .bold)).tracking(-0.8)
                        let role = [contact.jobTitle, contact.fullName.isEmpty ? "" : contact.organization]
                            .filter { !$0.isEmpty }.joined(separator: " · ")
                        if !role.isEmpty { Text(role).font(.werk(size: 14)).foregroundStyle(ThingsColor.textSecondary) }
                    }
                    .foregroundStyle(ThingsColor.textPrimary)
                    Spacer(minLength: 0)
                    if let email = contact.emails.first?.value {
                        ABRoundButton(systemImage: "envelope", size: 40, help: "Mail") { ABActions.mail(email) }
                    }
                    if let phone = contact.phones.first?.value {
                        ABRoundButton(systemImage: "phone", size: 40, help: "Bellen") { ABActions.call(phone) }
                    }
                    ABGlassButton(title: "Bewerken") { nav.editing = .some(contact) }
                }
                grid(fields.map { AnyView(field($0)) })
                Rectangle().fill(ThingsColor.separator).frame(height: 1)
                grid([AnyView(placesIn), AnyView(lastMail)])
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 30)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func grid(_ items: [AnyView]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 28, alignment: .topLeading),
                            GridItem(.flexible(), spacing: 28, alignment: .topLeading)],
                  alignment: .leading, spacing: 18) {
            ForEach(Array(items.enumerated()), id: \.offset) { $0.element }
        }
    }

    private func field(_ field: Field) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ABLabel(field.label)
            HStack(spacing: 8) {
                Text(field.value)
                    .font(.werk(size: 15))
                    .lineSpacing(3)
                    .foregroundStyle(field.crossed ? ThingsColor.textTertiary : ThingsColor.textPrimary)
                    .strikethrough(field.crossed)
                    .textSelection(.enabled)
                if field.fresh { ABBadge(text: "nieuw uit mail") }
            }
        }
    }

    private var placesIn: some View {
        VStack(alignment: .leading, spacing: 8) {
            ABLabel("Staat in")
            HStack(spacing: 6) {
                ForEach(store.sameBooks[contact.id] ?? [contact.container], id: \.self) { id in
                    let book = store.book(id)
                    HStack(spacing: 6) {
                        ABDot(color: ABLook.dot(book), size: 7)
                        Text(book.map { $0.isICloud ? "iCloud" : $0.name } ?? "–")
                    }
                    .font(.werk(size: 12.5))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(ThingsColor.backgroundContent, in: Capsule())
                }
            }
        }
    }

    private var lastMail: some View {
        VStack(alignment: .leading, spacing: 4) {
            ABLabel("Laatste mail")
            Text(store.lastMail(contact).map { ABLook.when($0) } ?? "–")
                .font(.werk(size: 15))
                .foregroundStyle(ThingsColor.textPrimary)
        }
    }
}

// MARK: - Suggesties

private struct SuggestionsTab: View {
    private let store = AddressBookStore.shared
    @AppStorage("addressBook.suggestionDays") private var days = 30
    @AppStorage("addressBook.skipped") private var skippedRaw = ""
    @State private var filter = Filter.all
    @State private var busy = Set<String>()
    @State private var addingAll = false
    /// Net toegevoegd (met wat ongedaan maken moet doen).
    @State private var added: [String: (book: String, undo: AddressBookStore.Change)] = [:]
    /// Bijgewerkt via het detail (zonder ongedaan maken: verwijderde dubbele kaarten staan in de reservekopie).
    @State private var updated: [String: String] = [:]
    @State private var detail: ABSuggestion?
    /// Net met het plusje toegevoegd: een golf vanuit het plusje over de kaart (`ABSweep`), daarna gaat de kaart weg
    /// en schuiven de andere op. ⌘Z zet hem terug.
    @State private var sweeping: [String: Date] = [:]
    /// Afgewezen en nog bezig met imploderen.
    @State private var rejecting: [String: Date] = [:]
    @State private var gone: Set<String> = []

    enum Filter: Hashable { case all, new, merge, skipped }

    private var skipped: Set<String> { Set(skippedRaw.split(separator: ",").map(String.init)) }

    static func suggestions(days: Int) -> [ABSuggestion] { AddressBookStore.shared.suggestions(days: days) }

    /// Wat er nu bekend is over een suggestie: de kaart uit de mail als die er al is, anders uit naam en adres.
    static func preview(_ suggestion: ABSuggestion) -> ABContact {
        if let card = AddressBookStore.shared.cachedMailCard(suggestion.address) { return card }
        let split = ABSuggestions.splitDisplayName(suggestion.name ?? "")
        var card = ContactCard.from(header: split.name.isEmpty ? suggestion.address : "\(split.name) <\(suggestion.address)>",
                                    signature: "")
        card.email = suggestion.address
        if !split.organization.isEmpty { card.organization = split.organization }
        return AddressBookStore.contact(from: card)
    }

    var body: some View {
        let all = Self.suggestions(days: days)
        let open = all.filter { !skipped.contains($0.address) || added[$0.address] != nil }
        let matches = open.filter { store.match(Self.preview($0)) != nil }.map(\.address)
        let shown: [ABSuggestion] = switch filter {
        case .all: open
        case .new: open.filter { !matches.contains($0.address) }
        case .merge: open.filter { matches.contains($0.address) }
        case .skipped: all.filter { skipped.contains($0.address) }
        }
        let toAdd = shown.filter { added[$0.address] == nil && !skipped.contains($0.address) }
        ABHeader {
            ABPrimaryButton(title: addingAll ? "Bezig…" : "Alle \(toAdd.count) toevoegen") { addAll(toAdd) }
                .disabled(toAdd.isEmpty || addingAll)
        }
        HStack(alignment: .top, spacing: 12) {
            aside(all: all, open: open, matches: matches)
                .frame(width: 270)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3),
                          spacing: 12) {
                    ForEach(shown.filter { !gone.contains($0.address) }) { suggestion in
                        if let start = sweeping[suggestion.address],
                           let text = added[suggestion.address].map({ "Toegevoegd aan \($0.book)" }) ?? updated[suggestion.address] {
                            SuggestionCard(suggestion: suggestion, busy: false) {}
                                .overlay {
                                    ABSweep(start: start) {
                                        AddedCard(suggestion: suggestion, book: text, dimmed: false)
                                    }
                                }
                                .allowsHitTesting(false)
                        } else if let start = rejecting[suggestion.address] {
                            SuggestionCard(suggestion: suggestion, busy: false) {}
                                .opacity(0)
                                .overlay {
                                    ABSweep(start: start, inward: true) { SuggestionCard(suggestion: suggestion, busy: false) {} }
                                }
                                .allowsHitTesting(false)
                        } else if let done = added[suggestion.address] {
                            AddedCard(suggestion: suggestion, book: "Toegevoegd aan \(done.book)") { undo(suggestion) }
                        } else if let text = updated[suggestion.address] {
                            AddedCard(suggestion: suggestion, book: text)
                        } else {
                            SuggestionCard(suggestion: suggestion, busy: busy.contains(suggestion.address),
                                           reject: skipped.contains(suggestion.address) ? nil : { reject(suggestion) }) {
                                Task { await add(suggestion) }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .onTapGesture { detail = suggestion }
                            .contextMenu {
                                if skipped.contains(suggestion.address) {
                                    Button("Terugzetten") { setSkipped(suggestion.address, false) }
                                } else {
                                    Button("Overslaan") { setSkipped(suggestion.address, true) }
                                }
                            }
                        }
                    }
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
            }
            .scrollIndicators(.never)
        }
        .onAppear {
            // Testmodus: `-adresboekDetail YES` opent de eerste suggestie.
            if TestMode.isOn, UserDefaults.standard.bool(forKey: "adresboekDetail") { detail = Self.suggestions(days: days).first }
        }
        .sheet(item: $detail) { suggestion in
            SuggestionDetail(suggestion: suggestion) { text in
                detail = nil
                guard let text else { return }
                updated[suggestion.address] = text
                // Na het sluiten van het venster, anders valt de golf weg achter het verdwijnende venster.
                Task {
                    try? await Task.sleep(for: .seconds(0.3))
                    await sweepAway(suggestion.address)
                }
            }
        }
    }

    private func aside(all: [ABSuggestion], open: [ABSuggestion], matches: [String]) -> some View {
        let people = Self.peopleMailed(days: days)
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                ABLabel("Gemaild in", size: 11.5)
                ABSegment(options: [(30, "30 d"), (60, "60 d"), (90, "90 d")], selection: $days, equal: true)
                // Alleen een gegeven; kiezen wat je ziet doe je onder Tonen.
                Text("\(people) mensen, \(max(0, people - all.count)) al in adresboek")
                    .font(.werk(size: 12.5))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                ABLabel("Toevoegen aan", size: 11.5)
                ABBookPicker(selection: Binding(get: { store.defaultBook }, set: { store.defaultBook = $0 }))
            }
            VStack(alignment: .leading, spacing: 2) {
                ABLabel("Tonen", size: 11.5).padding(.bottom, 4)
                filterRow("Alles", open.count, .all)
                filterRow("Nieuw", open.count - matches.count, .new)
                filterRow("Samenvoegen", matches.count, .merge)
                filterRow("Overgeslagen", all.filter { skipped.contains($0.address) }.count, .skipped)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxHeight: .infinity)
        .abPanel()
    }

    /// Iedereen aan wie je in de periode mailde (zonder eigen en automatische adressen).
    @MainActor private static var peopleCache: [String: Int] = [:]

    static func peopleMailed(days: Int) -> Int {
        let key = "\(days)-\(MailActivityStore.shared.records.count)"
        if let cached = peopleCache[key] { return cached }
        let count = countPeopleMailed(days: days)
        peopleCache[key] = count
        return count
    }

    private static func countPeopleMailed(days: Int) -> Int {
        let own = GmailSession.shared.ownAddresses
        let since = Date().addingTimeInterval(-Double(days) * 86_400)
        var people = Set<String>()
        for record in MailActivityStore.shared.records where record.isSent && record.date >= since {
            for address in record.addresses where !own.contains(address) && !ABSuggestions.isAutomatic(address) {
                people.insert(address)
            }
        }
        return people.count
    }

    private func filterRow(_ title: String, _ count: Int, _ value: Filter) -> some View {
        Button { filter = value } label: {
            HStack {
                Text(title).font(.werk(size: 14, weight: filter == value ? .medium : .regular))
                Spacer()
                Text("\(count)").font(.werk(size: 14)).foregroundStyle(ThingsColor.textSecondary)
            }
            .foregroundStyle(ThingsColor.textPrimary)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(filter == value ? ThingsColor.selection : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func setSkipped(_ address: String, _ on: Bool) {
        var set = skipped
        if on { set.insert(address) } else { set.remove(address) }
        skippedRaw = set.sorted().joined(separator: ",")
    }

    /// Afwijzen onthoudt dat je deze suggestie niet wilt (als Overslaan); de kaart implodeert naar het kruisje en de
    /// rest schuift op.
    private func reject(_ suggestion: ABSuggestion) {
        let address = suggestion.address
        UndoCenter.shared.record("Suggestie afwijzen", undo: {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) { self.setSkipped(address, false) }
        })
        guard WaterDrop.isOn else {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) { setSkipped(address, true) }
            return
        }
        rejecting[address] = Date()
        Task {
            try? await Task.sleep(for: .seconds(ABSweep<EmptyView>.inwardDuration))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                setSkipped(address, true)
                rejecting[address] = nil
            }
        }
    }

    private func add(_ suggestion: ABSuggestion) async {
        busy.insert(suggestion.address)
        defer { busy.remove(suggestion.address) }
        guard let (change, undo, book) = await Self.change(for: suggestion) else { return }
        do {
            try await store.apply([change])
            added[suggestion.address] = (book, undo)
            guard WaterDrop.isOn else { return }
            UndoCenter.shared.record("Contact toevoegen", undo: { self.undo(suggestion) })
            await sweepAway(suggestion.address)
        } catch {
            AppState.shared.announce("Toevoegen mislukt: \(error.localizedDescription)", seconds: 4)
        }
    }

    /// De golf vanuit het plusje over de kaart (`ABSweep`), daarna gaat de kaart weg en schuiven de andere op.
    private func sweepAway(_ address: String) async {
        guard WaterDrop.isOn else { return }
        sweeping[address] = Date()
        try? await Task.sleep(for: .seconds(ABSweep<EmptyView>.duration))
        withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
            gone.insert(address)
            sweeping[address] = nil
        }
    }

    private func addAll(_ list: [ABSuggestion]) {
        addingAll = true
        Task {
            defer { addingAll = false }
            var changes: [AddressBookStore.Change] = []
            var done: [String: (book: String, undo: AddressBookStore.Change)] = [:]
            for suggestion in list {
                if let (change, undo, book) = await Self.change(for: suggestion) {
                    changes.append(change)
                    done[suggestion.address] = (book, undo)
                }
            }
            do {
                try await store.apply(changes)
                added.merge(done) { $1 }
                AppState.shared.announce("\(changes.count) contacten toegevoegd")
            } catch {
                AppState.shared.announce("Toevoegen mislukt: \(error.localizedDescription)", seconds: 4)
            }
        }
    }

    private func undo(_ suggestion: ABSuggestion) {
        guard let done = added[suggestion.address] else { return }
        Task {
            var change = done.undo
            // Een nieuw contact heeft na bewaren een ander id: opzoeken op het adres.
            if case .remove(let placeholder) = change,
               let created = store.contacts.first(where: { contact in
                   contact.container == placeholder.container
                       && contact.emails.contains { ABMatch.emailKey($0.value) == suggestion.address } }) {
                change = .remove(created)
            }
            do {
                try await store.apply([change])
                withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                    added[suggestion.address] = nil
                    gone.remove(suggestion.address)
                }
            } catch {
                AppState.shared.announce("Ongedaan maken mislukt: \(error.localizedDescription)", seconds: 4)
            }
        }
    }

    /// Nieuw in het standaardadresboek, of samenvoegen met wie het al is; met wat ongedaan maken doet.
    static func change(for suggestion: ABSuggestion) async
        -> (AddressBookStore.Change, AddressBookStore.Change, String)? {
        let store = AddressBookStore.shared
        guard let card = await store.mailCard(for: suggestion.address, name: suggestion.name) else { return nil }
        if let existing = store.match(card) {
            var merged = ABMerge.merge(existing, with: card)
            if !store.notesAvailable { merged.note = existing.note }
            return (.update(merged), .update(existing), store.book(existing.container)?.name ?? "")
        }
        guard let book = store.defaultBook else { return nil }
        var new = card
        new.container = book
        let name = store.book(book).map { $0.isICloud ? "iCloud" : $0.name } ?? ""
        return (.create(new), .remove(new), name)
    }
}

private struct SuggestionCard: View {
    let suggestion: ABSuggestion
    let busy: Bool
    var reject: (() -> Void)?
    let add: () -> Void
    @State private var card: ABContact?

    var body: some View {
        let card = card ?? SuggestionsTab.preview(suggestion)
        let existing = AddressBookStore.shared.match(card)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ABAvatar(contact: card, size: 42, fill: ThingsColor.backgroundContent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(card.fullName.isEmpty ? card.displayName : card.fullName).font(.werk(size: 16, weight: .semibold))
                        .foregroundStyle(ThingsColor.textPrimary)
                    let role = [card.jobTitle, card.organization].filter { !$0.isEmpty }.joined(separator: " · ")
                    Text(existing != nil && role.isEmpty ? suggestion.address : role)
                        .font(.werk(size: 12.5)).foregroundStyle(ThingsColor.textSecondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let reject {
                    ABRoundButton(systemImage: "xmark", color: ThingsColor.textSecondary, help: "Afwijzen", action: reject)
                        .disabled(busy)
                }
                ABRoundButton(systemImage: busy ? "hourglass" : (existing == nil ? "plus" : "arrow.triangle.merge"),
                              color: ThingsColor.accent, help: existing == nil ? "Toevoegen" : "Samenvoegen", action: add)
                    .disabled(busy)
            }
            if let existing {
                mergeBox(card: card, existing: existing)
            } else {
                fields(card)
            }
            HStack(spacing: 8) {
                ABBadge(text: existing == nil ? "Nieuw" : "Samenvoegen", blue: existing != nil)
                Text(suggestion.sent == suggestion.total
                     ? "\(suggestion.sent)× gemaild, geen antwoord"
                     : "\(suggestion.total) mails · laatst \(ABLook.when(suggestion.last, time: false))")
                    .font(.werk(size: 12)).foregroundStyle(ThingsColor.textSecondary).lineLimit(1)
                Spacer(minLength: 0)
                if existing == nil { ABCompleteness(filled: card.filledFields) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .abPanel(white: true, radius: 18)
        .overlay {
            if existing != nil { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(ThingsColor.selection, lineWidth: 2) }
        }
        .task(id: suggestion.address) {
            self.card = await AddressBookStore.shared.mailCard(for: suggestion.address, name: suggestion.name)
        }
    }

    private func fields(_ card: ABContact) -> some View {
        var items: [(String, String)] = card.emails.prefix(1).map { ("E-mail", $0.value) }
        items += card.phones.map { (ABLook.phoneTitle($0.label), $0.value) }
        items += card.urls.prefix(1).map { ("Website", $0.value) }
        items += card.addresses.prefix(1).map { (ABLook.titled("Adres", $0.label), [$0.street, $0.city].filter { !$0.isEmpty }.joined(separator: ", ")) }
        if items.count < 4, !card.organization.isEmpty { items.append(("Bedrijf", card.organization)) }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .topLeading),
                                   GridItem(.flexible(), spacing: 12, alignment: .topLeading)],
                         alignment: .leading, spacing: 8) {
            ForEach(Array(items.prefix(4).enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 1) {
                    ABLabel(item.0, size: 11.5)
                    Text(item.1).font(.werk(size: 13)).foregroundStyle(ThingsColor.textPrimary).lineLimit(1)
                }
            }
        }
    }

    private func mergeBox(card: ABContact, existing: ABContact) -> some View {
        let emails = Set(existing.emails.map { ABMatch.emailKey($0.value) })
        let sameEmail = card.emails.contains { emails.contains(ABMatch.emailKey($0.value)) }
        let phones = Set(existing.phones.map { ABMatch.phoneKey($0.value) })
        let samePhone = card.phones.contains { phones.contains(ABMatch.phoneKey($0.value)) }
        let reason = sameEmail ? "zelfde e-mail" : samePhone ? "zelfde telefoon" : "zelfde naam"
        let merged = ABMerge.merge(existing, with: card)
        let book = AddressBookStore.shared.book(existing.container)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ABDot(color: ABLook.dot(book), size: 7)
                Text("Lijkt op ") + Text(existing.displayName).fontWeight(.semibold) + Text(" · \(reason)")
            }
            .foregroundStyle(ThingsColor.textPrimary)
            let summary = SuggestionDetail.summary(existing, merged)
            Text(summary.isEmpty ? "Niets nieuws" : summary).foregroundStyle(ThingsColor.textSecondary)
                .lineLimit(3)
        }
        .font(.werk(size: 13))
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThingsColor.backgroundSidebar, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct AddedCard: View {
    let suggestion: ABSuggestion
    let book: String
    var undo: (() -> Void)?
    var dimmed = true
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.werk(size: 16, weight: .bold))
                .foregroundStyle(Color(glassHex: 0x22A06B))
                .frame(width: 42, height: 42)
                .background(Color(glassHex: 0x22A06B).opacity(0.13), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(SuggestionsTab.preview(suggestion).displayName).font(.werk(size: 16, weight: .semibold))
                Text(book).font(.werk(size: 12.5)).foregroundStyle(ThingsColor.textSecondary)
            }
            .foregroundStyle(ThingsColor.textPrimary)
            .lineLimit(1)
            Spacer(minLength: 0)
            if let undo { ABGlassButton(title: "Ongedaan", action: undo) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .abPanel(white: true, radius: 18)
        .opacity(dimmed ? 0.6 : 1)
    }
}

/// De golf van de actieknop (liquidglass.onemorethink.dev, Action Button met sweep), alleen binnen een kaart: de kaart
/// buigt even naar het plusje, een ring van vier blauwen gaat vanuit het plusje open en achter de ring staat `success`.
private struct ABSweep<Success: View>: View {
    static var duration: Double { 0.95 }
    static var inwardDuration: Double { 0.62 }
    let start: Date
    /// Afwijzen: andersom, een implosie. De kaart zelf (`success`) trekt zich in ringen terug in het kruisje links van
    /// het plusje.
    var inward = false
    @ViewBuilder let success: Success
    private static var colors: [Color] {
        [Color(glassHex: 0x8EC5FF), Color(glassHex: 0x3D8BFF), Color(glassHex: 0x1A5FE0), Color(glassHex: 0x0B3D9C)]
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            // Het plusje: rechtsboven in de kaart (padding 16, knop 38); het kruisje staat 8 links daarvan.
            let origin = CGPoint(x: size.width - (inward ? 81 : 35), y: 37)
            let reach = hypot(origin.x, size.height - origin.y) + 60
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSince(start)
                let u = inward ? min(1, max(0, t / Self.inwardDuration)) : min(1, max(0, (t - 0.1) / 0.62))
                let band: CGFloat = 9
                // Naar buiten remt af; naar binnen versnelt, als iets dat wordt opgezogen (begint met de hele kaart
                // binnen de ringen).
                let r = inward ? (1 - pow(u, 2.4)) * (reach + 4 * band) : (1 - pow(1 - u, 3)) * reach
                ZStack {
                    success
                        .frame(width: size.width, height: size.height)
                        .mask {
                            Circle().frame(width: max(0, r - 4 * band) * 2, height: max(0, r - 4 * band) * 2)
                                .position(origin)
                        }
                    ForEach(0..<4, id: \.self) { i in
                        let radius = max(0, r - CGFloat(i) * band - band / 2)
                        Circle()
                            .stroke(Self.colors[i], lineWidth: band + 0.5)
                            .frame(width: radius * 2, height: radius * 2)
                            .position(origin)
                    }
                    .opacity(1 - pow(u, 6))
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                // De kaart buigt eerst even naar het plusje toe; bij afwijzen krimpt hij mee naar het kruisje.
                .scaleEffect(inward ? 1 - 0.06 * u : 1 - 0.02 * sin(min(1, t / 0.3) * .pi),
                             anchor: UnitPoint(x: origin.x / size.width, y: origin.y / size.height))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Een suggestie open: wat de mail zegt, wat er nu in je adresboeken staat, en welke kaarten je bijwerkt. Meerdere
/// kaarten van dezelfde persoon in één adresboek worden daarbij één.
struct SuggestionDetail: View {
    let suggestion: ABSuggestion
    /// nil: gesloten zonder iets te doen; anders wat er op de kaart in de lijst komt.
    let close: (String?) -> Void
    private let store = AddressBookStore.shared
    @State private var card: ABContact?
    @State private var selected = Set<String>()
    @State private var book: String?
    @State private var saving = false
    /// Een nieuwe: meteen alle velden om aan te vullen (plakken uit een ander systeem).
    @State private var fields = ContactCard()
    /// Een bestaande: wat je in de velden veranderde of met het kruisje leegmaakte (leeg = weg).
    @State private var edits: [ABFieldEdit.Key: String] = [:]

    private var existing: [ABContact] { card.map { store.cards(of: $0) } ?? [] }

    var body: some View {
        let card = card ?? SuggestionsTab.preview(suggestion)
        let existing = existing
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                ABAvatar(contact: card, size: 52, fill: ThingsColor.backgroundContent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(card.displayName).font(.werk(size: 22, weight: .bold)).tracking(-0.6)
                    Text(suggestion.address).font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary)
                }
                .foregroundStyle(ThingsColor.textPrimary)
                Spacer()
                ABRoundButton(systemImage: "xmark", help: "Sluiten") { close(nil) }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if existing.isEmpty {
                        ContactFields(card: $fields, wide: true)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ABLabel("Uit mail")
                            fieldGrid(Self.fields(card))
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        ABLabel("In je adresboeken")
                        if existing.isEmpty {
                            HStack {
                                Text("Nieuw in").font(.werk(size: 14)).foregroundStyle(ThingsColor.textPrimary)
                                ABBookPicker(selection: Binding(get: { book ?? store.defaultBook }, set: { book = $0 }))
                                    .frame(width: 260)
                            }
                        }
                        ForEach(existing) { contact in contactBlock(contact, card: card) }
                        ForEach(mergedBooks(existing), id: \.self) { line in
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.triangle.merge").foregroundStyle(ThingsColor.accent)
                                Text(line)
                            }
                            .font(.werk(size: 13, weight: .medium))
                            .foregroundStyle(ThingsColor.textPrimary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                ABPrimaryButton(title: saving ? "Bezig…" : existing.isEmpty ? "Toevoegen"
                                : "\(Set(existing.filter { selected.contains($0.id) }.map(\.container)).count == 1 ? "1 kaart" : "\(Set(existing.filter { selected.contains($0.id) }.map(\.container)).count) kaarten") bijwerken") {
                    Task { await save(card: card, existing: existing) }
                }
                .disabled(saving || (!existing.isEmpty && selected.isEmpty) || (existing.isEmpty && (book ?? store.defaultBook) == nil))
            }
        }
        .padding(24)
        .frame(width: 720)
        .frame(minHeight: 420, maxHeight: 760)
        .task(id: suggestion.address) {
            let preview = ContactFields.card(from: SuggestionsTab.preview(suggestion))
            fields = preview
            let fetched = await store.mailCard(for: suggestion.address, name: suggestion.name)
            self.card = fetched
            // Wat je intussen al typte blijft staan.
            if let fetched, fields == preview { fields = ContactFields.card(from: fetched) }
            selected = Set((fetched.map { store.cards(of: $0) } ?? []).map(\.id))
        }
    }

    static func fields(_ contact: ABContact) -> [(String, String)] {
        var items: [(String, String)] = []
        if !contact.organization.isEmpty { items.append(("Bedrijf", contact.organization)) }
        if !contact.jobTitle.isEmpty { items.append(("Functie", contact.jobTitle)) }
        items += contact.emails.map { (ABLook.titled("E-mail", $0.label), $0.value) }
        items += contact.phones.map { (ABLook.phoneTitle($0.label), $0.value) }
        items += contact.urls.map { ("Website", $0.value) }
        items += contact.addresses.map { (ABLook.titled("Adres", $0.label), $0.oneLine) }
        return items
    }

    private func fieldGrid(_ items: [(String, String)]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .topLeading),
                            GridItem(.flexible(), spacing: 16, alignment: .topLeading)],
                  alignment: .leading, spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 1) {
                    ABLabel(item.0, size: 11.5)
                    Text(item.1).font(.werk(size: 13.5)).foregroundStyle(ThingsColor.textPrimary).textSelection(.enabled)
                }
            }
        }
    }

    private func contactBlock(_ contact: ABContact, card: ABContact) -> some View {
        let book = store.book(contact.container)
        let changes = Self.diff(contact, ABMerge.merge(contact, with: card))
        let on = Binding(get: { selected.contains(contact.id) },
                         set: { if $0 { selected.insert(contact.id) } else { selected.remove(contact.id) } })
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ABDot(color: ABLook.dot(book))
                Text(book.map(ABBookPicker.title) ?? "–").font(.werk(size: 13, weight: .semibold))
                Text(contact.displayName).font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary)
                Spacer()
                ABCheck(isOn: on)
            }
            .contentShape(Rectangle())
            .onTapGesture { on.wrappedValue.toggle() }
            if !changes.contains(where: { $0.state != .kept }) {
                Text("Niets nieuws").font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary)
            }
            // Eerst wat erbij komt en wat weggaat, dan de rest van de kaart (die blijft).
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .topLeading),
                                GridItem(.flexible(), spacing: 16, alignment: .topLeading)],
                      alignment: .leading, spacing: 10) {
                // Op plek, niet op `Change.id`: die is bij elke herteken nieuw, en dan verloor een veld na elke letter
                // de focus.
                ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                    VStack(alignment: .leading, spacing: 2) {
                        ABLabel(change.label, size: 11.5)
                        if change.state != .removed, let kind = Self.kind(of: change.label) {
                            editable(change, kind: kind)
                        } else {
                            HStack(spacing: 6) {
                                Text(change.value)
                                    .font(.werk(size: 13.5, weight: change.state == .added ? .semibold : .regular))
                                    .foregroundStyle(change.state == .kept ? ThingsColor.textSecondary
                                                     : change.state == .removed ? ThingsColor.textTertiary : ThingsColor.textPrimary)
                                    .strikethrough(change.state == .removed)
                                    .lineLimit(change.state == .removed ? 1 : nil)
                                    .truncationMode(.middle)
                                    .textSelection(.enabled)
                                if change.state == .added { ABBadge(text: "erbij") }
                                if change.state == .removed { ABBadge(text: "weg", white: true) }
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(ThingsColor.backgroundSidebar, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(selected.contains(contact.id) ? 1 : 0.55)
    }

    /// Een veld van de kaart zoals hij wordt: erin klikken om te veranderen, het kruisje maakt hem leeg (dan gaat hij weg).
    private func editable(_ change: Change, kind: ABFieldEdit.Kind) -> some View {
        let key = ABFieldEdit.Key(kind, change.value)
        let text = Binding(get: { edits[key] ?? change.value },
                           set: { edits[key] = $0 == change.value ? nil : $0 })
        return HStack(spacing: 6) {
            TextField("", text: text)
                .textFieldStyle(.plain)
                .font(.werk(size: 13.5, weight: change.state == .added ? .semibold : .regular))
                .foregroundStyle(change.state == .kept && edits[key] == nil ? ThingsColor.textSecondary : ThingsColor.textPrimary)
            if change.state == .added, !text.wrappedValue.isEmpty { ABBadge(text: "erbij") }
            if !text.wrappedValue.isEmpty {
                Button { text.wrappedValue = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.werk(size: 13))
                }
                .buttonStyle(.plain)
                .foregroundStyle(ThingsColor.textTertiary)
                .help("Leegmaken")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: 28)
        .background(ThingsColor.textPrimary.opacity(0.05), in: Capsule())
    }

    /// Welk soort veld bij een titel uit `fields` hoort; de notitie is niet te bewerken.
    static func kind(of label: String) -> ABFieldEdit.Kind? {
        if label.hasPrefix("Notitie") { return nil }
        if label.hasPrefix("Bedrijf") { return .organization }
        if label.hasPrefix("Functie") { return .jobTitle }
        if label.hasPrefix("E-mail") { return .email }
        if label.hasPrefix("Website") { return .url }
        if label.hasPrefix("Adres") { return .address }
        return .phone
    }

    struct Change: Identifiable {
        enum State { case added, removed, kept }
        let id = UUID()
        let label: String
        let value: String
        let state: State
    }

    /// Wat er van `before` naar `after` verandert: erbij, weg (zoals Outlook-links), en wat blijft.
    static func diff(_ before: ABContact, _ after: ABContact) -> [Change] {
        let key: ((String, String)) -> String = { ABLook.norm($0.1) }
        let old = fields(before), new = fields(after)
        let oldKeys = Set(old.map(key)), newKeys = Set(new.map(key))
        let added = new.filter { !oldKeys.contains(key($0)) }.map { Change(label: $0.0, value: $0.1, state: .added) }
        let notes = SyncTab.noteLines(after.note, over: before.note).map { Change(label: "Notitie", value: $0, state: .added) }
        let removed = old.filter { !newKeys.contains(key($0)) }.map { Change(label: $0.0, value: $0.1, state: .removed) }
        let kept = old.filter { newKeys.contains(key($0)) }.map { Change(label: $0.0, value: $0.1, state: .kept) }
        return added + notes + removed + kept
    }

    /// "Erbij: … · Weg: …" voor de kaart in de lijst.
    static func summary(_ before: ABContact, _ after: ABContact) -> String {
        let changes = diff(before, after)
        let short: (Change) -> String = { ABOutlook.isOutlookLink($0.value) ? "Outlook-link" : $0.value }
        let added = changes.filter { $0.state == .added }.map(short)
        let removed = changes.filter { $0.state == .removed }.map(short)
        return [added.isEmpty ? "" : "Erbij: " + added.joined(separator: ", "),
                removed.isEmpty ? "" : "Weg: " + removed.joined(separator: ", ")]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "2 kaarten in iCloud worden 1" voor elk adresboek met meer dan één gekozen kaart.
    private func mergedBooks(_ existing: [ABContact]) -> [String] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for contact in existing where selected.contains(contact.id) {
            if counts[contact.container] == nil { order.append(contact.container) }
            counts[contact.container, default: 0] += 1
        }
        return order.compactMap { id in
            guard let count = counts[id], count > 1 else { return nil }
            let name = store.book(id).map { $0.isICloud ? "iCloud" : $0.name } ?? ""
            return "\(count) kaarten in \(name) worden 1"
        }
    }

    private func save(card: ABContact, existing: [ABContact]) async {
        saving = true
        defer { saving = false }
        do {
            if existing.isEmpty {
                guard let book = book ?? store.defaultBook else { return }
                var new = ContactFields.apply(fields, to: card)
                new.container = book
                try await store.apply([.create(new)])
                close("Toegevoegd aan \(store.book(book).map { $0.isICloud ? "iCloud" : $0.name } ?? "")")
                return
            }
            var plan = ABUpdatePlan.make(card: card, existing: existing, selected: selected,
                                         notesWritable: store.notesAvailable)
            plan.update = plan.update.map { ABFieldEdit.apply(edits, to: $0) }
            for contact in plan.update {
                let before = existing.first { $0.id == contact.id } ?? contact
                store.noteFromMail(UpdateFromMailTab.fieldNames(from: before, to: contact), contactID: contact.id)
            }
            try await store.apply(plan.update.map { .update($0) } + plan.remove.map { .remove($0) })
            let books = Set(plan.update.map(\.container)).count
            close(plan.remove.isEmpty ? "Bijgewerkt in \(books) \(books == 1 ? "adresboek" : "adresboeken")"
                  : "Bijgewerkt, \(plan.remove.count) dubbele kaart\(plan.remove.count == 1 ? "" : "en") samengevoegd")
        } catch {
            AppState.shared.announce("Bijwerken mislukt: \(error.localizedDescription)", seconds: 4)
        }
    }
}

// MARK: - Uit mail bijwerken

struct UpdateFromMailTab: View {
    private let store = AddressBookStore.shared
    @AppStorage("addressBook.updateDays") private var days = 30
    @AppStorage("addressBook.updateSenders") private var senders = true
    @AppStorage("addressBook.updateRecipients") private var recipients = true
    @AppStorage("addressBook.updateSignatures") private var signatures = true
    @AppStorage("addressBook.updateMailboxes") private var mailboxesRaw = ""
    @State private var position = 0
    @State private var batchNumber = 0
    @State private var rows: [Row] = []
    @State private var loading = false
    @State private var filter = Kind?.none
    @State private var foundFills = 0
    @State private var foundPeople = 0

    static let batchSize = 10

    enum Kind: Hashable { case fill, change, new }

    struct Row: Identifiable {
        let id = UUID()
        let address: String
        let name: String
        let existing: ABContact?
        let card: ABContact
        let field: String
        let category: String
        let now: String
        let new: String
        let kind: Kind
        let source: String
        let apply: (inout ABContact) -> Void
        var on = true
        var firstOfNew = false
    }

    private var mailboxes: Set<String> { Set(mailboxesRaw.split(separator: ",").map(String.init)) }

    private func inPeriod(_ record: MailActivityRecord, since: Date) -> Bool {
        record.date >= since && (mailboxes.isEmpty || record.account.map(mailboxes.contains) == true)
    }

    /// Iedereen uit de gekozen mail in de periode, meeste mails eerst, met hoe (afzender of ontvanger) en hoe vaak.
    @State private var candidates: [(address: String, count: Int, sender: Bool)] = []
    @State private var mailsRead = 0

    private func findCandidates() -> [(address: String, count: Int, sender: Bool)] {
        let own = GmailSession.shared.ownAddresses
        let since = Date().addingTimeInterval(-Double(days) * 86_400)
        var counts: [String: (Int, Bool)] = [:]
        for record in MailActivityStore.shared.records where inPeriod(record, since: since) {
            let others = record.addresses.filter { !own.contains($0) }
            let people = record.isSent ? (recipients ? others : []) : (senders ? Array(others.prefix(1)) : [])
            for address in people where address.contains("@") {
                let current = counts[address] ?? (0, false)
                counts[address] = (current.0 + 1, current.1 || !record.isSent)
            }
        }
        // Eén keer per adres, niet per mail.
        counts = counts.filter { !ABSuggestions.isAutomatic($0.key) }
        return counts.sorted { ($0.value.0, $1.key) > ($1.value.0, $0.key) }.map { ($0.key, $0.value.0, $0.value.1) }
    }

    private func countMailsRead() -> Int {
        let since = Date().addingTimeInterval(-Double(days) * 86_400)
        return MailActivityStore.shared.records.filter { inPeriod($0, since: since) }.count
    }

    var body: some View {
        let all = candidates
        ABHeader { EmptyView() }
        HStack(alignment: .top, spacing: 12) {
            aside
                .frame(width: 290)
            table(all)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .abPanel(white: true)
        }
        .task(id: "\(days)-\(senders)-\(recipients)-\(signatures)-\(mailboxesRaw)-\(MailActivityStore.shared.records.count)") { await restart() }
    }

    private func restart() async {
        store.readSignatures = signatures
        candidates = findCandidates()
        mailsRead = countMailsRead()
        position = 0
        batchNumber = 0
        foundFills = 0
        foundPeople = 0
        rows = []
        await next(candidates)
    }

    private var aside: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                ABLabel("Mailboxen")
                FlowChips(items: GmailSession.shared.accounts.map { ($0, GmailSession.shortName($0).uppercased()) },
                          selected: mailboxes.isEmpty ? Set(GmailSession.shared.accounts) : mailboxes) { account in
                    var set = mailboxes.isEmpty ? Set(GmailSession.shared.accounts) : mailboxes
                    if set.contains(account) { set.remove(account) } else { set.insert(account) }
                    mailboxesRaw = set.count == GmailSession.shared.accounts.count ? "" : set.sorted().joined(separator: ",")
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ABLabel("Periode")
                ABSegment(options: [(30, "30 d"), (60, "60 d"), (90, "90 d")], selection: $days, equal: true)
            }
            VStack(alignment: .leading, spacing: 2) {
                ABLabel("Kijken naar").padding(.bottom, 4)
                check("Afzenders", $senders)
                check("Ontvangers en cc", $recipients)
                check("Handtekeningen", $signatures)
            }
            VStack(alignment: .leading, spacing: 8) {
                ABLabel("Nieuwe contacten in")
                ABBookPicker(selection: Binding(get: { store.defaultBook }, set: { store.defaultBook = $0 }))
            }
            Rectangle().fill(ThingsColor.separator).frame(height: 1)
            HStack(alignment: .top, spacing: 8) {
                number(mailsRead, "mails gelezen")
                number(foundFills, "aanvullingen", accent: true)
                number(foundPeople, "nieuwe personen")
            }
            Spacer(minLength: 0)
            ABGlassButton(title: "Opnieuw lezen", fullWidth: true) { Task { await restart() } }
        }
        .padding(20)
        .frame(maxHeight: .infinity)
        .abPanel()
    }

    private func check(_ title: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.werk(size: 14)).foregroundStyle(ThingsColor.textPrimary)
            Spacer()
            ABCheck(isOn: value)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 2)
        .contentShape(Rectangle())
        .onTapGesture { value.wrappedValue.toggle() }
    }

    private func number(_ value: Int, _ label: String, accent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value.formatted(.number.locale(Locale(identifier: "nl_NL"))))
                .font(.werk(size: 20, weight: .semibold))
                .foregroundStyle(accent ? ThingsColor.accent : ThingsColor.textPrimary)
            Text(label).font(.werk(size: 11)).foregroundStyle(ThingsColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func table(_ all: [(address: String, count: Int, sender: Bool)]) -> some View {
        let shown = $rows.filter { filter == nil || $0.wrappedValue.kind == filter }
        let checked = rows.filter(\.on)
        let batches = max(1, Int((Double(all.count) / Double(Self.batchSize)).rounded(.up)))
        let book = store.defaultBook.flatMap { store.book($0) }.map { $0.isICloud ? "iCloud" : $0.name } ?? "–"
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(rows.isEmpty && !loading ? "Niets meer bij te werken" : "Batch \(max(1, batchNumber)) van \(batches)")
                    .font(.werk(size: 22, weight: .bold)).tracking(-0.6)
                Text("\(checked.count) van \(rows.count) aangevinkt")
                    .font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary).padding(.top, 3)
                Spacer()
                ABSegment(options: [(nil, "Alles"), (Kind.fill, "Aanvullen"), (Kind.change, "Gewijzigd"), (Kind.new, "Nieuw")],
                          selection: $filter, size: 12.5, soft: true)
            }
            .foregroundStyle(ThingsColor.textPrimary)
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 6)
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        Color.clear.frame(width: 34, height: 1)
                        header("Contact", 0.20)
                        header("Veld", 0.13)
                        header("Nu", 0.19)
                        header("Uit mail", 0.22)
                        header("Bron", 0.22)
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(shown) { $row in
                        GridRow(alignment: .center) {
                            ABCheck(isOn: $row.on, size: 17).frame(width: 34)
                            HStack(spacing: 6) {
                                Text(row.name).font(.werk(size: 13.5, weight: .medium))
                                if row.firstOfNew { ABBadge(text: "nieuw") }
                            }
                            .cell()
                            Text(row.field).foregroundStyle(ThingsColor.textSecondary).cell()
                            Group {
                                if row.kind == .change {
                                    Text(row.now).strikethrough().foregroundStyle(ThingsColor.textSecondary)
                                } else {
                                    Text(row.existing == nil ? "geen contact" : "leeg").foregroundStyle(ThingsColor.textTertiary)
                                }
                            }
                            .cell()
                            Text(row.new).fontWeight(.medium).cell()
                            Text(row.source).foregroundStyle(ThingsColor.textSecondary).cell()
                        }
                        .font(.werk(size: 13.5))
                        .foregroundStyle(ThingsColor.textPrimary)
                        Divider().opacity(0.6).gridCellUnsizedAxes(.horizontal)
                    }
                }
                .padding(.horizontal, 12)
            }
            .overlay { if loading { ProgressView() } }
            Divider().opacity(0.6)
            HStack(spacing: 10) {
                let fills = checked.filter { $0.kind == .fill }.count
                let changes = checked.filter { $0.kind == .change }.count
                let people = Set(checked.filter { $0.kind == .new }.map(\.address)).count
                Text("\(fills) aanvullingen · \(changes) gewijzigd · \(people) nieuwe personen → \(book)")
                    .font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary)
                Spacer()
                ABGlassButton(title: "Batch overslaan") { Task { await next(all.map(\.address)) } }
                    .disabled(loading || position >= all.count)
                ABPrimaryButton(title: "\(Set(checked.map(\.address)).count) bijwerken") { Task { await apply(all.map(\.address)) } }
                    .disabled(loading || checked.isEmpty)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
    }

    private func header(_ title: String, _ share: CGFloat) -> some View {
        ABLabel(title).padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .gridColumnAlignment(.leading)
    }

    private func next(_ all: [(address: String, count: Int, sender: Bool)]) async { await next(all.map(\.address)) }

    /// De volgende tien mensen met iets nieuws (wie niets nieuws heeft wordt overgeslagen).
    private func next(_ all: [String]) async {
        loading = true
        defer { loading = false }
        let info = Dictionary(candidates.map { ($0.address, ($0.count, $0.sender)) }, uniquingKeysWith: { a, _ in a })
        var found: [Row] = []
        var people = 0
        while people < Self.batchSize, position < all.count {
            let address = all[position]
            position += 1
            guard let card = await store.mailCard(for: address, name: MailActivityStore.shared.names[address]) else { continue }
            let existing = store.match(card)
            let source = sourceText(address, info: info[address])
            let new = Self.rows(address: address, existing: existing, card: card, source: source,
                                notes: store.notesAvailable)
            if !new.isEmpty {
                found += new
                people += 1
                if existing == nil { foundPeople += 1 } else { foundFills += new.count }
            }
        }
        rows = found
        batchNumber += 1
    }

    private func sourceText(_ address: String, info: (Int, Bool)?) -> String {
        let source = store.mailSources[address]
        if let source, source.signature {
            let date = Self.mailDate(source.date).map { ABLook.when($0, time: false) } ?? ""
            return ["Handtekening", source.subject, date].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        let count = info?.0 ?? 0
        return info?.1 == true ? "Afzender · \(count) mails" : "Ontvanger · \(count) mails van jou"
    }

    static func mailDate(_ header: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss Z"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: header.components(separatedBy: " (").first ?? header) { return date }
        }
        return nil
    }

    /// Per veld een regel: aanvullen (leeg), gewijzigd (de oude waarde naar de notitie) of een nieuwe persoon.
    static func rows(address: String, existing: ABContact?, card: ABContact, source: String, notes: Bool) -> [Row] {
        var result: [Row] = []
        let name = existing?.displayName ?? card.displayName
        func add(_ field: String, _ category: String, now: String, new: String, kind: Kind, _ apply: @escaping (inout ABContact) -> Void) {
            result.append(Row(address: address, name: name, existing: existing, card: card, field: field, category: category,
                              now: now, new: new, kind: kind, source: source, apply: apply))
        }
        let base = existing ?? ABContact()
        let kindFor: (Bool) -> Kind = { _ in existing == nil ? .new : .fill }
        for (label, path) in [("Bedrijf", \ABContact.organization), ("Functie", \.jobTitle)] {
            let mine = base[keyPath: path], theirs = card[keyPath: path]
            guard !theirs.isEmpty else { continue }
            if mine.isEmpty {
                add(label, label, now: "", new: theirs, kind: kindFor(true)) { $0[keyPath: path] = theirs }
            } else if notes, ABLook.norm(mine) != ABLook.norm(theirs) {
                add(label, label, now: mine, new: theirs, kind: .change) { contact in
                    contact.note = [contact.note, "\(label): \(contact[keyPath: path])"].filter { !$0.isEmpty }.joined(separator: "\n")
                    contact[keyPath: path] = theirs
                }
            }
        }
        for email in card.emails where !base.emails.contains(where: { ABMatch.emailKey($0.value) == ABMatch.emailKey(email.value) }) {
            add(ABLook.titled("E-mail", email.label), "E-mail", now: "", new: email.value, kind: kindFor(true)) { $0.emails.append(email) }
        }
        for phone in card.phones where !base.phones.contains(where: { ABMatch.phoneKey($0.value) == ABMatch.phoneKey(phone.value) }) {
            add(ABLook.phoneTitle(phone.label), "Telefoon", now: "", new: phone.value, kind: kindFor(true)) { $0.phones.append(phone) }
        }
        for url in card.urls where !base.urls.contains(where: { ABLook.norm($0.value) == ABLook.norm(url.value) }) {
            add("Website", "Website", now: "", new: url.value, kind: kindFor(true)) { $0.urls.append(url) }
        }
        for address in card.addresses where !address.isEmpty && base.addresses.isEmpty {
            add(ABLook.titled("Adres", address.label), "Adres", now: "", new: address.oneLine, kind: kindFor(true)) { $0.addresses.append(address) }
        }
        if existing == nil, !result.isEmpty { result[0].firstOfNew = true }
        return result
    }

    /// De velden die erbij komen van `old` naar `new` (voor "Vult aan").
    static func fieldNames(from old: ABContact, to new: ABContact) -> [String] {
        var names: [String] = []
        if old.organization.isEmpty && !new.organization.isEmpty { names.append("Bedrijf") }
        if old.jobTitle.isEmpty && !new.jobTitle.isEmpty { names.append("Functie") }
        if new.emails.count > old.emails.count { names.append("E-mail") }
        if new.phones.count > old.phones.count { names.append("Telefoon") }
        if new.urls.count > old.urls.count { names.append("Website") }
        if new.addresses.count > old.addresses.count { names.append("Adres") }
        return names
    }

    private func apply(_ all: [String]) async {
        let checked = rows.filter(\.on)
        var changes: [AddressBookStore.Change] = []
        var fresh: [(String, [String])] = []
        for address in Set(checked.map(\.address)) {
            let mine = checked.filter { $0.address == address }
            guard let first = mine.first else { continue }
            if var contact = first.existing {
                for row in mine { row.apply(&contact) }
                changes.append(.update(contact))
                fresh.append((contact.id, mine.map(\.category)))
            } else {
                var contact = ABContact(container: store.defaultBook ?? "", givenName: first.card.givenName,
                                        familyName: first.card.familyName)
                for row in mine { row.apply(&contact) }
                changes.append(.create(contact))
            }
        }
        do {
            try await store.apply(changes)
            for (id, fields) in fresh { store.noteFromMail(fields, contactID: id) }
            await next(all)
        } catch {
            AppState.shared.announce("Bijwerken mislukt: \(error.localizedDescription)", seconds: 4)
        }
    }
}

private extension View {
    func cell() -> some View {
        lineLimit(1).padding(.horizontal, 10).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Chips die naar de volgende regel lopen.
private struct FlowChips: View {
    let items: [(id: String, title: String)]
    let selected: Set<String>
    let toggle: (String) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(items, id: \.id) { item in
                ABChip(title: item.title, on: selected.contains(item.id)) { toggle(item.id) }
            }
        }
    }
}

// MARK: - Synchroniseren

struct SyncTab: View {
    private let store = AddressBookStore.shared
    @AppStorage(AddressBookStore.syncLeftKey) private var left = ""
    @AppStorage(AddressBookStore.syncRightKey) private var right = ""
    @AppStorage(AddressBookStore.dailySyncKey) private var daily = false
    @State private var running = false

    /// Wat het tabblad laat zien; in de achtergrond berekend (duizenden kaarten), opnieuw na elke wijziging.
    struct Analysis: @unchecked Sendable {
        var plan: ABSyncPlan?
        var doubts: [(name: String, field: String, left: String, right: String)] = []
        var outlookLinks = 0
        var outlookContacts: [ABContact] = []
        var noEmailOrPhone = 0
        var noCountry = 0
    }
    @State private var analysis = Analysis()

    private var plan: ABSyncPlan? { analysis.plan }

    nonisolated static func analyse(_ contacts: [ABContact], left: String, right: String, notes: Bool) -> Analysis {
        var result = Analysis()
        if !left.isEmpty, !right.isEmpty, left != right {
            let both = contacts.filter { $0.container == left || $0.container == right }
            result.plan = ABSyncPlan.make(left: both.filter { $0.container == left }, right: both.filter { $0.container == right },
                                          leftContainer: left, rightContainer: right, notesWritable: notes)
            for group in ABMatch.groups(both) {
                guard let a = group.first(where: { $0.container == left }), let b = group.first(where: { $0.container == right })
                else { continue }
                for (label, path) in [("Voornaam", \ABContact.givenName), ("Achternaam", \.familyName),
                                      ("Bedrijf", \.organization), ("Functie", \.jobTitle)] {
                    let x = a[keyPath: path], y = b[keyPath: path]
                    if !x.isEmpty, !y.isEmpty, x.lowercased().filter({ $0.isLetter || $0.isNumber })
                        != y.lowercased().filter({ $0.isLetter || $0.isNumber }) {
                        result.doubts.append((a.displayName, label, x, y))
                    }
                }
            }
        }
        for contact in contacts {
            let (clean, removed) = ABOutlook.stripped(contact)
            if removed > 0 { result.outlookLinks += removed; result.outlookContacts.append(clean) }
            if contact.emails.isEmpty && contact.phones.isEmpty { result.noEmailOrPhone += 1 }
            result.noCountry += contact.phones.filter { !$0.value.trimmingCharacters(in: .whitespaces).hasPrefix("+") }.count
        }
        return result
    }

    /// Regels die de samenvoeging aan de notitie toevoegt.
    static func noteLines(_ note: String, over original: String) -> [String] {
        let old = Set(original.components(separatedBy: "\n"))
        return note.components(separatedBy: "\n").filter { !$0.isEmpty && !old.contains($0) }
    }

    var body: some View {
        let plan = plan
        let doubts = analysis.doubts
        ABHeader {
            ABPrimaryButton(title: running ? "Bezig…" : "Synchroniseren") { if let plan { run(plan) } }
                .disabled(plan?.isEmpty != false || running)
        }
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 12) {
                HStack(spacing: 16) {
                    side(book: $left, side: plan?.left)
                    VStack(spacing: 8) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.werk(size: 22, weight: .semibold))
                            .foregroundStyle(ThingsColor.accent)
                            .frame(width: 56, height: 56)
                            .abGlass(Circle())
                        Text("Beide kanten\naanvullen")
                            .font(.werk(size: 12)).multilineTextAlignment(.center).foregroundStyle(ThingsColor.textSecondary)
                    }
                    .frame(width: 120)
                    side(book: $right, side: plan?.right)
                }
                .padding(20)
                .abPanel()
                doubtTable(doubts)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .abPanel(white: true)
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 12) {
                rules
                cleanup
                Spacer(minLength: 0)
            }
            .frame(width: 330)
        }
        .task(id: "\(store.sortedContacts.count)-\(store.version)-\(left)-\(right)-\(store.notesAvailable)") {
            let contacts = store.contacts, left = left, right = right, notes = store.notesAvailable
            analysis = await Task.detached(priority: .userInitiated) {
                SyncTab.analyse(contacts, left: left, right: right, notes: notes)
            }.value
        }
        .onChange(of: store.books.map(\.id), initial: true) {
            if !store.books.contains(where: { $0.id == left }) { left = "" }
            if !store.books.contains(where: { $0.id == right }) { right = "" }
            if left.isEmpty { left = store.books.first(where: \.isICloud)?.id ?? store.books.first?.id ?? "" }
            if right.isEmpty { right = store.books.first(where: { $0.id != left })?.id ?? "" }
        }
    }

    private func side(book: Binding<String>, side: ABSyncPlan.Side?) -> some View {
        let count = store.book(book.wrappedValue)?.count ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            ABBookPicker(selection: Binding(get: { book.wrappedValue.isEmpty ? nil : book.wrappedValue },
                                            set: { book.wrappedValue = $0 ?? "" }), bold: true)
                .fixedSize()
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(count.formatted(.number.locale(Locale(identifier: "nl_NL")))).font(.werk(size: 30, weight: .bold)).tracking(-1)
                Text("contacten").font(.werk(size: 14)).foregroundStyle(ThingsColor.textSecondary)
            }
            VStack(spacing: 5) {
                stat("Krijgt nieuwe contacten", side.map { "+ \($0.create.count)" } ?? "–", accent: true)
                stat("Wordt aangevuld", side.map { "\($0.update.count)" } ?? "–")
                stat("Dubbele samengevoegd", side.map { "\($0.remove.count)" } ?? "–")
            }
        }
        .foregroundStyle(ThingsColor.textPrimary)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .abPanel(white: true, radius: 18)
    }

    private func stat(_ label: String, _ value: String, accent: Bool = false) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).fontWeight(.semibold).foregroundStyle(accent ? ThingsColor.accent : ThingsColor.textPrimary)
        }
        .font(.werk(size: 13.5))
    }

    private func doubtTable(_ doubts: [(name: String, field: String, left: String, right: String)]) -> some View {
        let leftName = store.book(left).map { $0.isICloud ? "iCloud" : $0.name } ?? ""
        let rightName = store.book(right).map { $0.isICloud ? "iCloud" : $0.name } ?? ""
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Twijfel").font(.werk(size: 20, weight: .bold)).tracking(-0.5)
                Text(store.notesAvailable
                     ? "\(doubts.count) \(doubts.count == 1 ? "veld" : "velden") · de andere waarde gaat naar de notitie, niets gaat weg"
                     : "\(doubts.count) \(doubts.count == 1 ? "veld" : "velden") · niet samengevoegd: de notitie is voor Zwoegbank niet beschikbaar")
                    .font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary)
            }
            .foregroundStyle(ThingsColor.textPrimary)
            .padding(.horizontal, 4)
            .padding(.bottom, 8)
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(["Contact", "Veld", leftName, rightName, "Wordt"], id: \.self) { title in
                            ABLabel(title).padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(Array(doubts.enumerated()), id: \.offset) { _, doubt in
                        GridRow {
                            Text(doubt.name).fontWeight(.medium).cell()
                            Text(doubt.field).foregroundStyle(ThingsColor.textSecondary).cell()
                            Text(doubt.left).cell()
                            Text(doubt.right).cell()
                            Group {
                                if store.notesAvailable {
                                    Text(doubt.left) + Text(" · \(doubt.right) naar notitie").foregroundColor(ThingsColor.textSecondary)
                                } else {
                                    Text("Blijft dubbel").foregroundColor(ThingsColor.textSecondary)
                                }
                            }
                            .cell()
                        }
                        .font(.werk(size: 13))
                        .foregroundStyle(ThingsColor.textPrimary)
                        Divider().opacity(0.6).gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: 4) {
            ABLabel("Regels").padding(.bottom, 6)
            rule("Liever te veel dan te weinig")
            rule("Nooit dubbele contacten")
            rule("Bij twijfel naar de notitie")
            HStack {
                Text("Elke dag vanzelf").font(.werk(size: 14)).foregroundStyle(ThingsColor.textPrimary)
                Spacer()
                ABCheck(isOn: $daily)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .onTapGesture { daily.toggle() }
            Text("Zelfde persoon: e-mail, telefoon of naam met bedrijf")
                .font(.werk(size: 12.5)).foregroundStyle(ThingsColor.textSecondary).padding(.top, 6)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .abPanel()
    }

    /// De regels van het samenvoegen liggen vast; ze staan er om te zien wat er gebeurt.
    private func rule(_ title: String) -> some View {
        HStack {
            Text(title).font(.werk(size: 14)).foregroundStyle(ThingsColor.textPrimary)
            Spacer()
            ABCheck(isOn: .constant(true)).allowsHitTesting(false)
        }
        .padding(.vertical, 7)
    }

    private var cleanup: some View {
        let outlook = (links: analysis.outlookLinks, contacts: analysis.outlookContacts,
                       sample: analysis.outlookLinks > 0 ? "ms-outlook://people/…?accountKey=…" : nil)
        let noEmailOrPhone = analysis.noEmailOrPhone
        let noCountry = analysis.noCountry
        return VStack(alignment: .leading, spacing: 10) {
            ABLabel("Opruimen")
            HStack(spacing: 12) {
                Image(systemName: "link")
                    .font(.werk(size: 16, weight: .semibold))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .frame(width: 42, height: 42)
                    .background(ThingsColor.backgroundContent, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("Outlook-links").font(.werk(size: 15, weight: .semibold))
                    Text("\(outlook.links) links in \(outlook.contacts.count) contacten")
                        .font(.werk(size: 12.5)).foregroundStyle(ThingsColor.textSecondary)
                }
                .foregroundStyle(ThingsColor.textPrimary)
            }
            if let sample = outlook.sample {
                Text(sample)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ThingsColor.backgroundSidebar, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            ABGlassButton(title: "Links weghalen", fullWidth: true) {
                Task {
                    do {
                        try await store.apply(outlook.contacts.map { .update($0) })
                        AppState.shared.announce("\(outlook.links) Outlook-links weg")
                    } catch {
                        AppState.shared.announce("Opruimen mislukt: \(error.localizedDescription)", seconds: 4)
                    }
                }
            }
            .disabled(outlook.links == 0)
            Rectangle().fill(ThingsColor.separator).frame(height: 1).padding(.vertical, 4)
            count("Geen e-mail of telefoon", noEmailOrPhone)
            count("Telefoon zonder landcode", noCountry)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .abPanel(white: true)
    }

    private func count(_ label: String, _ value: Int) -> some View {
        HStack {
            Text(label).foregroundStyle(ThingsColor.textPrimary)
            Spacer()
            Text("\(value)").foregroundStyle(ThingsColor.textSecondary)
        }
        .font(.werk(size: 14))
    }

    private func run(_ plan: ABSyncPlan) {
        running = true
        Task {
            defer { running = false }
            do {
                try await store.sync(plan)
                AppState.shared.announce("Gesynchroniseerd")
            } catch {
                AppState.shared.announce("Synchroniseren mislukt: \(error.localizedDescription)", seconds: 4)
            }
        }
    }
}

/// Oranje glazen pil met icoon en tekst, onder de lijst zodra er met ⌘-klik twee of meer kaarten gekozen zijn.
private struct MergePill: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Label("Samenvoegen (\(count))", systemImage: "arrow.triangle.merge")
                .font(.werk(size: 14, weight: .semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
        }
        .keyboardShortcut(.return, modifiers: .command)
        .buttonBorderShape(.capsule)
        .help("Samenvoegen (⌘↩)")
        if #available(macOS 26.0, *) {
            button.buttonStyle(.glassProminent).tint(ThingsColor.accent)
        } else {
            button.buttonStyle(.borderedProminent).tint(ThingsColor.accent)
        }
    }
}
