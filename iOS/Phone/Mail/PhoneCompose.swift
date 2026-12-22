import SwiftData
import SwiftUI
import WerkbankCore

/// Wat er opgesteld wordt: een nieuwe mail, een antwoord (aan de afzender of allen) of doorsturen.
struct PhoneComposeRequest: Identifiable {
    enum Mode { case new, reply, replyAll, forward }

    var id = UUID()
    var mode: Mode
    var account: String?
    var threadID: String?
    var source: GmailThreadMessage?
    var content: MailContent?
    var to: String = ""
    var subject: String = ""
    /// Tekst om mee te beginnen (het concept van Claude).
    var body: String = ""
    var cc: String = ""
    /// Een concept uit Gmail: het bericht-id en de mailbox, om het na het versturen weg te gooien.
    var draftID: String?
    var draftAccount: String?
    /// De References van het concept (een concept-antwoord blijft in het gesprek).
    var draftReferences: String = ""
    /// Terug na ongedaan maken: alle velden zoals ze waren, niets opnieuw invullen.
    var restored = false
    /// Afbeeldingen uit ingevoegde snippets (ook terug na ongedaan maken).
    var snippetImages: [PhoneSnippetImage] = []
}

/// Een afbeelding uit een snippet: in de tekst staat op haar plek een merkteken (`[afbeelding 1]`); bij versturen komt
/// de afbeelding daar. Haal je het merkteken weg, dan gaat ze niet mee.
struct PhoneSnippetImage {
    let marker: String
    let attachment: MailAttachment
    /// In punten: de grootte waarop ze in de snippet stond.
    let width: Double?
    let preview: UIImage?
}

/// Opstellen: van welke mailbox, aan, cc, onderwerp (icoon), tekst; bij beantwoorden het origineel ingeklapt eronder.
/// Handtekening en afzendernaam komen uit de voorkeuren van de Mac (via iCloud).
struct PhoneComposeView: View {
    let request: PhoneComposeRequest
    @Environment(\.dismiss) private var systemDismiss
    /// In `phFlipCover`: de kaart klapt terug in plaats van weg te schuiven.
    @Environment(\.phClose) private var phClose

    private func dismiss() {
        if let phClose { phClose() } else { systemDismiss() }
    }
    @Environment(AppState.self) private var appState
    private let gmail = PhoneGmail.shared

    @State private var from = ""
    @State private var to = ""
    @State private var cc = ""
    @State private var showCc = false
    @State private var subject = ""
    @State private var bodyText = ""
    /// Waar de cursor in de tekst staat (voor snippets: `/` en een zoekwoord).
    @State private var selection: TextSelection?
    /// De snippets van de Mac (via iCloud).
    @Query(sort: \MailSnippet.title) private var snippets: [MailSnippet]
    @State private var snippetImages: [PhoneSnippetImage] = []
    @State private var showQuote = false
    @State private var error: String?
    /// Het concept in Gmail (elke 10 seconden bijgewerkt) en wat er toen in stond.
    @State private var draft: (id: String, account: String)?
    @State private var savedDraft: String?
    @State private var draftTask: Task<Void, Never>?
    @State private var sent = false
    @FocusState private var focus: Field?

    private enum Field { case to, cc, subject, body }

    var body: some View {
        VStack(spacing: 0) {
            if Ph.isGlas { glasHeader } else { header }
            ScrollView {
                VStack(spacing: 10) {
                    fields
                    bodyCard
                    if let error {
                        Text(error).font(Ph.text(13)).foregroundStyle(Ph.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, Ph.isGlas ? 16 : 12)
                .padding(.top, Ph.isGlas ? 8 : 0)
                .padding(.bottom, 20)
            }
            .safeAreaInset(edge: .bottom) { snippetResults }
        }
        .phSheet()
        .tint(Ph.isGlas ? Ph.lime : nil)
        .onAppear(perform: prefill)
        // Wat je typt staat elke 10 seconden als concept in Gmail (ook op de Mac of in een andere mailapp te openen).
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                saveDraftSoon()
            }
        }
        // Dicht zonder versturen (annuleren, wegvegen): wat er staat blijft als concept.
        .onDisappear { saveDraftSoon() }
        .interactiveDismissDisabled(!bodyText.isEmpty)
    }

