import Contacts
import SwiftUI
import WerkbankCore

/// Afzender van een mail in Contacten (knopje bij de mail of slepen naar het contactdoel): naam en adres uit het
/// van-veld, de rest uit de handtekening (Claude als er een sleutel is, en altijd `ContactCard.from`). Daarna een
/// kaartje (`ContactCardOverlay`): nieuw contact met alles wat gevonden is en Toevoegen; staat het adres al in
/// Contacten, dan alleen wat nieuw is (lege velden, in limoen) en Bijwerken. Niets nieuws: alleen een melding.
@MainActor
@Observable
final class ContactCapture {
    static let shared = ContactCapture()

    struct Proposal: Identifiable {
        let id = UUID()
        let existing: CNContact?
        let name: String
        /// De velden op het kaartje: bij een nieuw contact alle, bij een bestaand alleen wat daar nog leeg is (het
        /// adres alleen als er nog geen adres is). Wat er al staat wordt nooit overschreven.
        let fields: [ContactRow]
    }

    var proposal: Proposal?
    /// Wat er op het kaartje staat, aan te passen voor Toevoegen of Bijwerken.
    var draft = ContactCard()
    var isSaving = false
    var error: String?
    /// Het kaartje klapt weg; als dat klaar is gaat `proposal` weg.
    var isFlying = false

    static func run(_ ref: MailRef) {
        Task { await shared.capture(ref) }
    }

    private func capture(_ ref: MailRef) async {
        let app = AppState.shared
        let gmail = GmailSession.shared
        gmail.note(account: ref.account, forMessageID: ref.messageID)
        let content: MailContent
        do {
            let raw = try await gmail.rawMessageData(id: ref.messageID)
            content = await Task.detached(priority: .userInitiated) { MailContentParser.parse(raw) }.value
        } catch {
            app.announce("Mail ophalen mislukt: \(error.localizedDescription)", seconds: 4)
            return
        }
        let text = ContactCard.signatureText(html: content.displayHTML, subject: content.subject)
        var card = ContactCard.fromHeader(content.from)
        if ClaudeKeychain.read() != nil {
            app.announce("Afzender opzoeken…", seconds: 20)
            if var found = await ContactExtractor.extract(from: content.from, text: text) {
                found.email = ""  // het adres uit het van-veld blijft
                card.fillEmpty(with: found)
            }
        }
        card.fillEmpty(with: ContactCard.from(header: content.from, signature: text))
        guard !card.email.isEmpty else {
            app.announce("Geen afzender gevonden")
            return
        }
        guard await ContactBook.access() else {
            app.announce("Geen toegang tot Contacten (Systeeminstellingen › Privacy en beveiliging › Contacten)",
                         seconds: 5)
            return
        }
        error = nil
        isSaving = false
        isFlying = false
        if let existing = ContactBook.existing(email: card.email) {
            let new = card.additions(to: ContactBook.card(of: existing),
                                     knownPhones: existing.phoneNumbers.map { $0.value.stringValue })
            guard !new.isEmpty else {
                app.announce("Al compleet in Contacten: \(ContactBook.name(of: existing))")
                return
            }
            let known = ContactBook.card(of: existing)
            let hasAddress = !(known.street + known.postalCode + known.city).isEmpty
            let empty = ContactRow.all.filter { row in
                row.path != \.email && known[keyPath: row.path].isEmpty && !(row.isAddress && hasAddress)
            }
            draft = new
            proposal = Proposal(existing: existing, name: ContactBook.name(of: existing), fields: empty)
        } else {
            draft = card
            proposal = Proposal(existing: nil, name: Self.name(of: card), fields: ContactRow.all)
        }
        app.hudMessage = nil
    }

    /// Testmodus (`-contactWater`): een verzonnen kaartje dat na twee seconden wordt bewaard (niet in Contacten).
    func preview() {
        draft = ContactCard(givenName: "Nora", familyName: "van Dijk", organization: "Studio Licht",
                            jobTitle: "Projectleider", email: "nora@voorbeeld.nl", workPhone: "020 555 0142",
                            website: "studiolicht.voorbeeld.nl")
        proposal = Proposal(existing: nil, name: "Nora van Dijk", fields: ContactRow.all)
        Task {
            try? await Task.sleep(for: .seconds(2))
            save()
        }
    }

