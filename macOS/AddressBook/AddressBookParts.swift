import AppKit
import Contacts
import SwiftUI
import WerkbankCore

// Onderdelen van het adresboek (⌘5) en de contactenkolom, naar het ontwerp "Werkbank adresboek".

enum ABLook {
    /// De stip van een adresboek: iCloud blauw, Google groen.
    static func dot(_ book: AddressBookStore.Book?) -> Color {
        switch book?.kind {
        case "iCloud": Color(glassHex: 0x3B82F6)
        case "Google": Color(glassHex: 0x22A06B)
        default: ThingsColor.textTertiary
        }
    }

    /// Alleen letters en cijfers, klein: om te zien of twee waarden echt verschillen.
    static func norm(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }

    static func matches(_ contact: ABContact, _ query: String) -> Bool {
        ([contact.displayName, contact.organization] + contact.emails.map(\.value) + contact.phones.map(\.value))
            .contains { $0.lowercased().contains(query) }
    }

    /// De ene handeling van een scherm.
    static let blue = Color(glassHex: 0x1A7CF9)

    static func initials(_ contact: ABContact) -> String {
        let plain = MailLook.withoutNote
        let words = contact.fullName.isEmpty
            ? plain(contact.displayName).split(separator: " ").prefix(2).map(String.init)
            : [plain(contact.givenName), plain(contact.familyName).split(separator: " ").last.map(String.init) ?? ""]
        return MailLook.firstLetters(words, else: contact.displayName)
    }

    /// Waarop de lijst sorteert en de letter erboven: de achternaam (met tussenvoegsel), anders de naam.
    static func sortKey(_ contact: ABContact) -> String {
        contact.familyName.isEmpty ? contact.displayName : contact.familyName
    }

    static func letter(_ contact: ABContact) -> String {
        let first = sortKey(contact).folding(options: .diacriticInsensitive, locale: nil).uppercased().first
        return first.map { $0.isLetter ? String($0) : "#" } ?? "#"
    }

    /// "Vandaag 10:09", "gisteren", "12 dec".
    static func when(_ date: Date, time: Bool = true) -> String {
        let calendar = Calendar.current
        let clock = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        if calendar.isDateInToday(date) { return time ? "Vandaag \(clock)" : "vandaag" }
        if calendar.isDateInYesterday(date) { return "gisteren" }
        return date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "nl_NL")))
    }

    /// Het label zoals Contacten het toont ("werk", "mobiel").
    static func label(_ raw: String) -> String {
        raw.isEmpty ? "" : CNLabeledValue<NSString>.localizedString(forLabel: raw).lowercased()
    }

    static func phoneTitle(_ raw: String) -> String {
        let label = label(raw)
        if label.contains("mobiel") || label.contains("iphone") || label.contains("mobile") { return "Mobiel" }
        return label.isEmpty ? "Telefoon" : "Telefoon · \(label)"
    }

    static func titled(_ base: String, _ raw: String) -> String {
        let label = label(raw)
        return label.isEmpty ? base : "\(base) · \(label)"
    }
}

/// Het glas van het ontwerp (wit op 72 %, lichte rand, zachte schaduw) achter knoppen, velden en keuzes.
struct ABGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let dark = scheme == .dark
        content
            .background {
                shape.fill(Color.white.opacity(dark ? 0.08 : 0.72))
                    .overlay(shape.strokeBorder(Color.white.opacity(dark ? 0.12 : 0.9), lineWidth: 1))
                    .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
                    .shadow(color: .black.opacity(0.06), radius: 7, y: 4)
            }
    }
}

extension View {
    func abGlass<S: InsettableShape>(_ shape: S) -> some View { modifier(ABGlass(shape: shape)) }
    func abGlassCapsule() -> some View { abGlass(Capsule()) }

    /// Een grijs vlak (#ECECEE) of een witte kaart, met de ronding van het ontwerp.
    func abPanel(white: Bool = false, radius: CGFloat = 22) -> some View {
        // De schaduw op de vorm, niet op de inhoud: anders telt elke scrollstap een vervaging over het hele paneel.
        background {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            if white {
                shape.fill(ThingsColor.cardBackground).shadow(color: .black.opacity(0.05), radius: 10, y: 4)
            } else {
                shape.fill(ThingsColor.backgroundContent)
            }
        }
    }
}

