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
    /// Het adresboek links (nil: alles).
    var book: String?
}

// MARK: - Venster (⌘4)

struct AddressBookWindow: View {
    @Bindable private var nav = AddressBookNavigation.shared
    private let store = AddressBookStore.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                GlassTabs(options: AddressBookNavigation.Tab.allCases.map { ($0, title($0)) }, selection: $nav.tab)
                Spacer()
                if store.isLoading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Group {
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            if ThemeStore.shared.look == .glas {
                WindowGradientView(gradient: WindowGradient.current)
            } else {
                ThingsColor.window
            }
        }
        .onAppear {
            // Testmodus: `-adresboekTab Synchroniseren` opent op dat tabblad.
            if TestMode.isOn, let tab = UserDefaults.standard.string(forKey: "adresboekTab").flatMap(AddressBookNavigation.Tab.init) {
                nav.tab = tab
            }
            store.loadIfNeeded()
            MailActivityStore.shared.loadIfNeeded()
        }
    }

    private func title(_ tab: AddressBookNavigation.Tab) -> String {
        tab == .suggestions && SuggestionsCount.value > 0 ? "Suggesties \(SuggestionsCount.value)" : tab.rawValue
    }
}

private struct NoContactsAccess: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("Geen toegang tot Contacten")
                .font(.werk(size: 15, weight: .semibold))
                .foregroundStyle(ThingsColor.textPrimary)
            Button("Systeeminstellingen") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts")!)
            }
        }
    }
}

/// Een kaart van glas zoals de panelen van de werkbank.
private struct ABCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .background(ThingsColor.backgroundContent.opacity(ThemeStore.shared.look == .glas ? 0.72 : 1),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct ABFieldLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.werk(size: 11.5, weight: .semibold))
            .foregroundStyle(Color.fieldLabel)
    }
}

// MARK: - Contacten

private struct ContactsTab: View {
    @Bindable private var nav = AddressBookNavigation.shared
    private let store = AddressBookStore.shared
    @State private var search = ""

    private var shown: [ABContact] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return store.contacts
            .filter { nav.book == nil || $0.container == nav.book }
            .filter { query.isEmpty || matches($0, query) }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    private func matches(_ contact: ABContact, _ query: String) -> Bool {
        ([contact.displayName, contact.organization] + contact.emails.map(\.value) + contact.phones.map(\.value))
            .contains { $0.lowercased().contains(query) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ABCard { BookList() }
                .frame(width: 220)
            ABCard {
                VStack(spacing: 0) {
                    SearchRow(text: $search)
                    List(shown, selection: $nav.selectedID) { contact in
                        ABContactRow(contact: contact).tag(contact.id)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(width: 320)
            ABCard {
                if let id = nav.selectedID, let contact = store.contacts.first(where: { $0.id == id }) {
                    ContactDetail(contact: contact)
                } else {
                    Color.clear
                }
            }
        }
        .padding([.horizontal, .bottom], 16)
    }
}

private struct BookList: View {
    @Bindable private var nav = AddressBookNavigation.shared
    private let store = AddressBookStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            row(nil, name: "Alles", count: store.contacts.count)
            ForEach(store.books) { book in
                row(book.id, name: book.name, count: book.count)
                    .contextMenu {
                        Button("Nieuwe contacten hierin") { store.defaultBook = book.id }
                    }
            }
            Spacer()
        }
        .padding(10)
    }

    private func row(_ id: String?, name: String, count: Int) -> some View {
        Button { nav.book = id } label: {
            HStack(spacing: 8) {
                Image(systemName: id == nil ? "person.2" : (store.book(id!)?.isICloud == true ? "icloud" : "person.crop.square"))
                    .frame(width: 18)
                Text(name).lineLimit(1)
                if id != nil && id == store.defaultBook {
                    Image(systemName: "star.fill").font(.werk(size: 9)).foregroundStyle(ThingsColor.accent)
                }
                Spacer()
                Text("\(count)").foregroundStyle(ThingsColor.textTertiary)
            }
            .font(.werk(size: 13))
            .foregroundStyle(ThingsColor.textPrimary)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(nav.book == id ? ThingsColor.selection : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct SearchRow: View {
    @Binding var text: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(ThingsColor.textTertiary)
            TextField("", text: $text).textFieldStyle(.plain)
        }
        .font(.werk(size: 13))
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(ThingsColor.textPrimary.opacity(0.06), in: Capsule())
        .padding(10)
    }
}

private struct ABContactRow: View {
    let contact: ABContact
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(contact.displayName)
                .font(.werk(size: 13, weight: .medium))
                .foregroundStyle(ThingsColor.textPrimary)
            let detail = contact.organization.isEmpty || contact.fullName.isEmpty
                ? (contact.emails.first?.value ?? "") : contact.organization
            if !detail.isEmpty {
                Text(detail).font(.werk(size: 11.5)).foregroundStyle(ThingsColor.textSecondary)
            }
        }
        .lineLimit(1)
    }
}

private struct ContactDetail: View {
    let contact: ABContact
    private let store = AddressBookStore.shared