    static func name(of card: ContactCard) -> String {
        [card.displayName, card.organization, card.email].first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
    }

    var canSave: Bool {
        guard let proposal, !isSaving else { return false }
        return proposal.existing == nil ? !Self.name(of: draft).isEmpty
            : proposal.fields.contains { !draft[keyPath: $0.path].trimmingCharacters(in: .whitespaces).isEmpty }
    }

    func save() {
        guard let proposal, canSave else { return }
        isSaving = true
        error = nil
        // Alleen de velden van het kaartje: bij bijwerken kan zo niets anders mee.
        var card = ContactCard()
        for row in proposal.fields { card[keyPath: row.path] = draft[keyPath: row.path] }
        do {
            // Testmodus: nooit in de echte Contacten.
            if !TestMode.isOn { try ContactBook.save(card, into: proposal.existing) }
            isFlying = true
        } catch {
            self.error = "Bewaren mislukt: \(error.localizedDescription)"
            isSaving = false
        }
    }

    /// Na het wegvliegen.
    func finish() {
        guard let proposal else { return }
        AppState.shared.announce(proposal.existing == nil ? "In Contacten: \(Self.name(of: draft))"
                                                          : "Bijgewerkt in Contacten: \(proposal.name)")
        self.proposal = nil
        isFlying = false
        isSaving = false
    }

    func cancel() {
        proposal = nil
        error = nil
    }
}

// MARK: - Kaartje

/// Het kaartje met de gevonden gegevens, midden in het venster. Na Toevoegen of Bijwerken klapt het naar achteren en
/// vliegt het halverwege die klap schuin naar boven weg, in één beweging (`FlyAway`).
struct ContactCardOverlay: View {
    @State private var capture = ContactCapture.shared
    @State private var progress: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Glas: de waterlanding die nu loopt (bij het id van het bewaarde voorstel).
    @State private var water: (id: UUID, landing: Waterlanding)?
    @State private var cardFrame: CGRect = .zero
    @State private var size: CGSize = .zero
    @State private var probe = FlightSource()

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Altijd iets in beeld, zodat onChange en de animatie ook werken als er nog geen kaartje is.
            Color.clear.allowsHitTesting(false)
            if let water {
                TimelineView(.animation) { _ in
                    Watergolf(landing: water.landing, t: CACurrentMediaTime() - water.landing.start)
                }
            }
            if let proposal = capture.proposal {
                card(proposal)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .coordinateSpace(name: "contactkaartlaag")
        .background(WaterProbe(source: probe).allowsHitTesting(false))
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { new in
            // Een andere venstermaat breekt de landing af; het contact is al bewaard.
            if water != nil, new != size { endWater() }
            size = new
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: capture.proposal?.id)
        .onChange(of: capture.isFlying) { _, flying in
            guard flying else { progress = 0; return }
            if ThemeStore.shared.look == .glas, !reduceMotion, let id = capture.proposal?.id, startWater(id) { return }
            let curve: Animation = reduceMotion ? .easeOut(duration: 0.2) : .timingCurve(0.45, 0, 0.8, 0.5, duration: 0.6)
            withAnimation(curve) { progress = 1 } completion: {
                var plain = Transaction()
                plain.disablesAnimations = true
                withTransaction(plain) { capture.finish() }
            }
        }
    }

