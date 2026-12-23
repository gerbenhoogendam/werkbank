import SwiftUI
import WerkbankCore

/// Contacten op de iPhone: één regel per persoon (kaarten uit alle adresboeken samen), zoeken, en per persoon een blad
/// met adressen en nummers, wat de nieuwste mail toevoegt en de dubbele kaarten per adresboek. Een adres aantikken begint
/// een mail, een nummer belt; de ronde handeling werkt de kaarten bij en voegt dubbele samen. Rechtsboven: alle dubbele
/// kaarten in één keer samenvoegen.
struct ContactenHome: View {
    @State private var contacts = PhoneContacts.shared
    @State private var query = ""
    @State private var open: PhoneContacts.Person?
    @State private var mergeAll = false

    /// Op naam, in de volgorde van het alfabet ernaast: A–Z, dan cijfers, dan de rest.
    private var shown: [PhoneContacts.Person] {
        let words = query.lowercased().split(separator: " ")
        let people = words.isEmpty ? contacts.people
            : contacts.people.filter { person in words.allSatisfy { person.searchText.contains($0) } }
        return people.enumerated()
            .sorted { (ContactIndex.rank(of: $0.element.name), $0.offset) < (ContactIndex.rank(of: $1.element.name), $1.offset) }
            .map(\.element)
    }

    /// Personen met dubbele kaarten in één adresboek die samen kunnen.
    private var doubles: [PhoneContacts.Person] {
        contacts.people.filter { person in
            person.books.contains { $0.cards.count > 1 }
                && !contacts.plan(person, card: nil, books: Set(person.cards.map(\.container))).remove.isEmpty
        }
    }

    var body: some View {
        let shown = self.shown
        let doubles = self.doubles
        VStack(alignment: .leading, spacing: 12) {
            PhHeader(eyebrow: shown.count == 1 ? "1 contact" : "\(shown.count) contacten", title: "Contacten") {
                if !doubles.isEmpty {
                    Button { mergeAll = true } label: {
                        Image(systemName: "arrow.triangle.merge")
                            .overlay(alignment: .topTrailing) {
                                Text("\(doubles.count)")
                                    .font(Ph.text(11, .semibold)).monospacedDigit()
                                    .foregroundStyle(Ph.onAccent)
                                    .padding(.horizontal, 5)
                                    .frame(minWidth: 18, minHeight: 18)
                                    .background(Capsule().fill(Ph.lime))
                                    .offset(x: 14, y: -14)
                            }
                    }
                    .buttonStyle(PhIconButtonStyle())
                    .accessibilityLabel("\(doubles.count) dubbele contacten samenvoegen")
                }
            }
            search
            if !contacts.allowed {
                Text("Geen toegang tot Contacten")
                    .font(Ph.text(PhSize.body)).foregroundStyle(Ph.ink2)
                    .padding(.horizontal, PhSize.pad)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { person in
                            Button { open = person } label: { row(person) }
                                .buttonStyle(.plain)
                        }
                    }
                    .phFieldCard()
                    .padding(.horizontal, PhSize.pad)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.immediately)
                .overlay(alignment: .trailing) {
                    if query.isEmpty, shown.count > 20 {
                        PhContactIndex(first: firstPerson(per: shown)) { proxy.scrollTo($0, anchor: .top) }
                    }
                }
            }
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .phScreen()
        .task { await contacts.load() }
        .phPanel(item: $open) { person in
            ContactDetail(person: person)
        }
        .phPanel(item: Binding(get: { mergeAll ? MergeAllStart() : nil }, set: { if $0 == nil { mergeAll = false } })) { _ in
            MergeAllSheet(people: doubles)
        }
    }

    /// Per letter de eerste persoon (om naartoe te springen).
    private func firstPerson(per people: [PhoneContacts.Person]) -> [String: String] {
        var first: [String: String] = [:]
        for person in people where first[ContactIndex.letter(for: person.name)] == nil {
            first[ContactIndex.letter(for: person.name)] = person.id
        }
        return first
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

    private func row(_ person: PhoneContacts.Person) -> some View {
        let card = person.shown
        let detail = card.fullName.isEmpty ? nil : (card.organization.isEmpty ? nil : card.organization)
        return HStack(spacing: 12) {
            PhAvatar(name: person.name, size: 34, address: card.emails.first?.value ?? "")
            VStack(alignment: .leading, spacing: 1) {
                Text(person.name).font(Ph.text(PhSize.body, .medium)).foregroundStyle(Ph.ink).lineLimit(1)
                if let line = detail ?? card.emails.first?.value ?? card.phones.first?.value {
                    Text(line).font(Ph.text(PhSize.caption)).foregroundStyle(Ph.ink2).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
        .phRowLine()
    }
}

private struct MergeAllStart: Identifiable { var id: Int { 0 } }

/// Het alfabet rechts langs de lijst (in de rand van 16): tikken of langs schuiven springt naar die letter; een letter
/// zonder contacten springt naar de eerstvolgende die er wel is.
private struct PhContactIndex: View {
    /// Letter → id van de eerste persoon.
    let first: [String: String]
    let jump: (String) -> Void
    @State private var current: String?

    private let step: CGFloat = 15

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ContactIndex.letters, id: \.self) { letter in
                Text(letter)
                    .font(Ph.text(11, .semibold))
                    .foregroundStyle(letter == current ? Ph.lime : (first[letter] == nil ? Ph.ink3 : Ph.ink2))
                    .frame(width: PhSize.pad, height: step)
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                let index = min(max(Int(value.location.y / step), 0), ContactIndex.letters.count - 1)
                let letters = ContactIndex.letters
                guard let target = (letters[index...] + letters[..<index].reversed()).first(where: { first[$0] != nil }),
                      target != current, let id = first[target] else { return }
                current = target
                jump(id)
            }
            .onEnded { _ in current = nil })
        .sensoryFeedback(.selection, trigger: current) { _, new in new != nil }
        .accessibilityElement()
        .accessibilityLabel("Alfabet")
    }
}