struct ABLabel: View {
    let text: String
    var size: CGFloat = 12
    init(_ text: String, size: CGFloat = 12) {
        self.text = text
        self.size = size
    }
    var body: some View {
        Text(text).font(.werk(size: size, weight: .semibold)).foregroundStyle(Color.fieldLabel)
    }
}

struct ABDot: View {
    let color: Color
    var size: CGFloat = 8
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

struct ABAvatar: View {
    let contact: ABContact
    var size: CGFloat = 38
    var fill: Color = ThingsColor.cardBackground
    @State private var logo: NSImage?

    /// Het eerste adres met een eigen domein: daar zoekt `SenderLogoService` het logo bij (freemail en standaard-
    /// favicons zoals WordPress leveren niets op). Zelfde sleutel als `SenderAvatar`, dus één cache met de maillijst.
    private var address: String {
        contact.emails.first { !ClientNaming.freemailDomains.contains(String($0.value.split(separator: "@").last ?? "").lowercased()) }?
            .value ?? ""
    }
    private var key: String { "sender:" + address }

    var body: some View {
        ZStack {
            if let logo = logo ?? (address.isEmpty ? nil : DecodedLogos.image(for: key)) {
                Circle().fill(Color.white)
                Image(nsImage: logo)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(size * 0.16)
            } else {
                Text(ABLook.initials(contact))
                    .font(.werk(size: size * (size > 60 ? 0.33 : 0.34), weight: .semibold))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .frame(width: size, height: size)
                    .background(fill, in: Circle())
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: address) {
            guard !address.isEmpty else { logo = nil; return }
            if let cached = DecodedLogos.image(for: key) { logo = cached; return }
            logo = nil
            guard let data = await SenderLogoService.shared.logo(forAddress: address) else { return }
            logo = DecodedLogos.image(from: data, for: key)
        }
    }
}

/// Rond glas met een icoon.
struct ABRoundButton: View {
    let systemImage: String
    var size: CGFloat = 38
    var color: Color = ThingsColor.textPrimary
    var help: String = ""
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.werk(size: size * 0.38, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: size, height: size)
                .abGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Een glazen capsule met tekst; `on` oranje gevuld.
struct ABChip<Leading: View>: View {
    let title: String
    var on = false
    var size: CGFloat = 13
    var padding: CGFloat = 13
    var height: CGFloat = 31
    @ViewBuilder var leading: Leading
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                leading
                Text(title)
            }
            .font(.werk(size: size, weight: .semibold))
            .foregroundStyle(on ? Color.white : ThingsColor.textPrimary)
            .padding(.horizontal, padding)
            .frame(height: height)
            .background { if on { Capsule().fill(ThingsColor.accent) } }
            .abGlass(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

extension ABChip where Leading == EmptyView {
    init(title: String, on: Bool = false, size: CGFloat = 13, padding: CGFloat = 13, height: CGFloat = 31,
         action: @escaping () -> Void) {
        self.init(title: title, on: on, size: size, padding: padding, height: height, leading: { EmptyView() },
                  action: action)
    }
}

/// De blauwe handeling.
struct ABPrimaryButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.werk(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 19)
                .frame(height: 38)
                .background(ABLook.blue.opacity(enabled ? 1 : 0.45), in: Capsule())
                .shadow(color: ABLook.blue.opacity(enabled ? 0.3 : 0), radius: 7, y: 4)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Een glazen capsule met tekst (Bewerken, Batch overslaan, Links weghalen).
struct ABGlassButton: View {
    let title: String
    var leading: String?
    var fullWidth = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let leading {
                    Image(systemName: leading).font(.werk(size: 11, weight: .bold)).foregroundStyle(ThingsColor.accent)
                }
                Text(title)
            }
            .font(.werk(size: 13, weight: .semibold))
            .foregroundStyle(ThingsColor.textPrimary.opacity(enabled ? 1 : 0.4))
            .padding(.horizontal, 17)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: 38)
            .abGlass(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Keuze in een glazen capsule; de gekozen oranje. `equal`: alle even breed (30 d, 60 d, 90 d).
struct ABSegment<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var equal = false
    var size: CGFloat = 13
    /// Gekozen lichtblauw in plaats van oranje (filters in een witte kaart).
    var soft = false
    var badge: [Value: Int] = [:]
    var icon: [Value: String] = [:]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Button { selection = option.value } label: {
                    HStack(spacing: 6) {
                        if on, let symbol = icon[option.value] { Image(systemName: symbol).font(.werk(size: size - 1, weight: .semibold)) }
                        Text(option.title)
                        if let count = badge[option.value], count > 0 {
                            Text("\(count)")
                                .font(.werk(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 1)
                                .background(on ? Color.white.opacity(0.25) : ThingsColor.accent, in: Capsule())
                        }
                    }
                    .font(.werk(size: size, weight: .semibold))
                    .foregroundStyle(on && !soft ? Color.white : ThingsColor.textPrimary)
                    .padding(.horizontal, equal ? 0 : 14)
                    .frame(maxWidth: equal ? .infinity : nil)
                    .frame(height: size > 12.5 ? 31 : 28)
                    .background {
                        if on { Capsule().fill(soft ? ThingsColor.selection : ThingsColor.accent) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .abGlass(Capsule())
    }
}

/// Kiezen van een adresboek: een glazen capsule met de stip, de naam en ⌄.
struct ABBookPicker: View {
    @Binding var selection: String?
    var bold = false
    private let store = AddressBookStore.shared

    var body: some View {
        let book = selection.flatMap { store.book($0) }
        Menu {
            ForEach(store.books) { option in
                Button { selection = option.id } label: { Text(ABBookPicker.title(option)) }
            }
        } label: {
            HStack(spacing: 8) {
                ABDot(color: ABLook.dot(book))
                Text(book.map(ABBookPicker.title) ?? "–")
                    .font(.werk(size: 14, weight: bold ? .semibold : .regular))
                    .foregroundStyle(ThingsColor.textPrimary)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.werk(size: 10, weight: .semibold))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .abGlass(Capsule())
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }

    static func title(_ book: AddressBookStore.Book) -> String {
        book.kind == "Overig" ? book.name : "\(book.kind) · \(book.isICloud ? "Contacten" : book.name)"
    }
}

/// Glazen vinkje (oranje als het aan staat).
struct ABCheck: View {
    @Binding var isOn: Bool
    var size: CGFloat = 18
    var body: some View { GlassCheckbox(isOn: $isOn, box: size, circle: false) }
}

/// "Nieuw", "Samenvoegen", "nieuw uit mail".
struct ABBadge: View {
    let text: String
    var blue = false
    var white = false
    var body: some View {
        Text(text)
            .font(.werk(size: 11, weight: .semibold))
            .foregroundStyle(white ? Color.fieldLabel : blue ? Color(glassHex: 0x1A4F9C) : .white)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(white ? ThingsColor.cardBackground : blue ? ThingsColor.selection : ThingsColor.accent, in: Capsule())
    }
}

/// Hoe compleet: zeven streepjes.
struct ABCompleteness: View {
    let filled: Int
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<7, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .fill(index < filled ? ThingsColor.accent : ThingsColor.textPrimary.opacity(0.12))
                    .frame(width: 10, height: 4)
            }
        }
        .accessibilityLabel("\(filled) van 7 velden")
    }
}

// MARK: - Bewerken en nieuw

/// Een contact maken of bewerken (de knoppen + en Bewerken). Alleen de eerste waarde van elk veld; de rest blijft.
struct ContactEditor: View {
    let original: ABContact?
    /// Samenvoegen: deze kaarten gaan weg als `original` (de samengevoegde) bewaard wordt.
    var removing: [ABContact] = []
    let onClose: () -> Void
    @State private var card = ContactCard()
    @State private var book: String?
    @State private var saving = false
    private let store = AddressBookStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(original == nil ? "Nieuw contact" : removing.isEmpty ? "Bewerken" : "Samenvoegen")
                    .font(.werk(size: 22, weight: .bold))
                    .tracking(-0.6)
                Spacer()
                if original == nil { ABBookPicker(selection: $book).frame(width: 240) }
            }
            ContactFields(card: $card)
            // Samenvoegen: wat afwijkt staat in de notitie (de editor zelf heeft geen notitieveld).
            if !removing.isEmpty, let note = original?.note.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    ABLabel("Notitie").frame(width: 80, alignment: .trailing)
                    Text(note)
                        .padding(.leading, 12)
                        .font(.werk(size: 13))
                        .foregroundStyle(ThingsColor.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack(spacing: 10) {
                Spacer()
                ABRoundButton(systemImage: "xmark", help: "Annuleren", action: onClose)
                Button(action: save) {
                    Image(systemName: "checkmark")
                        .font(.werk(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(ABLook.blue, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                // Ook ⌘↩ (zoals de pil Samenvoegen): één toets om samen te voegen.
                .background {
                    Button("", action: save).keyboardShortcut(.return, modifiers: .command).opacity(0).allowsHitTesting(false)
                }
                .disabled(saving || (card.displayName.isEmpty && card.organization.isEmpty && card.email.isEmpty))
            }
        }
        .padding(24)
        .frame(width: 520)
        .onAppear {
            book = store.defaultBook
            guard let original else { return }
            card = ContactFields.card(from: original)
        }
    }

    private func save() {
        saving = true
        let result = ContactFields.apply(card, to: original ?? ABContact(container: book ?? store.defaultBook ?? ""))
        Task {
            do {
                try await store.apply([original == nil ? .create(result) : .update(result)] + removing.map { .remove($0) })
                onClose()
            } catch {
                AppState.shared.announce("Bewaren mislukt: \(error.localizedDescription)", seconds: 4)
                saving = false
            }
        }
    }
}

/// Alle velden van een contact om in te typen of te plakken (bewerken, en een nieuwe suggestie).
struct ContactFields: View {
    @Binding var card: ContactCard
    /// Twee kolommen naast elkaar (in een breed venster).
    var wide = false

    private static let rows: [(String, WritableKeyPath<ContactCard, String>)] = [
        ("Voornaam", \.givenName), ("Achternaam", \.familyName), ("Bedrijf", \.organization), ("Functie", \.jobTitle),
        ("E-mail", \.email), ("Telefoon", \.workPhone), ("Mobiel", \.mobilePhone), ("Website", \.website),
        ("Straat", \.street), ("Postcode", \.postalCode), ("Plaats", \.city), ("Land", \.country),
    ]

    var body: some View {
        let half = wide ? (Self.rows.count + 1) / 2 : Self.rows.count
        HStack(alignment: .top, spacing: 20) {
            column(Array(Self.rows.prefix(half)))
            if wide { column(Array(Self.rows.dropFirst(half))) }
        }
    }

    private func column(_ rows: [(String, WritableKeyPath<ContactCard, String>)]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
            ForEach(rows, id: \.0) { row in
                let text = Binding(get: { card[keyPath: row.1] }, set: { card[keyPath: row.1] = $0 })
                GridRow(alignment: .top) {
                    ABLabel(row.0).frame(width: 80, height: 30, alignment: .trailing)
                    if row.1 == \ContactCard.organization {
                        CompanyField(text: text)
                    } else {
                        TextField("", text: text)
                            .textFieldStyle(.plain)
                            .font(.werk(size: 14))
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(ThingsColor.textPrimary.opacity(0.05), in: Capsule())
                    }
                }
            }
        }
    }

    static func card(from original: ABContact) -> ContactCard {
        ContactCard(givenName: original.givenName, familyName: original.familyName,
                    organization: original.organization, jobTitle: original.jobTitle,
                    email: original.emails.first?.value ?? "",
                    workPhone: original.phones.first { ABLook.phoneTitle($0.label) != "Mobiel" }?.value ?? "",
                    mobilePhone: original.phones.first { ABLook.phoneTitle($0.label) == "Mobiel" }?.value ?? "",
                    website: original.urls.first?.value ?? "", street: original.addresses.first?.street ?? "",
                    postalCode: original.addresses.first?.postalCode ?? "",
                    city: original.addresses.first?.city ?? "", country: original.addresses.first?.country ?? "")
    }

    /// `card` in `contact`: alleen de eerste waarde van elk veld, de rest blijft.
    static func apply(_ card: ContactCard, to contact: ABContact) -> ABContact {
        var result = contact
        let trim = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        result.givenName = trim(card.givenName)
        result.familyName = trim(card.familyName)
        result.organization = trim(card.organization)
        result.jobTitle = trim(card.jobTitle)
        func first(_ list: inout [ABContact.Labeled], _ value: String, label: String, where match: (ABContact.Labeled) -> Bool = { _ in true }) {
            let value = trim(value)
            if let index = list.firstIndex(where: match) {
                if value.isEmpty { list.remove(at: index) } else { list[index].value = value }
            } else if !value.isEmpty {
                list.append(.init(label: label, value: value))
            }
        }
        first(&result.emails, card.email, label: "werk")
        first(&result.phones, card.workPhone, label: "werk") { ABLook.phoneTitle($0.label) != "Mobiel" }
        first(&result.phones, card.mobilePhone, label: "mobiel") { ABLook.phoneTitle($0.label) == "Mobiel" }
        first(&result.urls, card.website, label: "werk")
        let address = ABContact.Address(label: result.addresses.first?.label ?? "werk", street: trim(card.street),
                                        postalCode: trim(card.postalCode), city: trim(card.city), country: trim(card.country))
        if result.addresses.isEmpty { if !address.isEmpty { result.addresses = [address] } }
        else if address.isEmpty { result.addresses.removeFirst() } else { result.addresses[0] = address }
        return result
    }
}

/// Het bedrijf op een kaart, met suggesties zoals bij Tijd schrijven: eerst klanten, dan bedrijven uit het adresboek.
/// Pijltjes kiezen, Tab of Return neemt de gemarkeerde over, Esc sluit de lijst.
struct CompanyField: View {
    @Binding var text: String
    @FocusState private var focused: Bool
    @State private var highlighted = 0
    /// Net gekozen (of met Esc weggeklikt): de lijst blijft dicht tot je weer typt.
    @State private var settled: String?
    private let directory = ClientDirectory.shared

    private var matches: [ClientRecord] {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard focused, !query.isEmpty, query != settled else { return [] }
        let found = directory.suggestions(for: query, known: [])
        if found.count == 1, found[0].name.caseInsensitiveCompare(query) == .orderedSame { return [] }
        return found
    }

    var body: some View {
        let matches = self.matches
        let current = min(highlighted, max(matches.count - 1, 0))
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ClientLogo(name: text, size: 16)
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.werk(size: 14))
                    .focused($focused)
                    .onKeyPress(.downArrow) {
                        guard !matches.isEmpty else { return .ignored }
                        highlighted = min(current + 1, matches.count - 1)
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        guard !matches.isEmpty else { return .ignored }
                        highlighted = max(current - 1, 0)
                        return .handled
                    }
                    .onKeyPress(.tab) {
                        guard !matches.isEmpty else { return .ignored }
                        pick(matches[current])
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        guard !matches.isEmpty else { return .ignored }
                        settled = text.trimmingCharacters(in: .whitespaces)
                        return .handled
                    }
                    .onSubmit { if !matches.isEmpty { pick(matches[current]) } }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(ThingsColor.textPrimary.opacity(0.05), in: Capsule())
            if !matches.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(matches.enumerated()), id: \.element) { index, record in
                        Button { pick(record) } label: {
                            HStack(spacing: 8) {
                                ClientLogo(name: record.name, size: 14)
                                Text(record.name).foregroundStyle(index == current ? Color.white : ThingsColor.textPrimary)
                                Spacer(minLength: 0)
                            }
                            .font(.werk(size: 13))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(Capsule().fill(index == current ? ThingsColor.accent : Color.clear))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .background(ThingsColor.backgroundContent, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(ThingsColor.separator))
            }
        }
        .onChange(of: text) { _, new in
            if new.trimmingCharacters(in: .whitespaces) != settled { settled = nil }
            highlighted = 0
        }
        .task { await directory.refresh() }
    }

    private func pick(_ record: ClientRecord) {
        text = record.name
        settled = record.name
        highlighted = 0
    }
}

/// Mail of bel iemand uit het adresboek.
enum ABActions {
    @MainActor static func mail(_ address: String) {
        WindowRouter.showMain()
        PanelStore.shared.open(.compose(ComposeRef(mode: .new, source: nil, prefill: MailPrefill(to: address))))
    }

    static func call(_ number: String) {
        let digits = number.filter { $0.isNumber || $0 == "+" }
        if let url = URL(string: "tel:\(digits)") { NSWorkspace.shared.open(url) }
    }

    static func addAccount() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