    /// In welke adresboeken dezelfde persoon staat.
    private var books: [String] {
        let same = store.contacts.filter { $0.id == contact.id || ABMatch.samePerson($0, contact) }
        return Array(Set(same.compactMap { store.book($0.container)?.name })).sorted()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(contact.displayName)
                        .font(.werk(size: 20, weight: .semibold))
                        .foregroundStyle(ThingsColor.textPrimary)
                    let role = [contact.jobTitle, contact.fullName.isEmpty ? "" : contact.organization]
                        .filter { !$0.isEmpty }.joined(separator: " · ")
                    if !role.isEmpty {
                        Text(role).font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary)
                    }
                }
                ForEach(Array(contact.emails.enumerated()), id: \.offset) { field($0.element.label, $0.element.value) }
                ForEach(Array(contact.phones.enumerated()), id: \.offset) { field($0.element.label, $0.element.value) }
                ForEach(Array(contact.urls.enumerated()), id: \.offset) { item in
                    field(item.element.label, item.element.value,
                          warn: ABOutlook.isOutlookLink(item.element.value))
                }
                ForEach(Array(contact.addresses.enumerated()), id: \.offset) { field($0.element.label, $0.element.oneLine) }
                if !contact.note.isEmpty { field("notitie", contact.note) }
                field("staat in", books.joined(separator: ", "))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
    }

    private func field(_ label: String, _ value: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ABFieldLabel(text: label.isEmpty ? "–" : CNLabeledValue<NSString>.localizedString(forLabel: label))
            Text(value)
                .font(.werk(size: 13))
                .foregroundStyle(warn ? ThingsColor.textTertiary : ThingsColor.textPrimary)
                .strikethrough(warn)
                .textSelection(.enabled)
        }
    }
}

// MARK: - Suggesties

private struct SuggestionsTab: View {
    private let store = AddressBookStore.shared
    @AppStorage("addressBook.suggestionDays") private var days = 30
    @State private var busy = Set<String>()
    @State private var addingAll = false

    static func suggestions(days: Int) -> [ABSuggestion] {
        let activity = MailActivityStore.shared
        return ABSuggestions.build(records: activity.records, names: activity.names,
                                   own: GmailSession.shared.ownAddresses, known: AddressBookStore.shared.knownEmails,
                                   days: days, now: Date())
    }

    var body: some View {
        let list = Self.suggestions(days: days)
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                GlassTabs(options: [(30, "30 d"), (60, "60 d"), (90, "90 d")], selection: $days, size: .sm)
                Text("Toevoegen aan \(store.defaultBook.flatMap { store.book($0)?.name } ?? "–")")
                    .font(.werk(size: 12.5))
                    .foregroundStyle(ThingsColor.textSecondary)
                Spacer()
                Button(addingAll ? "Bezig…" : "Alle \(list.count) toevoegen") { addAll(list) }
                    .buttonStyle(SheetButtonStyle(kind: .primary))
                    .disabled(list.isEmpty || addingAll)
            }
            ABCard {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(list) { suggestion in
                            SuggestionRow(suggestion: suggestion, busy: busy.contains(suggestion.address)) {
                                Task { await add(suggestion) }
                            }
                            Divider().opacity(0.4)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .padding([.horizontal, .bottom], 16)
    }

    private func add(_ suggestion: ABSuggestion) async {
        busy.insert(suggestion.address)
        defer { busy.remove(suggestion.address) }
        do {
            try await store.apply([await Self.change(for: suggestion)].compactMap { $0 })
        } catch {
            AppState.shared.announce("Toevoegen mislukt: \(error.localizedDescription)", seconds: 4)
        }
    }

    private func addAll(_ list: [ABSuggestion]) {
        addingAll = true
        Task {
            defer { addingAll = false }
            var changes: [AddressBookStore.Change] = []
            for suggestion in list { if let change = await Self.change(for: suggestion) { changes.append(change) } }
            do {
                try await store.apply(changes)
                AppState.shared.announce("\(changes.count) contacten toegevoegd")
            } catch {
                AppState.shared.announce("Toevoegen mislukt: \(error.localizedDescription)", seconds: 4)
            }
        }
    }

    /// Nieuw in het standaardadresboek, of samenvoegen met wie het al is (zelfde naam).
    static func change(for suggestion: ABSuggestion) async -> AddressBookStore.Change? {
        let store = AddressBookStore.shared
        guard let card = await store.mailCard(for: suggestion.address, name: suggestion.name) else { return nil }
        if let existing = store.match(card) {
            return .update(ABMerge.merge(existing, with: card))
        }
        guard let book = store.defaultBook else { return nil }
        var new = card
        new.container = book
        return .create(new)
    }
}

private struct SuggestionRow: View {
    let suggestion: ABSuggestion
    let busy: Bool
    let add: () -> Void
    @State private var card: ABContact?