/// Een persoon: adressen en nummers, wat de nieuwste mail toevoegt, en per adresboek de kaarten (met een vinkje: daar
/// bijwerken en samenvoegen).
struct ContactDetail: View {
    let person: PhoneContacts.Person
    @State private var contacts = PhoneContacts.shared
    @Environment(\.phClose) private var phClose
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var compose: PhoneComposeRequest?
    @State private var mailCard: ABContact?
    @State private var books: Set<String> = []
    @State private var saving = false

    private var additions: [String] { mailCard.map { PhoneContacts.additions($0, to: person.shown) } ?? [] }
    private var plan: (update: [ABContact], remove: [ABContact]) { contacts.plan(person, card: mailCard, books: books) }

    var body: some View {
        let card = person.shown
        let plan = self.plan
        let removals = PhoneContacts.removals(plan.update, from: person.cards)
        VStack(spacing: 0) {
            PhSheetTitle(title: person.name, detail: card.organization.isEmpty ? nil : card.organization)
            PhSheetBody {
                VStack(spacing: PhSize.rowGap) {
                    if !card.emails.isEmpty || !card.phones.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(card.emails, id: \.value) { email in
                                line(email.value, symbol: "envelope") {
                                    compose = PhoneComposeRequest(mode: .new, to: email.value)
                                }
                            }
                            ForEach(card.phones, id: \.value) { phone in
                                line(phone.value, symbol: "phone") {
                                    let digits = phone.value.filter { $0.isNumber || $0 == "+" }
                                    if let url = URL(string: "tel:\(digits)") { openURL(url) }
                                }
                            }
                        }
                        .phFieldCard()
                    }
                    if !additions.isEmpty {
                        section("Uit mail") {
                            ForEach(additions, id: \.self) { text in
                                HStack(spacing: 10) {
                                    Image(systemName: "plus").font(.system(size: 12, weight: .bold)).foregroundStyle(Ph.lime)
                                    Text(text).font(Ph.text(PhSize.body)).foregroundStyle(Ph.ink).lineLimit(2)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 20)
                                .frame(minHeight: PhSize.row)
                                .phRowLine()
                            }
                        }
                    }
                    if !removals.isEmpty {
                        section("Gaat weg") {
                            ForEach(removals, id: \.self) { text in
                                HStack(spacing: 10) {
                                    Image(systemName: "minus").font(.system(size: 12, weight: .bold)).foregroundStyle(Ph.ink3)
                                    Text(text).font(Ph.text(PhSize.body)).foregroundStyle(Ph.ink3)
                                        .strikethrough().lineLimit(1).truncationMode(.middle)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 20)
                                .frame(minHeight: PhSize.row)
                                .phRowLine()
                            }
                        }
                    }
                    if !additions.isEmpty || !removals.isEmpty || person.cards.count > 1 {
                        section("Adresboeken") {
                            ForEach(person.books, id: \.id) { book in
                                Button { toggle(book.id) } label: {
                                    HStack(spacing: 12) {
                                        Text(contacts.bookNames[book.id] ?? "Contacten")
                                            .font(Ph.text(PhSize.body)).foregroundStyle(Ph.ink).lineLimit(1)
                                        if book.cards.count > 1 {
                                            Text("\(book.cards.count) kaarten")
                                                .font(Ph.text(PhSize.caption)).foregroundStyle(Ph.ink2)
                                        }
                                        Spacer(minLength: 8)
                                        PhCheck(isOn: books.contains(book.id), size: 26)
                                    }
                                    .padding(.horizontal, 20)
                                    .frame(minHeight: PhSize.row)
                                    .contentShape(Rectangle())
                                    .phRowLine()
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(books.contains(book.id) ? .isSelected : [])
                            }
                        }
                    }
                }
                .padding(.horizontal, PhSize.pad)
                .padding(.bottom, 16)
            }
            PhSheetBar(actionIcon: "checkmark", actionLabel: "Bijwerken",
                       enabled: !saving && !(plan.update.isEmpty && plan.remove.isEmpty),
                       close: { close() }, action: { save(plan) })
        }
        .phSheetFrame()
        .task {
            books = Set(person.cards.map(\.container))
            guard let email = person.shown.emails.first?.value else { return }
            mailCard = await contacts.mailCard(for: email)
        }
        .phFlipCover(item: $compose) { request in
            PhoneComposeView(request: request)
        }
    }

    private func close() { if let phClose { phClose() } else { dismiss() } }

    private func toggle(_ book: String) {
        if books.contains(book) { books.remove(book) } else { books.insert(book) }
    }

    private func save(_ plan: (update: [ABContact], remove: [ABContact])) {
        saving = true
        Task {
            let done = await contacts.apply(update: plan.update, remove: plan.remove)
            saving = false
            guard done else { return }
            AppState.shared.announce(plan.remove.isEmpty ? "Bijgewerkt" : "Bijgewerkt en samengevoegd")
            close()
        }
    }

    private func section(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PhFieldLabel(text: title).padding(.leading, 20)
            VStack(spacing: 0, content: rows).phFieldCard()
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

/// Alle personen met dubbele kaarten in één adresboek; aangevinkte worden per adresboek tot één kaart.
private struct MergeAllSheet: View {
    let people: [PhoneContacts.Person]
    @State private var contacts = PhoneContacts.shared
    @Environment(\.phClose) private var phClose
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<String> = []
    @State private var saving = false

    var body: some View {
        VStack(spacing: 0) {
            PhSheetTitle(title: "Samenvoegen", detail: "\(chosen.count) van \(people.count)")
            PhSheetBody {
                VStack(spacing: 0) {
                    ForEach(people) { person in
                        Button { toggle(person.id) } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(person.name).font(Ph.text(PhSize.body, .medium)).foregroundStyle(Ph.ink).lineLimit(1)
                                    Text(summary(person)).font(Ph.text(PhSize.caption)).foregroundStyle(Ph.ink2).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                PhCheck(isOn: chosen.contains(person.id), size: 26)
                            }
                            .padding(.horizontal, 20)
                            .frame(minHeight: 58)
                            .contentShape(Rectangle())
                            .phRowLine()
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosen.contains(person.id) ? .isSelected : [])
                    }
                }
                .phFieldCard()
                .padding(.horizontal, PhSize.pad)
                .padding(.bottom, 16)
            }
            PhSheetBar(actionIcon: "arrow.triangle.merge", actionLabel: "Samenvoegen", enabled: !saving && !chosen.isEmpty,
                       close: { close() }, action: save)
        }
        .phSheetFrame()
        .onAppear { chosen = Set(people.map(\.id)) }
    }

    /// "3 kaarten in iCloud worden 1".
    private func summary(_ person: PhoneContacts.Person) -> String {
        person.books.filter { $0.cards.count > 1 }
            .map { "\($0.cards.count) kaarten in \(contacts.bookNames[$0.id] ?? "Contacten") worden 1" }
            .joined(separator: ", ")
    }

    private func toggle(_ id: String) {
        if chosen.contains(id) { chosen.remove(id) } else { chosen.insert(id) }
    }

    private func close() { if let phClose { phClose() } else { dismiss() } }

    private func save() {
        saving = true
        var update: [ABContact] = []
        var remove: [ABContact] = []
        for person in people where chosen.contains(person.id) {
            let plan = contacts.plan(person, card: nil, books: Set(person.cards.map(\.container)))
            update += plan.update
            remove += plan.remove
        }
        let count = chosen.count
        Task {
            let done = await contacts.apply(update: update, remove: remove)
            saving = false
            guard done else { return }
            AppState.shared.announce(count == 1 ? "1 contact samengevoegd" : "\(count) contacten samengevoegd")
            close()
        }
    }
}