    @ViewBuilder private func card(_ proposal: ContactCapture.Proposal) -> some View {
        let base = ContactProposalCard(proposal: proposal, capture: capture)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("contactkaartlaag")) }) { cardFrame = $0 }
            .id(proposal.id)
            .transition(.scale(scale: 0.94).combined(with: .opacity))
        if let water, water.id == proposal.id {
            TimelineView(.animation) { _ in
                let landing = water.landing
                let t = CACurrentMediaTime() - landing.start
                // Het masker staat vast in het venster: wat onder het oppervlak komt is weg, met een smalle zachte rand.
                let boven = landing.oppervlak - landing.kaart.minY
                base
                    .offset(y: landing.dy(t))
                    .mask(alignment: .top) {
                        VStack(spacing: 0) {
                            Rectangle().frame(height: max(0, boven + 80 * landing.k - 3))
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 3)
                        }
                        .frame(width: landing.kaart.width + 240)
                        .offset(y: -80 * landing.k)
                    }
            }
            .allowsHitTesting(false)
        } else {
            base.modifier(FlyAway(progress: progress, reduceMotion: reduceMotion))
        }
    }

    /// `false`: geen landing mogelijk (geen maat of kaart); dan de gewone overgang.
    private func startWater(_ id: UUID) -> Bool {
        let view = probe.view
        guard let landing = Waterlanding(kaart: cardFrame, in: size, start: CACurrentMediaTime(),
                                         opname: { WaterProbe.image($0, from: view) }) else { return false }
        water = (id, landing)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(landing.einde))
            if water?.id == id { endWater() }
        }
        return true
    }

    /// Precies één keer: opruimen en (als het nog hetzelfde voorstel is) de melding.
    private func endWater() {
        guard let current = water else { return }
        water = nil
        var plain = Transaction()
        plain.disablesAnimations = true
        withTransaction(plain) {
            if capture.proposal?.id == current.id { capture.finish() }
        }
    }
}

/// Klap naar achteren (om de onderrand) die vanaf de helft overgaat in wegvliegen schuin naar boven.
private struct FlyAway: ViewModifier, Animatable {
    var progress: Double
    let reduceMotion: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        if reduceMotion {
            content.opacity(1 - progress)
        } else {
            let fly = max(0, (progress - 0.45) / 0.55)
            let flyEased = fly * fly
            content
                .rotation3DEffect(.degrees(72 * progress), axis: (x: 1, y: 0, z: 0), anchor: .bottom,
                                  perspective: 0.55)
                .scaleEffect(1 - 0.45 * flyEased)
                .offset(x: 260 * flyEased, y: -620 * flyEased)
                .opacity(1 - max(0, (progress - 0.75) / 0.25))
        }
    }
}

/// Een veld van het kaartje.
struct ContactRow: Identifiable {
    let label: String
    let path: WritableKeyPath<ContactCard, String>
    var id: String { label }
    var isAddress: Bool { [\ContactCard.street, \.postalCode, \.city, \.country].contains(path) }

    static let all: [ContactRow] = [
        ContactRow(label: "Voornaam", path: \.givenName), ContactRow(label: "Achternaam", path: \.familyName),
        ContactRow(label: "Bedrijf", path: \.organization), ContactRow(label: "Functie", path: \.jobTitle),
        ContactRow(label: "E-mail", path: \.email), ContactRow(label: "Telefoon", path: \.workPhone),
        ContactRow(label: "Mobiel", path: \.mobilePhone), ContactRow(label: "Website", path: \.website),
        ContactRow(label: "Straat", path: \.street), ContactRow(label: "Postcode", path: \.postalCode),
        ContactRow(label: "Plaats", path: \.city), ContactRow(label: "Land", path: \.country),
    ]
}

private struct ContactProposalCard: View {
    let proposal: ContactCapture.Proposal
    @Bindable var capture: ContactCapture