    private var existing: ABContact? { card.flatMap { AddressBookStore.shared.match($0) } }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(card?.fullName.isEmpty == false ? card!.fullName : (suggestion.name ?? suggestion.address))
                    .font(.werk(size: 13.5, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                Text([suggestion.address, card?.organization ?? "", card?.phones.first?.value ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.werk(size: 12))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            .lineLimit(1)
            Spacer()
            Text("\(suggestion.sent)× gemaild")
                .font(.werk(size: 12))
                .foregroundStyle(ThingsColor.textTertiary)
            // Hoe compleet (uit de handtekening van de nieuwste mail).
            Capsule().fill(ThingsColor.textPrimary.opacity(0.08))
                .frame(width: 60, height: 5)
                .overlay(alignment: .leading) {
                    Capsule().fill(ThingsColor.accent).frame(width: 60 * Double(card?.filledFields ?? 0) / 7)
                }
            Text(existing == nil ? "Nieuw" : "Samenvoegen")
                .font(.werk(size: 11, weight: .semibold))
                .foregroundStyle(existing == nil ? ThingsColor.textSecondary : ThingsColor.accent)
                .frame(width: 86, alignment: .trailing)
            Button(action: add) {
                Image(systemName: busy ? "hourglass" : (existing == nil ? "plus" : "arrow.triangle.merge"))
                    .frame(width: 16, height: 16)
            }
            .disabled(busy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .task(id: suggestion.address) {
            card = await AddressBookStore.shared.mailCard(for: suggestion.address, name: suggestion.name)
        }
    }
}

// MARK: - Uit mail bijwerken

private struct UpdateFromMailTab: View {
    private let store = AddressBookStore.shared
    @AppStorage("addressBook.updateDays") private var days = 30
    @AppStorage("addressBook.updateSenders") private var senders = true
    @AppStorage("addressBook.updateRecipients") private var recipients = true
    @State private var position = 0
    @State private var batch: [Proposal] = []
    @State private var loading = false
    @State private var applied = 0

    static let batchSize = 10

    struct Proposal: Identifiable {
        let address: String
        let existing: ABContact?
        let result: ABContact
        let changes: [(field: String, now: String, new: String)]
        var on = true
        var id: String { address }
    }

    /// Iedereen uit de gekozen mail in de periode, meeste mails eerst.
    private var candidates: [String] {
        let activity = MailActivityStore.shared
        let own = GmailSession.shared.ownAddresses
        let since = Date().addingTimeInterval(-Double(days) * 86_400)
        var counts: [String: Int] = [:]
        for record in activity.records where record.date >= since {
            let others = record.addresses.filter { !own.contains($0) }
            let people = record.isSent ? (recipients ? others : []) : (senders ? Array(others.prefix(1)) : [])
            for address in people where address.contains("@") && !ABSuggestions.isAutomatic(address) {
                counts[address, default: 0] += 1
            }
        }
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    var body: some View {
        let all = candidates
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                GlassTabs(options: [(30, "30 d"), (60, "60 d"), (90, "90 d")], selection: $days, size: .sm)
                Toggle("Afzenders", isOn: $senders)
                Toggle("Ontvangers en cc", isOn: $recipients)
                Spacer()
                Text("\(min(position, all.count)) van \(all.count) · \(applied) bijgewerkt")
                    .font(.werk(size: 12.5))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            .font(.werk(size: 13))
            ABCard {
                ScrollView {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        GridRow {
                            Color.clear.frame(width: 22, height: 1)
                            ABFieldLabel(text: "Contact")
                            ABFieldLabel(text: "Veld")
                            ABFieldLabel(text: "Nu")
                            ABFieldLabel(text: "Uit mail")
                        }
                        ForEach($batch) { $proposal in
                            ForEach(Array(proposal.changes.enumerated()), id: \.offset) { index, change in
                                GridRow {
                                    if index == 0 {
                                        GlassCheckbox(isOn: $proposal.on, box: 18, circle: true)
                                        Text(proposal.result.displayName).font(.werk(size: 13, weight: .semibold))
                                    } else {
                                        Color.clear.frame(width: 18, height: 1)
                                        Color.clear.frame(height: 1)
                                    }
                                    Text(change.field).foregroundStyle(ThingsColor.textSecondary)
                                    Text(change.now).foregroundStyle(ThingsColor.textTertiary)
                                    Text(change.new).foregroundStyle(ThingsColor.textPrimary)
                                }
                                .font(.werk(size: 13))
                                .lineLimit(1)
                            }
                            Divider().gridCellUnsizedAxes(.horizontal).opacity(0.4)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .overlay { if loading { ProgressView() } }
            }
            HStack {
                Spacer()
                Button("Batch overslaan") { Task { await next(all) } }
                    .disabled(loading || position >= all.count)
                Button("\(batch.filter(\.on).count) bijwerken") { Task { await apply(all) } }
                    .buttonStyle(SheetButtonStyle(kind: .primary))
                    .disabled(loading || !batch.contains(where: \.on))
            }
        }
        .padding([.horizontal, .bottom], 16)
        .task(id: "\(days)-\(senders)-\(recipients)") {
            position = 0
            batch = []
            await next(candidates)
        }
    }

    /// De volgende tien met iets nieuws (wie niets nieuws heeft wordt overgeslagen).
    private func next(_ all: [String]) async {
        loading = true
        defer { loading = false }
        var found: [Proposal] = []
        while found.count < Self.batchSize, position < all.count {
            let address = all[position]
            position += 1
            guard let card = await store.mailCard(for: address, name: MailActivityStore.shared.names[address]) else { continue }
            let existing = store.match(card)
            var result = existing.map { ABMerge.merge($0, with: card) } ?? card
            if existing == nil { result.container = store.defaultBook ?? "" }
            if !store.notesAvailable { result.note = existing?.note ?? "" }
            let changes = Self.changes(from: existing, to: result)
            if !changes.isEmpty { found.append(Proposal(address: address, existing: existing, result: result, changes: changes)) }
        }
        batch = found
    }

    private func apply(_ all: [String]) async {
        let changes: [AddressBookStore.Change] = batch.filter(\.on).map { $0.existing == nil ? .create($0.result) : .update($0.result) }
        do {
            try await store.apply(changes)
            applied += changes.count
            await next(all)
        } catch {
            AppState.shared.announce("Bijwerken mislukt: \(error.localizedDescription)", seconds: 4)
        }
    }

    static func changes(from old: ABContact?, to new: ABContact) -> [(field: String, now: String, new: String)] {
        guard let old else { return [("Nieuw", "", [new.organization, new.emails.first?.value ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))] }
        var result: [(String, String, String)] = []
        for (label, path) in [("Voornaam", \ABContact.givenName), ("Achternaam", \.familyName), ("Bedrijf", \.organization),
                              ("Functie", \.jobTitle), ("Notitie", \.note)] where old[keyPath: path] != new[keyPath: path] {
            result.append((label, old[keyPath: path], new[keyPath: path]))
        }
        func added(_ label: String, _ a: [String], _ b: [String]) {
            for value in b.dropFirst(a.count) { result.append((label, "", value)) }
        }
        added("E-mail", old.emails.map(\.value), new.emails.map(\.value))
        added("Telefoon", old.phones.map(\.value), new.phones.map(\.value))
        added("Website", old.urls.map(\.value), new.urls.map(\.value))
        added("Adres", old.addresses.map(\.oneLine), new.addresses.map(\.oneLine))
        if new.urls.count < old.urls.count { result.append(("Outlook-link", "weg", "")) }
        return result
    }
}

// MARK: - Synchroniseren

private struct SyncTab: View {
    private let store = AddressBookStore.shared
    @AppStorage("addressBook.syncLeft") private var left = ""
    @AppStorage("addressBook.syncRight") private var right = ""
    @State private var running = false

    private var plan: ABSyncPlan? {
        guard !left.isEmpty, !right.isEmpty, left != right else { return nil }
        return ABSyncPlan.make(left: store.contacts.filter { $0.container == left },
                               right: store.contacts.filter { $0.container == right },
                               leftContainer: left, rightContainer: right, notesWritable: store.notesAvailable)
    }

    private var outlook: (links: Int, contacts: [ABContact]) {
        var links = 0
        var touched: [ABContact] = []
        for contact in store.contacts {
            let (clean, removed) = ABOutlook.stripped(contact)
            if removed > 0 { links += removed; touched.append(clean) }
        }
        return (links, touched)
    }

    var body: some View {
        let plan = plan
        let outlook = outlook
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    side(book: $left, side: plan?.left)
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.werk(size: 18, weight: .semibold))
                        .foregroundStyle(ThingsColor.textSecondary)
                        .padding(.top, 40)
                    side(book: $right, side: plan?.right)
                }
                if let plan {
                    HStack {
                        if plan.skipped > 0 {
                            Text("\(plan.skipped) met twijfel niet samengevoegd: de notitie is voor Zwoegbank niet beschikbaar")
                                .font(.werk(size: 12.5))
                                .foregroundStyle(ThingsColor.textSecondary)
                        }
                        Spacer()
                        Button(running ? "Bezig…" : "Synchroniseren") { run(plan) }
                            .buttonStyle(SheetButtonStyle(kind: .primary))
                            .disabled(plan.isEmpty || running)
                    }
                    if !plan.doubts.isEmpty {
                        ABCard {
                            VStack(alignment: .leading, spacing: 6) {
                                ABFieldLabel(text: "Twijfel, naar de notitie")
                                ForEach(Array(plan.doubts.enumerated()), id: \.offset) { _, doubt in
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(doubt.name).font(.werk(size: 13, weight: .semibold)).frame(width: 180, alignment: .leading)
                                        Text(doubt.lines.joined(separator: " · ")).font(.werk(size: 13))
                                            .foregroundStyle(ThingsColor.textSecondary)
                                    }
                                    .lineLimit(1)
                                }
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                ABCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            ABFieldLabel(text: "Outlook-links")
                            Text("\(outlook.links) links in \(outlook.contacts.count) contacten")
                                .font(.werk(size: 13))
                                .foregroundStyle(ThingsColor.textPrimary)
                        }
                        Spacer()
                        Button("Links weghalen") {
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
                    }
                    .padding(16)
                }
            }
            .padding([.horizontal, .bottom], 16)
        }
        .onChange(of: store.books.map(\.id), initial: true) {
            if !store.books.contains(where: { $0.id == left }) { left = "" }
            if !store.books.contains(where: { $0.id == right }) { right = "" }
            if left.isEmpty { left = store.books.first(where: \.isICloud)?.id ?? store.books.first?.id ?? "" }
            if right.isEmpty { right = store.books.first(where: { $0.id != left })?.id ?? "" }
        }
    }

    private func side(book: Binding<String>, side: ABSyncPlan.Side?) -> some View {
        ABCard {
            VStack(alignment: .leading, spacing: 10) {
                Picker("", selection: book) {
                    ForEach(store.books) { Text("\($0.name) (\($0.count))").tag($0.id) }
                }
                .labelsHidden()
                if let side {
                    stat("Nieuw", side.create.count)
                    stat("Aangevuld", side.update.count)
                    stat("Dubbel, samengevoegd", side.remove.count)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func stat(_ label: String, _ value: Int) -> some View {
        HStack {
            Text(label).foregroundStyle(ThingsColor.textSecondary)
            Spacer()
            Text("\(value)").foregroundStyle(ThingsColor.textPrimary).monospacedDigit()
        }
        .font(.werk(size: 13))
    }

    private func run(_ plan: ABSyncPlan) {
        running = true
        Task {
            defer { running = false }
            let changes: [AddressBookStore.Change] = [plan.left, plan.right].flatMap { side in
                side.create.map { .create($0) } + side.update.map { .update($0) } + side.remove.map { .remove($0) }
            }
            do {
                try await store.apply(changes)
                AppState.shared.announce("Gesynchroniseerd")
            } catch {
                AppState.shared.announce("Synchroniseren mislukt: \(error.localizedDescription)", seconds: 4)
            }
        }
    }
}
