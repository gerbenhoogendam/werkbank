import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WerkbankCore

/// Waar een opstelvenster mee begint: een nieuwe mail, of een antwoord op / doorsturen van een bestaande.
struct ComposeRef: Codable, Hashable {
    enum Mode: String, Codable, Hashable { case new, reply, replyAll, forward }

    var id = UUID()
    var mode: Mode
    var source: MailRef?
    /// Een nieuwe mail die al is ingevuld (een mailto-link), of een concept dat verder geschreven wordt.
    var prefill: MailPrefill?
    /// Vanaf welke mailbox (een concept: die waarin het staat); anders die van de mail of de actieve.
    var fromAccount: String?
    /// Bestanden die als bijlage meegaan (op het Dock-icoon gesleept).
    var files: [URL]?
}

/// Mail opstellen als paneel boven het hoofdvenster. Verstuurt via de Gmail API, met de handtekening uit Voorkeuren.
struct ComposeView: View {
    let ref: ComposeRef
    /// In een gesprek: geen eigen titel en geen citaatvoorbeeld (het gesprek staat erboven).
    var embedded = false
    /// De mail waarop wordt geantwoord, als die al is opgehaald.
    var preloaded: MailContent?
    /// De tekst van de mail buiten dit venster bewaren (blijft staan als je een andere mail kiest om op te antwoorden).
    var externalBody: Binding<String>?
    /// Conceptantwoord van Claude, lichtgrijs; Tab neemt het over, zelf typen laat het vallen.
    var suggestion: String?
    var onSuggestionDone: (() -> Void)?
    var onSent: (() -> Void)?
    /// In een gesprek: het concept weggooien (prullenbak onderaan).
    var onDiscard: (() -> Void)?
    /// In een eigen venster (losgehaald): `restored` is wat er al ingevuld was.
    var detached = false
    var restored: ComposeDraft?
    /// Mailmodus: na versturen wordt het gesprek meteen gearchiveerd (geen Enter-aftelling).
    var archivesOnSend = false
    /// Bijlagen waarmee het venster begint (de uitnodiging bij Inplannen in de mailmodus).
    var initialAttachments: [MailAttachment] = []
    /// In een gesprek: de onderste regel (bijlage, controleren, versturen …) niet onder de tekst maar vast onder in het
    /// venster, zodat hij ook bij scrollen te zien is. Het gesprek zet hem neer (`ComposeFooterKey`).
    var pinsFooter = false

    init(ref: ComposeRef, embedded: Bool = false, preloaded: MailContent? = nil, externalBody: Binding<String>? = nil,
         suggestion: String? = nil, onSuggestionDone: (() -> Void)? = nil, onSent: (() -> Void)? = nil,
         onDiscard: (() -> Void)? = nil, detached: Bool = false, restored: ComposeDraft? = nil,
         archivesOnSend: Bool = false, initialAttachments: [MailAttachment] = [], pinsFooter: Bool = false) {
        self.ref = ref
        self.pinsFooter = pinsFooter
        self.archivesOnSend = archivesOnSend
        self.initialAttachments = initialAttachments
        self.embedded = embedded
        self.detached = detached
        self.restored = restored
        self.preloaded = preloaded
        self.externalBody = externalBody
        self.suggestion = suggestion
        self.onSuggestionDone = onSuggestionDone
        self.onSent = onSent
        self.onDiscard = onDiscard
    }

    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow
    private let gmail = GmailSession.shared

    private enum Field { case to, cc, bcc, from, subject, body }
    @FocusState private var focus: Field?

    @State private var flightSource = FlightSource()
    @State private var fromAccount = ""
    /// Glas: de lijst met adressen bij Van staat open, met dit adres gemarkeerd (↑ ↓; ↩ kiest het).
    @State private var pickingFrom = false
    @State private var fromHighlight = ""
    @State private var keyMonitor: Any?
    /// Het venster van dit opstelscherm: toetsen uit een ander venster blijven daar.
    @State private var composeWindow: NSWindow?
    @State private var toText = ""
    @State private var ccText = ""
    @State private var bccText = ""
    @State private var subject = ""
    @State private var localBody = ""
    @State private var attachments: [MailAttachment] = []
    @State private var useSignature = true
    @State private var original: MailContent?
    @State private var isLoading = false
    @State private var isSending = false
    @State private var importing = false
    private var glas: Bool { ThemeStore.shared.look == .glas }
    @State private var errorText: String?
    @State private var suggestionDismissed = false
    @State private var signatureHeight: CGFloat = 60
    /// De handtekening van de gekozen mailbox, één keer opgebouwd (niet bij elke toetsaanslag).
    @State private var signaturePreview: String?
    /// Cc staat altijd open; Bcc komt erbij met het knopje.
    @State private var showCc = true
    @State private var reviewer = MailReviewer()
    @State private var showBcc = false
    /// Terug in de inbox als er na zoveel dagen geen antwoord is (nil: niet opvolgen).
    @State private var followUpDays: Int?
    /// Opmaak van de tekst (werkbalk, HTML bij versturen).
    @State private var rich = RichTextController()
    /// Wat er het laatst als concept in Gmail is bewaard (`draftSignature`); nil: nog niets.
    @State private var savedDraftSignature: String?
    /// Het bewaren van het concept, één tegelijk.
    @State private var draftSaveTask: Task<Void, Never>?
    /// Verstuurd: niets meer als concept bewaren.
    @State private var sent = false
    /// Het oorspronkelijke bericht onder de handtekening (HTML, één keer opgebouwd) en hoe hoog het is.
    @State private var quoteDocument = ""
    @State private var quoteHeight: CGFloat = 40
    /// Later versturen: zelf een tijdstip kiezen.
    @State private var pickingTime = false
    @State private var customTime = Date()

    private static let maxAttachmentBytes = 18_000_000

    private var bodyBinding: Binding<String> { externalBody ?? $localBody }
    private var bodyText: String { bodyBinding.wrappedValue }