    private var isUpdate: Bool { proposal.existing != nil }
    private var etiket: Bool { ThemeStore.shared.look == .etiket }
    private var glass: Bool { ThemeStore.shared.look == .glas }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                EtiketEyebrow(text: isUpdate ? "Contact bijwerken" : "Nieuw contact")
                Spacer()
                Button(action: capture.cancel) {
                    Image(systemName: "xmark")
                        .font(.werk(size: 11, weight: .semibold))
                        .foregroundStyle(ThingsColor.textSecondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .iconHover()
                .accessibilityLabel("Sluiten")
            }
            let name = isUpdate ? proposal.name : ContactCapture.name(of: capture.draft)
            Text(etiket ? name.uppercased() : name)
                .font(etiket ? .werkPoster(size: 32) : .werk(size: 18, weight: .semibold))
                .foregroundStyle(ThingsColor.textPrimary)
                .lineLimit(2)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(proposal.fields) { row in
                    GridRow {
                        Text(row.label)
                            .font(.werk(size: 11, weight: .semibold))
                            .foregroundStyle(Color.fieldLabel)
                            .gridColumnAlignment(.trailing)
                        field(row)
                    }
                }
            }
            if let error = capture.error {
                Text(error)
                    .font(.werk(size: 11))
                    .foregroundStyle(ThingsColor.error)
                    .textSelection(.enabled)
            }
            HStack {
                Spacer()
                if glass {
                    MailGlassButton(surface: ThemeStore.shared.rgb(.surface), tinted: true, height: 32, action: capture.save) {
                        Text(isUpdate ? "Bijwerken" : "Toevoegen")
                    }
                    .disabled(!capture.canSave)
                    // GlassHost is geen Button: ⌘↩ via een onzichtbare knop.
                    .background {
                        Button("", action: capture.save)
                            .keyboardShortcut(.return, modifiers: .command)
                            .disabled(!capture.canSave)
                            .opacity(0)
                            .allowsHitTesting(false)
                    }
                } else {
                    saveButton
                }
            }
        }
        .padding(20)
        .frame(width: 360)
        .background(ThingsColor.backgroundContent, in: shape)
        // Body: een inktrand en een harde schaduw eronder (Etiket), anders een stevige zachte schaduw.
        .overlay(shape.strokeBorder(etiket ? ThingsColor.textPrimary : ThingsColor.separator, lineWidth: etiket ? 1.5 : 1))
        .background(shape.fill(Etiket.ink).offset(x: 6, y: 6).opacity(etiket ? 1 : 0))
        .shadow(color: .black.opacity(0.22), radius: 26, y: 12)
    }

    private var saveButton: some View {
        Button(action: capture.save) {
            Text(isUpdate ? "Bijwerken" : "Toevoegen")
                .font(.werk(size: 12, weight: .semibold))
                .foregroundStyle(Etiket.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Etiket.lime, in: RoundedRectangle(cornerRadius: etiket ? 0 : 6))
                .overlay(RoundedRectangle(cornerRadius: etiket ? 0 : 6).strokeBorder(Etiket.ink, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!capture.canSave)
        .opacity(capture.canSave ? 1 : 0.5)
    }

    /// Een tekstveld. Bij bijwerken staat wat je toevoegt in limoen met inkt erop; bij een nieuw contact gewoon.
    /// Glas: wat je toevoegt op wit, de rest op het vlak van het kaartje, met een rand van 8 % en ronde hoeken.
    @ViewBuilder
    private func field(_ row: ContactRow) -> some View {
        let text = capture.draft[keyPath: row.path]
        let lime = isUpdate && !text.trimmingCharacters(in: .whitespaces).isEmpty
        if glass {
            let box = RoundedRectangle(cornerRadius: 8, style: .continuous)
            TextField("", text: $capture.draft[dynamicMember: row.path])
                .textFieldStyle(.plain)
                .font(.werk(size: 13, weight: lime ? .medium : .regular))
                .foregroundStyle(ThingsColor.textPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(lime || !isUpdate ? ThingsColor.cardBackground : ThingsColor.backgroundContent, in: box)
                .overlay(box.strokeBorder(ThingsColor.separator, lineWidth: 1))
                .disabled(capture.isSaving)
                .accessibilityLabel(row.label)
        } else {
            limeField(row, lime: lime)
        }
    }

    private func limeField(_ row: ContactRow, lime: Bool) -> some View {
        TextField("", text: $capture.draft[dynamicMember: row.path])
            .textFieldStyle(.plain)
            .font(.werk(size: 13, weight: lime ? .medium : .regular))
            .foregroundStyle(lime ? Etiket.ink : ThingsColor.textPrimary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(lime ? Etiket.lime : ThingsColor.backgroundContent)
            .overlay(Rectangle().strokeBorder(lime ? Etiket.ink.opacity(0.35) : Etiket.edge, lineWidth: 1))
            .disabled(capture.isSaving)
            .accessibilityLabel(row.label)
    }
}

// MARK: - Claude

/// Haalt met Claude de contactgegevens van de afzender uit de tekst van de mail (vooral de handtekening).
enum ContactExtractor {
    private struct Answer: Decodable {
        let givenName, familyName, organization, jobTitle, email: String
        let workPhone, mobilePhone, website, street, postalCode, city, country: String
    }

    private static let keys = ["givenName", "familyName", "organization", "jobTitle", "email", "workPhone",
                               "mobilePhone", "website", "street", "postalCode", "city", "country"]

    @MainActor
    static func extract(from: String, text: String) async -> ContactCard? {
        guard let key = ClaudeKeychain.read() else { return nil }
        let model = ClaudeSettings.model
        let context = ClaudeSettings.context
        do {
            let result = try await ClaudeStreamer.run(
                key: key,
                makeBody: { useFallbacks in
                    body(from: from, text: text, context: context, model: model, useFallbacks: useFallbacks)
                },
                onText: { _ in })
            guard result.stopReason != "refusal", let data = result.text.data(using: .utf8),
                  let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
            return ContactCard(givenName: answer.givenName, familyName: answer.familyName,
                               organization: answer.organization, jobTitle: answer.jobTitle, email: answer.email,
                               workPhone: answer.workPhone, mobilePhone: answer.mobilePhone, website: answer.website,
                               street: answer.street, postalCode: answer.postalCode, city: answer.city,
                               country: answer.country)
        } catch {
            return nil
        }
    }

    nonisolated static func body(from: String, text: String, context: String, model: ClaudeModel,
                                 useFallbacks: Bool) -> Data {
        let schema: [String: Any] = [
            "type": "object",
            "properties": Dictionary(uniqueKeysWithValues: keys.map { ($0, ["type": "string"]) }),
            "required": keys,
            "additionalProperties": false,
        ]
        var body: [String: Any] = [
            "model": model.rawValue,
            "max_tokens": 4_000,
            "stream": true,
            "system": systemPrompt(context: context),
            "output_config": [
                "effort": "low",
                "format": ["type": "json_schema", "schema": schema],
            ],
            "messages": [["role": "user", "content": [["type": "text", "text": "Van: \(from)\n\n\(text)"]]]],
        ]
        if useFallbacks { body["fallbacks"] = "default" }
        return (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
    }

    nonisolated static func systemPrompt(context: String) -> String {
        """
        Je krijgt een mail: het van-veld en de tekst die de afzender zelf schreef (zonder het geciteerde gesprek). \
        Haal de contactgegevens van de afzender eruit, vooral uit de handtekening onderaan, voor het adresboek.

        Over de ontvanger (niet de afzender, neem hiervan niets over):
        \(context)

        - Alleen gegevens van de afzender zelf; niet van anderen die in de tekst genoemd worden.
        - givenName en familyName: voornaam en achternaam, tussenvoegsels (van, de, van der) bij de achternaam.
        - organization: het bedrijf van de afzender; jobTitle: de functie.
        - email: het adres uit het van-veld, tenzij de handtekening een ander persoonlijk adres geeft.
        - workPhone: het vaste of algemene nummer; mobilePhone: een mobiel nummer (in Nederland 06…). Schrijf ze zoals \
        ze er staan.
        - website: zoals hij er staat. street (met huisnummer), postalCode, city, country: alleen als ze er staan.
        Laat leeg wat er niet staat. Verzin niets.
        """
    }
}

// MARK: - Contacten

/// Lezen en schrijven in Contacten (macOS-adresboek).
@MainActor
enum ContactBook {
    private static let store = CNContactStore()

    private static let keys: [CNKeyDescriptor] = [
        CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey, CNContactJobTitleKey,
        CNContactEmailAddressesKey, CNContactPhoneNumbersKey, CNContactUrlAddressesKey, CNContactPostalAddressesKey,
    ].map { $0 as CNKeyDescriptor }

    /// Vraagt de eerste keer om toegang.
    static func access() async -> Bool {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized:
            return true
        case .notDetermined:
            return (try? await store.requestAccess(for: .contacts)) ?? false
        default:
            return false
        }
    }

    /// Een contact met dit e-mailadres, als dat er al is.
    static func existing(email: String) -> CNContact? {
        guard email.contains("@") else { return nil }
        let predicate = CNContact.predicateForContacts(matchingEmailAddress: email)
        return try? store.unifiedContacts(matching: predicate, keysToFetch: keys).first
    }

    /// Wat er al in een contact staat, als kaart (per veld de eerste waarde; mobiel = het nummer met dat label).
    static func card(of contact: CNContact) -> ContactCard {
        let mobileLabels: Set<String> = [CNLabelPhoneNumberMobile, CNLabelPhoneNumberiPhone]
        let mobile = contact.phoneNumbers.first { mobileLabels.contains($0.label ?? "") }
        let work = contact.phoneNumbers.first { !mobileLabels.contains($0.label ?? "") }
        let address = contact.postalAddresses.first?.value
        return ContactCard(givenName: contact.givenName, familyName: contact.familyName,
                           organization: contact.organizationName, jobTitle: contact.jobTitle,
                           email: (contact.emailAddresses.first?.value as String?) ?? "",
                           workPhone: work?.value.stringValue ?? "", mobilePhone: mobile?.value.stringValue ?? "",
                           website: (contact.urlAddresses.first?.value as String?) ?? "",
                           street: address?.street ?? "", postalCode: address?.postalCode ?? "",
                           city: address?.city ?? "", country: address?.country ?? "")
    }

    static func name(of contact: CNContact) -> String {
        let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
        return name.isEmpty ? contact.organizationName : name
    }

    /// Nieuw contact, of `existing` aanvullen met wat `ContactCard.additions` gaf: lege velden invullen en nummers,
    /// adres, website en e-mail toevoegen die er nog niet in staan. Niets wat er al staat wordt overschreven.
    static func save(_ card: ContactCard, into existing: CNContact?) throws {
        let contact = (existing?.mutableCopy() as? CNMutableContact) ?? CNMutableContact()
        let clean = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }

        if contact.givenName.isEmpty { contact.givenName = clean(card.givenName) }
        if contact.familyName.isEmpty { contact.familyName = clean(card.familyName) }
        if contact.organizationName.isEmpty { contact.organizationName = clean(card.organization) }
        if contact.jobTitle.isEmpty { contact.jobTitle = clean(card.jobTitle) }

        let email = clean(card.email)
        if !email.isEmpty,
           !contact.emailAddresses.contains(where: { ($0.value as String).caseInsensitiveCompare(email) == .orderedSame }) {
            contact.emailAddresses.append(CNLabeledValue(label: CNLabelWork, value: email as NSString))
        }

        let digits = { (text: String) in text.filter(\.isNumber) }
        for (number, label) in [(clean(card.workPhone), CNLabelWork), (clean(card.mobilePhone), CNLabelPhoneNumberMobile)]
        where !number.isEmpty && !contact.phoneNumbers.contains(where: { digits($0.value.stringValue) == digits(number) }) {
            contact.phoneNumbers.append(CNLabeledValue(label: label, value: CNPhoneNumber(stringValue: number)))
        }

        let website = clean(card.website)
        if !website.isEmpty,
           !contact.urlAddresses.contains(where: { ($0.value as String).caseInsensitiveCompare(website) == .orderedSame }) {
            contact.urlAddresses.append(CNLabeledValue(label: CNLabelWork, value: website as NSString))
        }

        let street = clean(card.street)
        let postalCode = clean(card.postalCode)
        let city = clean(card.city)
        let country = clean(card.country)
        if !(street + postalCode + city).isEmpty,
           !contact.postalAddresses.contains(where: { $0.value.street.caseInsensitiveCompare(street) == .orderedSame
               && $0.value.city.caseInsensitiveCompare(city) == .orderedSame }) {
            let address = CNMutablePostalAddress()
            address.street = street
            address.postalCode = postalCode
            address.city = city
            address.country = country
            contact.postalAddresses.append(CNLabeledValue<CNPostalAddress>(label: CNLabelWork, value: address))
        }

        let request = CNSaveRequest()
        if existing == nil {
            request.add(contact, toContainerWithIdentifier: nil)
        } else {
            request.update(contact)
        }
        try store.execute(request)
    }
}