    // MARK: Kop

    private var title: String {
        switch request.mode {
        case .new: "Nieuwe mail"
        case .reply, .replyAll: "Antwoord"
        case .forward: "Doorsturen"
        }
    }

    /// Glas: kruisje links en versturen rechts in de kop, zodat de tekst alle ruimte eronder heeft.
    private var glasHeader: some View {
        let ready = !MailAddress.parse(to).valid.isEmpty
        return HStack(spacing: PhSize.gap) {
            Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)) }
                .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                .accessibilityLabel("Annuleer")
            Spacer(minLength: 8)
            Button(action: send) { Image(systemName: "arrow.up") }
                .buttonStyle(PhActionCircleStyle(enabled: ready, size: PhSize.rowSmall))
                .disabled(!ready)
                .accessibilityLabel("Verstuur")
        }
        .overlay {
            Text(title).font(Ph.text(PhSize.title, .semibold)).foregroundStyle(Ph.ink)
                .lineLimit(1).allowsHitTesting(false).accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, PhSize.pad)
        .padding(.top, 22)
        .padding(.bottom, 10)
    }

    private var header: some View {
        HStack {
            Button(Ph.caps("ANNULEER")) { dismiss() }
                .font(Ph.text(12, .semibold))
                .phTracking(1.6)
                .foregroundStyle(Ph.ink2)
                .frame(height: 44)
            Spacer()
            Text(title.phCaps).font(Ph.poster(28)).foregroundStyle(Ph.ink)
            Spacer()
            Button(Ph.caps("VERSTUUR")) { send() }
                .buttonStyle(PhPrimaryStyle(height: 40))
                .frame(width: 110)
                .disabled(MailAddress.parse(to).valid.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    // MARK: Velden

    private var fields: some View {
        VStack(spacing: 0) {
            PhFieldRow(label: "Van") {
                PhPickButton(choices: gmail.accounts.map { account in
                    PhChoice(title: gmail.displayName(account), isOn: account == from) { from = account }
                }) {
                    HStack(spacing: 6) {
                        // Glas: de naam van de mailbox zoals hij overal staat (geen hoofdletter erbij).
                        if Ph.isGlas {
                            Text(gmail.displayName(from)).font(.geist(PhSize.label, .semibold)).foregroundStyle(Ph.ink)
                        } else {
                            PhCaps(text: gmail.displayName(from), size: 12, color: Ph.ink)
                        }
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Ph.ink)
                    }
                    .padding(.horizontal, Ph.isGlas ? 14 : 10)
                    .frame(height: Ph.isGlas ? 36 : 30)
                    .phWell(Ph.band)
                }
                Spacer()
            }
            PhFieldRow(label: "Aan") {
                TextField("", text: $to)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .to)
                // Cc is pas te kiezen als je in Aan staat (Glas); anders altijd.
                if !showCc, !Ph.isGlas || focus == .to {
                    Button(Ph.caps("CC")) { showCc = true }
                        .font(Ph.text(11, .semibold))
                        .foregroundStyle(Ph.ink2)
                }
            }
            if focus == .to { PhoneAddressSuggestions(text: $to) }
            if showCc {
                PhFieldRow(label: "Cc") {
                    TextField("", text: $cc)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .cc)
                }
                if focus == .cc { PhoneAddressSuggestions(text: $cc) }
            }
            PhFieldRow(label: "Onderwerp") {
                TextField("", text: $subject)
                    .font(Ph.text(15, .semibold))
                    .focused($focus, equals: .subject)
            }
        }
        .font(Ph.text(15))
        .foregroundStyle(Ph.ink)
        .phFieldCard()
    }

    private var bodyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextEditor(text: $bodyText, selection: $selection)
                .font(Ph.mail(16))
                .foregroundStyle(Ph.ink)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 220)
                // Een tekstvak springt zelf vijf punten in; dat halen we eraf.
                .padding(.horizontal, Ph.isGlas ? -5 : 0)
                .focused($focus, equals: .body)
            snippetThumbnails
            if let signature = signatureText, !signature.isEmpty {
                Text(signature)
                    .font(Ph.text(13))
                    .foregroundStyle(Ph.ink2)
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { PhRect().fill(Ph.hair).frame(height: 1) }
            }
            if let content = request.content, request.mode != .new {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { showQuote.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: showQuote ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .bold))
                        PhCaps(text: "Origineel", size: 11)
                        Spacer()
                    }
                    .frame(minHeight: 36)
                }
                .buttonStyle(.plain)
                if showQuote {
                    // Glas, donker: het lichte papier vult het hele vak.
                    PhoneMailWebView(html: content.displayHTML)
                        .padding(Ph.isGlas && Ph.isDark ? 0 : 6)
                        .phWell(Ph.paper)
                        .clipShape(PhRect(radius: 22))
                }
                if request.mode == .forward, !content.files.isEmpty {
                    ForEach(Array(content.files.enumerated()), id: \.offset) { _, file in
                        HStack(spacing: 8) {
                            Image(systemName: "paperclip")
                            Text(file.name).lineLimit(1)
                            Spacer()
                        }
                        .font(Ph.text(13))
                        .foregroundStyle(Ph.ink)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 36)
                        .phWell(Ph.paper)
                    }
                }
            }
        }
        // Glas: de tekst begint op dezelfde lijn als de veldnamen erboven.
        .padding(.vertical, 14)
        .padding(.horizontal, Ph.isGlas ? 20 : 14)
        .phCard()
    }

    // MARK: Snippets

    /// Het stuk `/zoekwoord` vóór de cursor, als je in de tekst een snippet zoekt.
    private var snippetRange: Range<String.Index>? {
        guard focus == .body, !snippets.isEmpty, case .selection(let range)? = selection?.indices, range.isEmpty,
              let cursor = range.lowerBound.samePosition(in: bodyText) else { return nil }
        return SnippetSearch.trigger(in: bodyText, cursor: cursor)
    }

    /// De treffers boven het toetsenbord: titel en een regel inhoud, de zoektekst gemarkeerd. Tik: invoegen in plaats
    /// van `/zoekwoord` (als tekst; opmaak en afbeeldingen van de snippet gaan op de iPhone niet mee).
    @ViewBuilder private var snippetResults: some View {
        if let range = snippetRange {
            let query = String(bodyText[range].dropFirst())
            let found = SnippetSearch.matches(query, titles: snippets.map(\.title), texts: snippets.map(\.plainText))
                .prefix(4).map { snippets[$0] }
            if !found.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(found.enumerated()), id: \.offset) { index, snippet in
                        if index > 0 { PhRect().fill(Ph.hair).frame(height: 1) }
                        Button { insert(snippet, replacing: range) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(marked(snippet.title, query)).font(Ph.text(15, .semibold)).foregroundStyle(Ph.ink)
                                Text(marked(SnippetSearch.excerpt(snippet.plainText, around: query), query))
                                    .font(Ph.text(13)).foregroundStyle(Ph.ink2)
                            }
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                            .contentShape(PhRect())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .phCard()
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
        }
    }

    private func insert(_ snippet: MailSnippet, replacing range: Range<String.Index>) {
        let text = snippetText(snippet)
        let offset = bodyText.distance(from: bodyText.startIndex, to: range.lowerBound) + text.count
        bodyText.replaceSubrange(range, with: text)
        selection = TextSelection(insertionPoint: bodyText.index(bodyText.startIndex, offsetBy: min(offset, bodyText.count)))
    }

    /// De tekst van een snippet, met op de plek van elke afbeelding een merkteken (de afbeelding in `snippetImages`).
    private func snippetText(_ snippet: MailSnippet) -> String {
        let options: [[NSAttributedString.DocumentReadingOptionKey: Any]] = [[.documentType: NSAttributedString.DocumentType.rtfd],
                                                                             [.documentType: NSAttributedString.DocumentType.rtf]]
        guard let rich = options.lazy.compactMap({ try? NSAttributedString(data: snippet.content, options: $0, documentAttributes: nil) }).first
        else { return snippet.plainText }
        var widths = RTFImageSizes.sizes(in: snippet.content).map(\.width)[...]
        let text = NSMutableAttributedString(attributedString: rich)
        var found: [(NSRange, PhoneSnippetImage?)] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let attachment = value as? NSTextAttachment else { return }
            let width = widths.popFirst()
            guard let data = attachment.fileWrapper?.regularFileContents ?? attachment.contents,
                  let image = Self.mailImage(data, name: attachment.fileWrapper?.preferredFilename) else {
                return found.append((range, nil))
            }
            let number = snippetImages.count + found.filter { $0.1 != nil }.count + 1
            found.append((range, PhoneSnippetImage(marker: "[afbeelding \(number)]", attachment: image, width: width,
                                                   preview: UIImage(data: image.data))))
        }
        for (range, image) in found.reversed() {
            text.replaceCharacters(in: range, with: image?.marker ?? "")
        }
        snippetImages += found.compactMap(\.1)
        return text.string.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// PNG, JPEG en GIF zoals ze zijn; iets anders (TIFF van de Mac) als PNG.
    private static func mailImage(_ data: Data, name: String?) -> MailAttachment? {
        let base = name.map { ($0 as NSString).deletingPathExtension }.flatMap { $0.isEmpty ? nil : $0 } ?? "afbeelding"
        let id = "snippet-\(UUID().uuidString)@werkbank"
        if data.starts(with: [0xFF, 0xD8]) {
            return MailAttachment(name: base + ".jpg", mediaType: "image/jpeg", data: data, contentID: id, isInline: true)
        }
        if data.starts(with: [0x47, 0x49, 0x46]) {
            return MailAttachment(name: base + ".gif", mediaType: "image/gif", data: data, contentID: id, isInline: true)
        }
        let png = data.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? data : UIImage(data: data)?.pngData()
        return png.map { MailAttachment(name: base + ".png", mediaType: "image/png", data: $0, contentID: id, isInline: true) }
    }

    /// De afbeeldingen waarvan het merkteken nog in de tekst staat.
    private var usedSnippetImages: [PhoneSnippetImage] {
        snippetImages.filter { bodyText.contains($0.marker) }
    }

    @ViewBuilder private var snippetThumbnails: some View {
        let images = usedSnippetImages
        if !images.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(images, id: \.marker) { image in
                        VStack(alignment: .leading, spacing: 4) {
                            if let preview = image.preview {
                                Image(uiImage: preview).resizable().aspectRatio(contentMode: .fit).frame(height: 64)
                                    .overlay(PhRect().strokeBorder(Ph.line))
                            }
                            PhCaps(text: String(image.marker.dropFirst().dropLast()), size: 10)
                        }
                    }
                }
            }
        }
    }

    /// De zoektekst als vlak in de accentkleur met inkt erop.
    private func marked(_ text: String, _ query: String) -> AttributedString {
        var attributed = AttributedString(text)
        if let hit = SnippetSearch.find(query, in: text),
           let lower = AttributedString.Index(hit.lowerBound, within: attributed),
           let upper = AttributedString.Index(hit.upperBound, within: attributed) {
            attributed[lower..<upper].backgroundColor = Ph.lime
            attributed[lower..<upper].foregroundColor = Ph.onAccent
        }
        return attributed
    }

    // MARK: Invullen en versturen

    private var signatureHTML: String? {
        let all = UserDefaults.standard.dictionary(forKey: "mail.signatureHTML") as? [String: String] ?? [:]
        let value = all[from] ?? all[""]
        return value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? value : nil
    }

    /// De handtekening als tekst, om te zien wat er onder de mail komt.
    private var signatureText: String? {
        guard let html = signatureHTML else { return nil }
        let text = ContactCard.signatureText(html: html, subject: "")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var senderName: String? {
        let all = UserDefaults.standard.dictionary(forKey: "mail.senderName") as? [String: String] ?? [:]
        return [all[from], all[""]].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    }

    private func prefill() {
        from = request.account ?? UserDefaults.standard.string(forKey: "phone.mail.newFrom") ?? gmail.accounts.first ?? ""
        if !gmail.accounts.contains(from) { from = gmail.accounts.first ?? "" }
        to = request.to
        cc = request.cc
        showCc = !cc.isEmpty
        subject = request.subject
        bodyText = request.body
        snippetImages = request.snippetImages
        if request.restored {
            focus = .body
            return
        }
        if request.draftID != nil {
            bodyText = withoutSignature(bodyText)
            focus = .body
            return
        }
        guard let content = request.content else {
            focus = .to
            return
        }
        switch request.mode {
        case .new:
            focus = .to
        case .reply, .replyAll:
            let recipients = ReplyBuilder.recipients(from: content.from, replyTo: content.replyTo, to: content.to,
                                                     cc: content.cc, replyingAs: from, myAddresses: gmail.accounts,
                                                     replyAll: request.mode == .replyAll)
            to = recipients.to.map(display).joined(separator: ", ")
            cc = recipients.cc.map(display).joined(separator: ", ")
            showCc = !cc.isEmpty
            subject = ReplyBuilder.subject(content.subject, forward: false)
            focus = .body
        case .forward:
            subject = ReplyBuilder.subject(content.subject, forward: true)
            focus = .to
        }
    }

    /// Een concept van de Mac heeft de handtekening al onder de tekst; die komt er bij het versturen weer onder.
    private func withoutSignature(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let signature = signatureText, !signature.isEmpty, trimmed.hasSuffix(signature) else { return text }
        return String(trimmed.dropLast(signature.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func display(_ address: MailAddress) -> String {
        if let name = address.name, !name.isEmpty { return "\(name) <\(address.address)>" }
        return address.address
    }

    // MARK: Concept in Gmail

    private var draftSignature: String { [from, to, cc, subject, bodyText].joined(separator: "\u{1F}") }

    /// Bewaart het concept, na een bewaarronde die nog bezig is (nooit twee tegelijk: anders twee concepten).
    private func saveDraftSoon() {
        guard !sent, !from.isEmpty, !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              draftSignature != savedDraft else { return }
        let signature = draftSignature
        let (raw, threadID) = composed()
        let account = from
        let previous = draftTask
        draftTask = Task { @MainActor in
            await previous?.value
            var existing = draft
            // Geopend uit Concepten: dat concept bijwerken in plaats van een tweede te maken.
            if existing == nil, let message = request.draftID {
                let owner = request.draftAccount ?? account
                if let id = await gmail.draftID(messageID: message, account: owner) { existing = (id, owner) }
            }
            if let old = existing, old.account != account {
                await gmail.deleteDraft(id: old.id, account: old.account)
                existing = nil
            }
            guard !sent, let id = try? await gmail.saveDraft(raw, draftID: existing?.id, threadID: threadID,
                                                             account: account) else { return }
            draft = (id, account)
            savedDraft = signature
        }
    }

    /// Verstuurd: het concept weg (na een bewaarronde die nog bezig was).
    private func deleteDraft() {
        let pending = draftTask
        Task { @MainActor in
            await pending?.value
            if let draft { await gmail.deleteDraft(id: draft.id, account: draft.account) }
        }
    }

    /// Versturen gaat via de uitbak: het blad gaat meteen dicht, de mail gaat na een paar seconden weg (ongedaan maken
    /// kan tot dan).
    private func send() {
        let recipients = MailAddress.parse(to)
        let copies = MailAddress.parse(cc)
        guard !recipients.valid.isEmpty, recipients.invalid.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }),
              copies.invalid.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            error = "Controleer de adressen"
            return
        }
        let (raw, threadID) = composed()
        sent = true
        deleteDraft()
        var snapshot = request
        snapshot.id = UUID()
        snapshot.account = from
        snapshot.to = to
        snapshot.cc = cc
        snapshot.subject = subject
        snapshot.body = bodyText
        snapshot.snippetImages = snippetImages
        snapshot.restored = true
        let label = recipients.valid.first.map { (address: MailAddress) -> String in
            if let name = address.name, !name.isEmpty { return name }
            return address.address
        } ?? ""
        PhoneOutbox.shared.enqueue(raw: raw, threadID: threadID, account: from, request: snapshot, label: label)
        // In de vlucht valt de plof van Vouw op de drukgolf.
        let flies = PhSendFlight.start() && !UIAccessibility.isReduceMotionEnabled
        PhSounds.play(PhSounds.sent, after: flies ? Verzendpad.inslag - PhSounds.sentThump : 0)
        dismiss()
    }

    /// De mail zoals hij nu is (voor versturen en het concept); ongeldige adressen vallen weg.
    private func composed() -> (raw: Data, threadID: String?) {
        let recipients = MailAddress.parse(to)
        let copies = MailAddress.parse(cc)
        var mail = ComposedMail(from: MailAddress(name: senderName, address: from), subject: subject, bodyText: bodyText)
        mail.to = recipients.valid
        mail.cc = copies.valid
        mail.signatureHTML = signatureHTML
        if let logo = signatureLogo { mail.signatureImage = logo }
        var threadID: String?
        if request.mode == .new, request.draftID != nil, !request.draftReferences.isEmpty {
            let references = request.draftReferences
            mail.references = references
            mail.inReplyTo = references.split(separator: " ").last.map(String.init)
            threadID = request.threadID
        }
        let images = usedSnippetImages
        if !images.isEmpty {
            mail.bodyHTML = MailComposer.paragraphs(bodyText, images: images.map {
                ($0.marker, $0.attachment.contentID ?? "", $0.width)
            })
            mail.bodyText = images.reduce(bodyText) { $0.replacingOccurrences(of: $1.marker, with: "") }
        }
        if let content = request.content, request.mode != .new {
            let forward = request.mode == .forward
            mail.quote = content.quotableText
            mail.quoteIntro = ReplyBuilder.quoteIntro(date: content.date, from: content.from, forward: forward,
                                                      subject: content.subject)
            mail.quoteHTML = content.forwardHTML
            mail.inlineImages = content.forwardImages
            if forward {
                mail.attachments = content.files
            } else {
                mail.inReplyTo = content.messageID.isEmpty ? nil : content.messageID
                mail.references = ReplyBuilder.references(old: content.references, messageID: content.messageID)
                threadID = request.threadID
            }
        }
        mail.inlineImages += images.map(\.attachment)
        return (MailComposer.build(mail), threadID)
    }

    private var signatureLogo: MailAttachment? {
        let all = UserDefaults.standard.dictionary(forKey: "mail.signatureLogo") as? [String: Data] ?? [:]
        guard let data = all[from] ?? all[""] else { return nil }
        let isJPEG = data.starts(with: [0xFF, 0xD8])
        return MailAttachment(name: isJPEG ? "logo.jpg" : "logo.png", mediaType: isJPEG ? "image/jpeg" : "image/png",
                              data: data)
    }
}