    private var totalAttachmentBytes: Int { attachments.reduce(0) { $0 + $1.data.count } }
    private var isReply: Bool { ref.mode == .reply || ref.mode == .replyAll }

    var body: some View {
        Group {
            if embedded { embeddedLayout } else { framedLayout }
        }
        .background(FlightProbe(source: flightSource))
        .preference(key: ComposeFooterKey.self, value: pinsFooter ? ComposeFooterBox(view: AnyView(footer)) : nil)
        .task { await prepare() }
        // Wat je typt en (nog) niet verstuurt, staat als concept in Gmail: een paar seconden na de laatste wijziging.
        .task(id: draftSignature) {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            saveDraftSoon()
        }
        // Ook tijdens doortypen: elke 10 seconden, zodat er nooit meer dan dat verloren gaat.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                saveDraftSoon()
            }
        }
        .onAppear { installKeys() }
        // Dicht zonder versturen (paneel weg, venster dicht): wat er staat blijft als concept in Gmail.
        .onDisappear {
            saveDraftSoon()
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
        .onChange(of: suggestion) { _, _ in suggestionDismissed = false }
        .onChange(of: bodyText) { _, _ in markEngaged() }
        .onChange(of: toText) { _, _ in markEngaged() }
        .onChange(of: subject) { _, _ in markEngaged() }
        .onChange(of: attachments.count) { _, _ in markEngaged() }
        .onChange(of: fromAccount, initial: true) { _, account in signaturePreview = MailSignatures.preview(for: account) }
        .onChange(of: original?.messageID, initial: true) { _, _ in
            quoteDocument = embedded ? "" : original?.displayHTML ?? ""
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in addFiles([url]) }
                }
            }
            return true
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { addFiles(urls, scoped: true) }
        }
    }

    /// In een gesprek: één wit vlak, het gesprek eromheen scrolt.
    private var embeddedLayout: some View {
        VStack(spacing: 0) {
            fields
            if !isLoading {
                RichTextToolbar(controller: rich)
                Rectangle().fill(ThingsColor.separator).frame(height: 1)
                editorContent
            } else {
                ProgressView("Mail ophalen…").frame(maxWidth: .infinity, minHeight: 120, maxHeight: 120)
            }
            reviewSection
            if !pinsFooter { footer }
        }
        .background(ThingsColor.mailPaper)
    }

    /// Eigen venster of paneel, zoals het losse mailvenster: bovenaan titel en knoppen, daaronder op de vensterkleur
    /// het antwoord en het oorspronkelijke bericht als twee kaarten.
    private var framedLayout: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text(titleText)
                    .font(.werk(size: 17, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .padding(.trailing, 28)
                footerContent
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)
            // Kleur en lijn tot de rand van het paneel, ook onder de marge die de scrollweergave wel vult.
            .background {
                ThingsColor.backgroundContent
                    .overlay(alignment: .bottom) { ThingsColor.separator.frame(height: 1) }
                    .ignoresSafeArea()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isLoading {
                        ProgressView("Mail ophalen…").frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        VStack(spacing: 0) {
                            fields
                            RichTextToolbar(controller: rich)
                            Rectangle().fill(ThingsColor.separator).frame(height: 1)
                            editorContent
                            reviewSection
                        }
                        .mailCard()
                        originalCard
                    }
                }
                .padding(14)
            }
            .scrollIndicators(.never)
            .background(ThingsColor.backgroundSidebar)
        }
    }

    // MARK: Velden

    private var fields: some View {
        VStack(spacing: 0) {
            if embedded {
                Text(titleText)
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
            }
            row("Aan") {
                AddressField(text: $toText, focus: $focus, field: .to)
            } trailing: {
                if !showCc && ccText.isEmpty { fieldToggle("Cc") { showCc = true } }
                if !showBcc && bccText.isEmpty { fieldToggle("Bcc") { showBcc = true } }
            }
            if showCc || !ccText.isEmpty { row("Cc") { AddressField(text: $ccText, focus: $focus, field: .cc) } }
            if showBcc || !bccText.isEmpty { row("Bcc") { AddressField(text: $bccText, focus: $focus, field: .bcc) } }
            row("Van") { fromField }
            row("Onderwerp") { TextField("", text: $subject).focused($focus, equals: .subject) }
        }
    }

    /// ↩ spatie ↑ ↓ Esc in Van. Via een toetsmonitor: het onzichtbare tekstveld van Van geeft ze anders niet door.
    private func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handleKey(event) } ? nil : event
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard focus == .from, event.window === composeWindow,
              event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else {
            return false
        }
        switch event.keyCode {
        case 36, 76, 49:                                     // ↩, spatie: de lijst openen, of kiezen
            if pickingFrom { chooseFrom(fromHighlight) } else { openFrom() }
            return true
        case 125, 126:                                       // ↓ ↑: alleen in de open lijst
            guard pickingFrom else { return false }
            stepFrom(event.keyCode == 125 ? 1 : -1)
            return true
        case 53:                                             // Esc: de lijst dicht, niets gekozen
            pickingFrom = false
            return true
        default: return false
        }
    }

    /// De mailboxen om vanaf te sturen. Testmodus: `-testAfzenders '(a@voorbeeld.nl, b@voorbeeld.nl)'` (de Mac heeft
    /// daar geen Gmail; versturen lukt dan niet).
    private var accounts: [String] {
        TestMode.isOn ? UserDefaults.standard.stringArray(forKey: "testAfzenders") ?? [] : gmail.accounts
    }

    /// Eén regel zoals in een mailprogramma: label en veld, met een dunne lijn die niet tot de randen loopt.
    private func row<Content: View, Trailing: View>(_ label: String, @ViewBuilder content: () -> Content,
                                                    @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label + ":")
                .foregroundStyle(ThingsColor.textTertiary)
            content()
                .textFieldStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .font(.werk(size: 13))
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(ThingsColor.separator.opacity(0.5)).frame(height: 0.5) }
        .padding(.horizontal, 20)
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        row(label, content: content, trailing: { EmptyView() })
    }

    private func fieldToggle(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .foregroundStyle(ThingsColor.accent)
    }

    /// Glas: het adres in oranje tekst. Tab of ⇧Tab naar Van zet het in een glazen bubbel, nog zonder lijst; ↩, spatie
    /// of een klik opent in die bubbel alle adressen, met het gemarkeerde in oranje. ↑ en ↓ lopen erdoor; ↩, spatie of
    /// een klik kiest en gaat door naar het onderwerp; Esc sluit de lijst zonder te kiezen; Tab en ⇧Tab lopen verder.
    private var fromSelect: some View {
        let bubble = pickingFrom || focus == .from
        let marked = pickingFrom ? fromHighlight : fromAccount
        // Eén weergave (geen Group, die zijn modifiers aan elk kind geeft): anders verdwijnt het tekstveld van Van, en
        // daarmee de focus, zodra de lijst opengaat.
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(pickingFrom ? accounts : [fromAccount], id: \.self) { email in
                Text(fromLabel(email))
                    .foregroundStyle(email == marked ? ThingsColor.accent : ThingsColor.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, bubble ? 9 : 0)
                    .padding(.vertical, bubble ? 3 : 0)
                    .contentShape(Rectangle())
                    .onTapGesture { if pickingFrom { chooseFrom(email) } else { openFrom() } }
            }
        }
        .padding(.vertical, pickingFrom ? 3 : 0)
        .background {
            if bubble { Color.clear.abGlass(RoundedRectangle(cornerRadius: 11, style: .continuous)) }
        }
        // Het adres blijft (bijna) op zijn plek: de bubbel loopt naar links de ruimte achter "Van:" in.
        .padding(.leading, bubble ? -6 : 0)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: pickingFrom)
        // Een onzichtbaar tekstveld houdt Van in de Tab-volgorde van macOS, die een gewone weergave overslaat (alleen
        // met toetsenbordnavigatie aan in Systeeminstellingen niet). ↑ ↓ ↩ Esc gaan via `handleKey`.
        .background {
            TextField("", text: .constant(""))
                .textFieldStyle(.plain)
                .frame(width: 1, height: 1)
                .opacity(0)
                .focused($focus, equals: .from)
                .accessibilityHidden(true)
        }
        // Tab of ⇧Tab naar Van zet er alleen de focus (de lijst opent met ↩); een ander veld kiezen sluit hem.
        .onChange(of: focus) { _, new in
            if new != nil, new != .from { pickingFrom = false }
        }
        .background(WindowReader(window: $composeWindow))
        .accessibilityLabel("Van")
        .accessibilityValue(fromLabel(fromAccount))
    }

    private func openFrom() {
        fromHighlight = fromAccount
        pickingFrom = true
        focus = .from
    }

    private func chooseFrom(_ email: String) {
        if accounts.contains(email) { fromAccount = email }
        pickingFrom = false
        focus = .subject
    }

    private func stepFrom(_ delta: Int) {
        let all = accounts
        guard let index = all.firstIndex(of: fromHighlight) else { return }
        fromHighlight = all[min(max(index + delta, 0), all.count - 1)]
    }

    @ViewBuilder private var fromField: some View {
        if accounts.count > 1, ThemeStore.shared.look == .glas {
            fromSelect
        } else if accounts.count > 1 {
            Menu {
                ForEach(accounts, id: \.self) { email in
                    Button(fromLabel(email)) { fromAccount = email }
                }
            } label: {
                Text(fromLabel(fromAccount))
                    .font(.werk(size: 13))
                    .foregroundStyle(ThingsColor.accent)
                    .contentShape(Rectangle())
            }
            .themedMenu()
            .fixedSize()
        } else {
            Text(fromLabel(fromAccount)).foregroundStyle(ThingsColor.accent)
        }
    }

    private func fromLabel(_ email: String) -> String {
        guard !email.isEmpty else { return "—" }
        let name = MailSignatures.senderName(for: email).flatMap { $0.isEmpty ? nil : $0 } ?? gmail.displayName(email)
        return "\(name) (\(email))"
    }

    private var titleText: String {
        switch ref.mode {
        case .new: "Nieuwe mail"
        case .reply: "Beantwoorden"
        case .replyAll: "Allen beantwoorden"
        case .forward: "Doorsturen"
        }
    }

    // MARK: Tekst

    /// Staat de suggestie van Claude nog open (tot je Tab drukt of zelf begint te typen)?
    private var activeSuggestion: String? {
        guard let suggestion, !suggestion.isEmpty, !suggestionDismissed else { return nil }
        return suggestion
    }

    /// Tekst, eventuele suggestie en de handtekening direct eronder, zoals in een mailprogramma.
    private var editorContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ReplyTextView(text: bodyBinding,
                          controller: rich,
                          suggestion: bodyText.isEmpty ? activeSuggestion : nil,
                          focusOnAppear: isReply,
                          minHeight: ReplyTextView.twoLines,
                          onTab: acceptSuggestion,
                          onBacktab: {
                              // ⇧Tab uit de tekst: terug naar het onderwerp.
                              NSApp.keyWindow?.makeFirstResponder(nil)
                              focus = .subject
                              return true
                          },
                          onTyped: { if activeSuggestion != nil { dismissSuggestion() } },
                          onDropFiles: { addFiles($0) })
                .padding(.horizontal, 15)
                .padding(.top, 10)
            if !bodyText.isEmpty, let activeSuggestion {
                // Er staat al tekst: de suggestie eronder, Tab voegt hem toe.
                VStack(alignment: .leading, spacing: 4) {
                    Text(activeSuggestion)
                        .font(.werk(size: 13))
                        .foregroundStyle(ThingsColor.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
            }
            if useSignature, let signature = signaturePreview {
                // De handtekening zoals hij onder de mail komt (bewerken doe je in Voorkeuren › Mail).
                AutoHeightMailWebView(html: signature, height: $signatureHeight)
                    .frame(height: signatureHeight)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .allowsHitTesting(false)
            }
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        // Klik naast of onder de tekst: cursor achteraan in het tekstvak.
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { rich.focusEnd() })
    }

    /// Het oorspronkelijke bericht als eigen kaart onder het antwoord, zoals een mail in het gesprek: afzender en datum,
    /// de mail met opmaak en afbeeldingen, en bij beantwoorden de bijlagen (om te bekijken; ze gaan niet mee).
    /// Doorsturen: die staan al bij de bijlagen van deze mail.
    @ViewBuilder private var originalCard: some View {
        if let original, !original.quotableText.isEmpty, !quoteDocument.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(originalSender(original))
                        .font(.werk(size: 13, weight: .semibold))
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Text(EMLParser.date(original.date).map(DutchDate.dayAndTime) ?? original.date)
                        .thingsFont(.metadata)
                        .foregroundStyle(ThingsColor.textTertiary)
                        .lineLimit(1)
                }
                AutoHeightMailWebView(html: quoteDocument, height: $quoteHeight, margin: "0")
                    .frame(height: quoteHeight)
                if ref.mode != .forward, !original.files.isEmpty {
                    MailAttachmentsView(files: original.files, folderName: "citaat-\(ref.id.uuidString)")
                }
            }
            .padding(14)
            .mailCard()
        }
    }

    private func originalSender(_ original: MailContent) -> String {
        guard let sender = MailAddress.parse(original.from).valid.first else { return original.from }
        return sender.name ?? sender.address
    }

    /// Een los opstelpaneel waarin je iets hebt ingevuld, sluit niet meer bij een klik ernaast.
    private func markEngaged() {
        guard !embedded, !detached, !isLoading else { return }
        PanelStore.shared.markEngaged(PanelKind.compose(ref).id)
    }

    // MARK: Controle door Claude

    @ViewBuilder private var reviewSection: some View {
        switch reviewer.phase {
        case .idle:
            EmptyView()
        case .running:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Claude controleert…").thingsFont(.metadata).foregroundStyle(ThingsColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        case .failed(let message):
            Text(message)
                .thingsFont(.metadata)
                .foregroundStyle(ThingsColor.deadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
        case .done:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ClaudeSpark().frame(width: 13, height: 13)
                    Text(reviewer.issues.isEmpty ? "Geen opmerkingen" : "\(reviewer.issues.count) opmerking\(reviewer.issues.count == 1 ? "" : "en")")
                        .font(.werk(size: 12, weight: .semibold))
                        .foregroundStyle(ThingsColor.textPrimary)
                    Spacer()
                    if reviewer.issues.contains(where: { canApply($0) }) {
                        Button("Alles toepassen") {
                            for issue in reviewer.issues where canApply(issue) { apply(issue) }
                        }
                        .buttonStyle(.borderless)
                    }
                    Button { reviewer.reset() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                }
                ForEach(reviewer.issues) { issue in reviewRow(issue) }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ThingsColor.backgroundSidebar))
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }

    private func reviewRow(_ issue: ReviewIssue) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(issue.isLanguage ? "Taal" : "Inhoud")
                    .font(.werk(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(issue.isLanguage ? Color.fieldLabel : ThingsColor.accent))
                Text(issue.explanation)
                    .font(.werk(size: 12))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if canApply(issue) {
                    Button("Toepassen") { apply(issue) }
                        .buttonStyle(.borderless)
                }
                Button("Negeer") { reviewer.dismiss(issue) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            if !issue.quote.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(issue.quote)
                        .strikethrough(!issue.replacement.isEmpty)
                        .foregroundStyle(ThingsColor.textSecondary)
                    if !issue.replacement.isEmpty {
                        Image(systemName: "arrow.right").font(.werk(size: 9)).foregroundStyle(ThingsColor.textTertiary)
                        Text(issue.replacement).foregroundStyle(Color.green)
                    }
                }
                .font(.werk(size: 12))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 2)
            }
        }
    }

    private func canApply(_ issue: ReviewIssue) -> Bool {
        !issue.replacement.isEmpty && !issue.quote.isEmpty && bodyText.contains(issue.quote)
    }

    /// Vervangt het aangewezen stuk (de eerste keer dat het voorkomt) en haalt de opmerking weg.
    private func apply(_ issue: ReviewIssue) {
        if !rich.replaceFirst(issue.quote, with: issue.replacement) {
            guard let range = bodyText.range(of: issue.quote) else { return }
            bodyBinding.wrappedValue = bodyText.replacingCharacters(in: range, with: issue.replacement)
        }
        reviewer.dismiss(issue)
    }

    private func acceptSuggestion() -> Bool {
        guard let activeSuggestion else { return false }
        let current = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty {
            bodyBinding.wrappedValue = activeSuggestion
        } else if !rich.append("\n\n" + activeSuggestion) {
            bodyBinding.wrappedValue = bodyText + "\n\n" + activeSuggestion
        }
        suggestionDismissed = true
        onSuggestionDone?()
        return true
    }

    private func dismissSuggestion() {
        suggestionDismissed = true
        onSuggestionDone?()
    }

    // MARK: Onderkant

    /// Onderaan een antwoord in een gesprek; in een eigen venster staat de inhoud bovenaan (`framedLayout`).
    private var footer: some View {
        footerContent
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .overlay(alignment: .top) {
                // Vast onder in het venster: een lijn over de hele breedte.
                Rectangle()
                    .fill(pinsFooter ? ThingsColor.separator : ThingsColor.separator.opacity(0.5))
                    .frame(height: pinsFooter ? 1 : 0.5)
                    .padding(.horizontal, pinsFooter ? 0 : 20)
            }
    }

    /// Bijlagen, foutmelding en de knoppen (bijlage, controleren, versturen …).
    private var footerContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !attachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(Array(attachments.enumerated()), id: \.offset) { index, file in
                            HStack(spacing: 4) {
                                Image(systemName: "paperclip")
                                Text(file.name).lineLimit(1)
                                Text(ByteCountFormatter.string(fromByteCount: Int64(file.data.count), countStyle: .file))
                                    .foregroundStyle(ThingsColor.textTertiary)
                                Button { attachments.remove(at: index) } label: { Image(systemName: "xmark") }
                                    .buttonStyle(.plain)
                                    .iconHover()
                            }
                            .thingsFont(.metadata)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(ThingsColor.backgroundSidebar))
                        }
                    }
                }
            }
            if let errorText {
                Text(errorText).thingsFont(.metadata).foregroundStyle(ThingsColor.deadline)
            }
            HStack(spacing: 12) {
                // Glas: knoppen met alleen een icoon (de naam bij aanwijzen), zoals bij een geopende mail.
                Button { importing = true } label: {
                    if glas { Image(systemName: "paperclip") } else { Label("Bijlage", systemImage: "paperclip") }
                }
                .help("Bijlage toevoegen")
                .accessibilityLabel("Bijlage")
                Toggle("Handtekening", isOn: $useSignature)
                    .toggleStyle(ThemedCheckboxStyle())
                    .disabled(signaturePreview == nil)
                if !Klantversie.aan {
                    Button {
                        reviewer.run(draft: bodyText, subject: subject, original: original)
                    } label: {
                        HStack(spacing: 5) {
                            ClaudeSpark().frame(width: 13, height: 13)
                            if !glas { Text("Controleer") }
                        }
                    }
                    .accessibilityLabel("Controleer")
                    .disabled(bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || reviewer.phase == .running)
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                    .help("Taal en inhoud laten controleren (⇧⌘K)")
                }
                if !Klantversie.aan, let source = ref.source, ref.mode != .forward {
                    MailTimerButton(threadID: source.threadID, subject: source.subject, senders: senders(of: source))
                }
                if !detached {
                    Button { detach() } label: { Image(systemName: "arrow.up.forward.square") }
                        .keyboardShortcut("o", modifiers: [.command, .shift])
                        .help("Loshalen in een eigen venster (⇧⌘O)")
                }
                if let onDiscard {
                    Button {
                        bodyBinding.wrappedValue = ""
                        attachments = []
                        discardDraft()
                        onDiscard()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .help("Concept verwijderen")
                }
                Spacer()
                Menu {
                    Button("Niet opvolgen") { followUpDays = nil }
                    ForEach([2, 3, 7, 14], id: \.self) { days in
                        Button(Self.followUpTitle(days)) { followUpDays = days }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Label(followUpDays.map { "Opvolgen · \(Self.followUpTitle($0))" } ?? "Opvolgen",
                              systemImage: "arrow.uturn.backward.circle")
                        Image(systemName: "chevron.down").font(.werk(size: 8, weight: .semibold))
                    }
                    .foregroundStyle(followUpDays == nil ? ThingsColor.textSecondary : ThingsColor.accent)
                    .glasMenuLabel()
                    .contentShape(Rectangle())
                }
                .themedMenu()
                .fixedSize()
                if isSending { ProgressView().controlSize(.small) }
                Button("Verstuur") { sendDirectly() }
                    .werkProminent()
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(isSending || isLoading)
                    .help("Versturen (⌘↩ of ⇧⌘D)")
                laterMenu
                // ⇧⌘D: hetzelfde, zoals in Mail.
                Button("") { sendDirectly() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(isSending || isLoading)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: Voorbereiden

    private func prepare() async {
        // Een bestaand concept geopend: wat er nu staat, staat al in Gmail.
        defer { if GmailDrafts.draft(for: ref.id) != nil, savedDraftSignature == nil { savedDraftSignature = draftSignature } }
        if let restored {
            restore(restored)
            return
        }
        fromAccount = ref.fromAccount ?? ref.source?.account ?? MailSettings.newMailAccount ?? gmail.activeAccount
            ?? accounts.first ?? ""
        if attachments.isEmpty { attachments = initialAttachments }
        guard let source = ref.source else {
            if let prefill = ref.prefill {
                toText = prefill.to
                ccText = prefill.cc
                bccText = prefill.bcc
                subject = prefill.subject
                if !prefill.body.isEmpty { bodyBinding.wrappedValue = prefill.body }
                showBcc = !prefill.bcc.isEmpty
            }
            if let files = ref.files, !files.isEmpty, attachments.isEmpty { addFiles(files, scoped: true) }
            if toText.isEmpty { takeFocus(.to) } else { focus = .body }
            return
        }
        isLoading = preloaded == nil
        defer { isLoading = false }
        gmail.note(account: source.account, forMessageID: source.messageID)
        gmail.note(account: source.account, forMessageID: source.threadID)
        do {
            let mail: MailContent
            if let preloaded {
                mail = preloaded
            } else {
                let raw = try await gmail.rawMessageData(id: source.messageID)
                mail = await Task.detached(priority: .userInitiated) { MailContentParser.parse(raw) }.value
            }
            original = mail
            subject = ReplyBuilder.subject(mail.subject.isEmpty ? source.subject : mail.subject, forward: ref.mode == .forward)
            if ref.mode == .forward, attachments.isEmpty {
                // Doorsturen: de bijlagen van de oorspronkelijke mail gaan mee (zolang ze samen binnen de grens passen).
                var total = 0
                for file in mail.files where total + file.data.count <= Self.maxAttachmentBytes {
                    attachments.append(file)
                    total += file.data.count
                }
                if attachments.count < mail.files.count {
                    errorText = "Niet alle bijlagen passen in één mail (maximaal \(Self.maxAttachmentBytes / 1_000_000) MB); de grootste zijn weggelaten."
                }
            }
            if isReply {
                let recipients = ReplyBuilder.recipients(from: mail.from, replyTo: mail.replyTo, to: mail.to, cc: mail.cc,
                                                         replyingAs: fromAccount, myAddresses: gmail.accounts,
                                                         replyAll: ref.mode == .replyAll)
                // Een naam met een komma erin tussen aanhalingstekens: anders valt hij in het veld in twee stukken.
                toText = recipients.to.map(AddressSuggestions.fieldString).joined(separator: ", ")
                ccText = recipients.cc.map(AddressSuggestions.fieldString).joined(separator: ", ")
            }
            // Een concept dat verder geschreven wordt: zijn eigen ontvangers en onderwerp.
            if let prefill = ref.prefill {
                toText = prefill.to
                ccText = prefill.cc
                bccText = prefill.bcc
                if !prefill.subject.isEmpty { subject = prefill.subject }
                showBcc = !prefill.bcc.isEmpty
            }
            if isReply { focus = .body } else { takeFocus(.to) }
        } catch {
            errorText = "Oorspronkelijke mail ophalen mislukt: \(error.localizedDescription)"
            subject = ReplyBuilder.subject(source.subject, forward: ref.mode == .forward)
        }
    }

    // MARK: Bijlagen

    /// Na elkaar, zodat de volgorde blijft zoals gekozen.
    private func addFiles(_ urls: [URL], scoped: Bool = false) {
        Task { @MainActor in
            for url in urls { await addFile(url, scoped: scoped) }
        }
    }

    private func addFile(_ url: URL, scoped: Bool) async {
        // Lezen buiten de hoofdthread: een groot bestand, of een dat iCloud nog moet ophalen, liet het venster hangen.
        let read = await Task.detached(priority: .userInitiated) { () -> Data? in
            let access = scoped ? url.startAccessingSecurityScopedResource() : false
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: url)
        }.value
        guard let data = read else {
            errorText = "\(url.lastPathComponent) kon niet worden gelezen."
            return
        }
        guard totalAttachmentBytes + data.count <= Self.maxAttachmentBytes else {
            errorText = "Bijlagen mogen samen niet groter zijn dan \(Self.maxAttachmentBytes / 1_000_000) MB."
            return
        }
        let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        attachments.append(MailAttachment(name: url.lastPathComponent, mediaType: type, data: data))
        errorText = nil
    }

    // MARK: Concept in Gmail

    /// Alles wat in het concept komt; verandert dit, dan wordt het concept even later opnieuw bewaard.
    private var draftSignature: String {
        [fromAccount, toText, ccText, bccText, subject, bodyText, useSignature ? "1" : "0",
         attachments.map { "\($0.name):\($0.data.count)" }.joined(separator: ",")].joined(separator: "\u{1F}")
    }

    /// Er staat iets in om te bewaren (een leeg antwoord niet).
    private var hasDraftContent: Bool {
        !bodyText.replacingOccurrences(of: "\u{FFFC}", with: "x").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !attachments.isEmpty
    }

    /// Bewaart het concept in Gmail, na wat er al aan het bewaren is (nooit twee tegelijk: anders twee concepten).
    private func saveDraftSoon() {
        guard !sent, !isSending, !isLoading, !fromAccount.isEmpty, hasDraftContent,
              draftSignature != savedDraftSignature else { return }
        let previous = draftSaveTask
        draftSaveTask = Task { @MainActor in
            await previous?.value
            await saveDraft()
        }
    }

    private func saveDraft() async {
        guard !sent, hasDraftContent else { return }
        let signature = draftSignature
        guard signature != savedDraftSignature else { return }
        var existing = GmailDrafts.draft(for: ref.id)
        // Een andere afzender: het concept stond in een andere mailbox.
        if let old = existing, old.account != fromAccount {
            await gmail.deleteDraft(id: old.id, account: old.account)
            GmailDrafts.set(nil, for: ref.id)
            existing = nil
        }
        let account = fromAccount
        guard let id = try? await gmail.saveDraft(raw: MailComposer.build(composedMail()), draftID: existing?.id,
                                                  threadID: threadIDForSending, account: account) else { return }
        if sent {
            // Intussen verstuurd: dit concept hoort er niet meer.
            await gmail.deleteDraft(id: id, account: account)
            return
        }
        GmailDrafts.set((id, account), for: ref.id)
        savedDraftSignature = signature
    }

    /// Verstuurd of weggegooid: het concept in Gmail weg (na een bewaarronde die nog bezig was).
    private func discardDraft() {
        let pending = draftSaveTask
        let refID = ref.id
        draftSaveTask = nil
        savedDraftSignature = nil
        Task { @MainActor in
            await pending?.value
            guard let draft = GmailDrafts.draft(for: refID) else { return }
            GmailDrafts.set(nil, for: refID)
            await GmailSession.shared.deleteDraft(id: draft.id, account: draft.account)
        }
    }

    // MARK: Loshalen

    /// Zet wat er staat over naar een eigen venster (bijvoorbeeld op een ander scherm) en sluit dit opstelblok.
    private func detach() {
        let draft = ComposeDraft(fromAccount: fromAccount, to: toText, cc: ccText, bcc: bccText, subject: subject,
                                 body: bodyText, attachments: attachments, useSignature: useSignature,
                                 showCc: showCc, showBcc: showBcc, original: original, bodyRich: rich.rtf())
        openWindow(value: DetachedCompose(ref: ref, draftID: ComposeDrafts.store(draft)))
        if embedded {
            bodyBinding.wrappedValue = ""
            attachments = []
            onDiscard?()
        } else {
            PanelStore.shared.close(.compose(ref))
        }
    }

    private func restore(_ draft: ComposeDraft) {
        fromAccount = draft.fromAccount
        toText = draft.to
        ccText = draft.cc
        bccText = draft.bcc
        subject = draft.subject
        bodyBinding.wrappedValue = draft.body
        if let rtf = draft.bodyRich { rich.load(rtf: rtf, text: draft.body) }
        attachments = draft.attachments
        useSignature = draft.useSignature
        showBcc = draft.showBcc
        original = draft.original
        if draft.to.isEmpty { takeFocus(.to) } else { focus = .body }
    }

    /// De cursor naar een veld, ook als een ander veld in het venster hem nog heeft (zoeken, een kaart) of het
    /// opstelblok nog binnenvouwt: eerst het venster vrijmaken, en kort daarna nog eens kijken.
    private func takeFocus(_ field: Field) {
        Task { @MainActor in
            for delay in [0, 150, 400] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                guard focus != field else { continue }
                // Alleen als de gebruiker intussen niet zelf een ander veld van dit blok koos.
                guard focus == nil else { return }
                NSApp.keyWindow?.makeFirstResponder(nil)
                focus = field
            }
        }
    }

    /// Afzenders van het gesprek, om bij de timer de klant te bepalen.
    private func senders(of source: MailRef) -> [String] {
        var list: [String] = []
        if let original { list.append(original.from) }
        if let address = source.fromAddress {
            list.append(MailAddress(name: source.fromName, address: address).displayString)
        }
        return list
    }

    // MARK: Versturen

    private static func followUpTitle(_ days: Int) -> String {
        switch days {
        case 7: "1 week"
        case 14: "2 weken"
        default: "\(days) dagen"
        }
    }

    // MARK: Later versturen

    private var laterMenu: some View {
        Menu {
            ForEach(SendLater.choices(now: Date()), id: \.date) { choice in
                Button(choice.title) { scheduleSend(at: choice.date) }
            }
            Divider()
            Button("Kies tijdstip…") {
                customTime = SendLater.choices(now: Date()).first?.date ?? Date()
                pickingTime = true
            }
        } label: {
            Image(systemName: "clock").glasMenuLabel(round: true)
        }
        .themedMenu()
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(isSending || isLoading)
        .help("Later versturen")
        .popover(isPresented: $pickingTime, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 12) {
                if ThemeStore.shared.look == .glas {
                    DateReel(date: $customTime, from: Date())
                } else {
                    DatePicker("Tijdstip", selection: $customTime, in: Date()...,
                               displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .environment(\.locale, Locale(identifier: "nl_NL"))
                }
                HStack {
                    Text(SendLater.label(customTime, now: Date()))
                        .font(.werk(size: 12, weight: .semibold))
                    Spacer()
                    Button("Annuleer") { pickingTime = false }
                    Button("Plan") {
                        pickingTime = false
                        scheduleSend(at: customTime)
                    }
                    .werkProminent()
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(14)
        }
    }

    /// De mail gaat op het tijdstip weg vanaf deze Mac (`ScheduledSend`); het concept in Gmail verdwijnt nu al.
    private func scheduleSend(at date: Date) {
        guard !isSending, !isLoading, validate() else { return }
        var mail = composedMail()
        mail.date = date
        let recipients = (mail.to + mail.cc + mail.bcc).map { $0.name ?? $0.address }.joined(separator: ", ")
        ScheduledSend.shared.add(ScheduledMail(raw: MailComposer.build(mail), threadID: threadIDForSending,
                                               account: fromAccount, sendAt: date, subject: subject,
                                               recipients: recipients, followUpDays: followUpDays,
                                               replyThreadID: isReply ? ref.source?.threadID : nil))
        sent = true
        discardDraft()
        followUpDays = nil
        appState.announce("Mail gepland: \(SendLater.label(date, now: Date()))")
        closeAfterSend(flies: false)
    }

    /// `flies`: echt verstuurd (niet gepland); in Glas vertrekt het opstelvlak dan als vlucht, vastgelegd voor het
    /// leeg of weg is.
    private func closeAfterSend(flies: Bool) {
        if flies { SendFlight.start(from: flightSource.view, cornerRadius: embedded ? 18 : detached ? 10 : 22) }
        if embedded {
            bodyBinding.wrappedValue = ""
            attachments = []
            onSent?()
        } else if detached {
            onSent?()
        } else {
            PanelStore.shared.closeAfterSending(id: PanelKind.compose(ref).id)
        }
    }

    private func sendDirectly() {
        guard !isSending, !isLoading, validate() else { return }
        Task { await send() }
    }

    private func validate() -> Bool {
        errorText = nil
        let to = MailAddress.parse(toText), cc = MailAddress.parse(ccText), bcc = MailAddress.parse(bccText)
        let invalid = to.invalid + cc.invalid + bcc.invalid
        if let first = invalid.first {
            errorText = "Dit is geen geldig e-mailadres: \(first)"
        } else if to.valid.isEmpty && cc.valid.isEmpty && bcc.valid.isEmpty {
            errorText = "Vul minstens één ontvanger in."
        } else if fromAccount.isEmpty {
            errorText = "Er is geen mailbox om vanaf te versturen."
        } else {
            return true
        }
        return false
    }

    /// De mail zoals hij nu is ingevuld: om te versturen, en om als concept in Gmail te bewaren.
    private func composedMail() -> ComposedMail {
        let to = MailAddress.parse(toText).valid, cc = MailAddress.parse(ccText).valid, bcc = MailAddress.parse(bccText).valid
        let name = MailSignatures.senderName(for: fromAccount).flatMap { $0.isEmpty ? nil : $0 }
        // Afbeeldingen in de tekst gaan als cid-bijlage mee; in de tekstversie staan ze niet.
        let plain = bodyText.replacingOccurrences(of: "\u{FFFC}", with: "")
        var mail = ComposedMail(from: MailAddress(name: name, address: fromAccount), subject: subject, bodyText: plain)
        let content = rich.content()
        mail.bodyHTML = content?.html
        mail.inlineImages = content?.images ?? []
        mail.to = to
        mail.cc = cc
        mail.bcc = bcc
        mail.attachments = attachments
        if useSignature, let signature = MailSignatures.html(for: fromAccount) {
            mail.signatureHTML = signature
            mail.signatureImage = MailSignatures.logo(for: fromAccount)
        }
        if let original, !original.quotableText.isEmpty {
            mail.quote = original.quotableText
            mail.quoteIntro = ReplyBuilder.quoteIntro(date: original.date, from: original.from, forward: ref.mode == .forward,
                                                      subject: original.subject)
            // De mail zelf met opmaak en afbeeldingen (zoals hij onder de tekst staat), als dat samen met de bijlagen
            // binnen de grens blijft; anders de tekst.
            if let html = original.forwardHTML {
                let imageBytes = original.forwardImages.reduce(0) { $0 + $1.data.count }
                if totalAttachmentBytes + imageBytes <= Self.maxAttachmentBytes {
                    mail.quoteHTML = html
                    mail.inlineImages += original.forwardImages
                }
            }
        }
        if isReply, let original {
            mail.inReplyTo = original.messageID
            mail.references = ReplyBuilder.references(old: original.references, messageID: original.messageID)
        }
        return mail
    }

    /// Een gesprek bestaat alleen in de mailbox waar het in staat.
    private var threadIDForSending: String? {
        isReply && ref.source?.account == fromAccount ? ref.source?.threadID : nil
    }

    private func send() async {
        let mail = composedMail()
        let threadID = threadIDForSending

        isSending = true
        defer { isSending = false }
        do {
            let sentThread = try await gmail.send(raw: MailComposer.build(mail), threadID: threadID, account: fromAccount)
            sent = true
            discardDraft()
            // Een antwoord in het gesprek van een kaart: die wacht nu op de klant.
            let waiting = isReply ? ref.source.flatMap { WaitingWatcher.shared.didReply(threadID: $0.threadID) } : nil
            var message = waiting.map { "Mail verzonden · kaart naar \($0)" } ?? "Mail verzonden"
            if let days = followUpDays, let sentThread {
                let due = Date().addingTimeInterval(Double(days) * 86_400)
                FollowUpStore.shared.add(threadID: sentThread, account: fromAccount, subject: subject, kind: .noReply, due: due)
                message += " · opvolgen \(DutchDate.weekdayAndDay(due))"
                followUpDays = nil
            }
            // Antwoord of doorgestuurd: 4 seconden lang archiveert Enter het gesprek.
            if ref.source != nil, archivesOnSend {
                appState.announce(message + " · gearchiveerd")
            } else if let source = ref.source {
                SendFollowUp.offerArchive(source, message: message, appState: appState)
            } else {
                appState.announce(message)
            }
            closeAfterSend(flies: true)
        } catch {
            errorText = "Versturen mislukt: \(error.localizedDescription)"
        }
    }
}

// MARK: - Los venster

/// Wat er in een opstelblok stond op het moment van loshalen.
struct ComposeDraft {
    var fromAccount: String
    var to: String
    var cc: String
    var bcc: String
    var subject: String
    var body: String
    var attachments: [MailAttachment]
    var useSignature: Bool
    var showCc: Bool
    var showBcc: Bool
    var original: MailContent?
    /// De tekst met opmaak (RTF), zodat die meegaat naar het eigen venster.
    var bodyRich: Data? = nil
}

/// Het Gmail-concept bij een opstelblok, op het id van zijn `ComposeRef`: zo blijft het bij hetzelfde concept als het
/// blok opnieuw wordt opgebouwd (andere mail in de mailmodus en terug, loshalen in een eigen venster).
@MainActor
enum GmailDrafts {
    private static var drafts: [UUID: (id: String, account: String)] = [:]

    static func draft(for ref: UUID) -> (id: String, account: String)? { drafts[ref] }

    static func set(_ draft: (id: String, account: String)?, for ref: UUID) {
        drafts[ref] = draft
    }
}

/// Concepten die naar een eigen venster gaan (een venster krijgt alleen een id mee).
@MainActor
enum ComposeDrafts {
    private static var drafts: [UUID: ComposeDraft] = [:]

    static func store(_ draft: ComposeDraft) -> UUID {
        let id = UUID()
        drafts[id] = draft
        return id
    }

    static func draft(_ id: UUID) -> ComposeDraft? { drafts[id] }
    static func remove(_ id: UUID) { drafts[id] = nil }
}

struct DetachedCompose: Codable, Hashable {
    var ref: ComposeRef
    var draftID: UUID
}

/// Een losgehaald opstelvenster; sluit na versturen of weggooien.
struct DetachedComposeWindow: View {
    let value: DetachedCompose
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ComposeView(ref: value.ref,
                    onSent: {
                        DuoWindowFold.shared.markSending()
                        dismiss()
                    },
                    onDiscard: { dismiss() },
                    detached: true, restored: ComposeDrafts.draft(value.draftID))
            .frame(minWidth: 520, minHeight: 420)
            .background(DuoWindowHook().frame(width: 0, height: 0))
            .onDisappear { ComposeDrafts.remove(value.draftID) }
    }
}

/// De onderste regel van een antwoord in een gesprek (`ComposeView.pinsFooter`): het gesprek zet hem vast onder in het
/// venster in plaats van onder de tekst.
struct ComposeFooterBox {
    let view: AnyView
}

struct ComposeFooterKey: PreferenceKey {
    static var defaultValue: ComposeFooterBox? { nil }

    static func reduce(value: inout ComposeFooterBox?, nextValue: () -> ComposeFooterBox?) {
        value = value ?? nextValue()
    }
}

private extension View {
    /// Een witte kaart met rand op de vensterkleur, zoals de mails in het losse mailvenster.
    func mailCard() -> some View {
        let radius: CGFloat = ThemeStore.shared.look == .glas ? 18 : 10
        return background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(ThingsColor.mailPaper))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(ThingsColor.separator))
    }
}
