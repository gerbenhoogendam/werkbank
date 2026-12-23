import AppKit
import SwiftData
import SwiftUI
import WebKit
import WerkbankCore

/// Wat een mailpaneel nodig heeft om zijn gesprek op te halen.
struct MailRef: Codable, Hashable {
    var messageID: String
    var threadID: String
    var subject: String
    var fromName: String?
    var fromAddress: String?
    /// De mailbox waaruit de mail komt; het paneel kan intussen naar een andere zijn geschakeld.
    var account: String?
    /// Meteen een analyse door Claude starten van deze mail (slepen naar het Claude-icoon, knop in de lijst).
    var analyze = false
    /// Een andere mail van het gesprek die open moet en in beeld (aangeklikt onder een opengeklikt gesprek in de lijst).
    var focus: String?

    @MainActor
    init(message: GmailMessageSummary) {
        messageID = message.id
        threadID = message.threadID
        subject = message.subject
        fromName = message.fromName
        fromAddress = message.fromAddress
        account = GmailSession.shared.account(for: message.id)
    }

    init(messageID: String, threadID: String, subject: String, fromName: String? = nil, fromAddress: String? = nil,
         account: String?, analyze: Bool = false) {
        self.messageID = messageID
        self.threadID = threadID
        self.subject = subject
        self.fromName = fromName
        self.fromAddress = fromAddress
        self.account = account
        self.analyze = analyze
    }

    var summary: GmailMessageSummary {
        GmailMessageSummary(id: messageID, threadID: threadID, fromName: fromName, fromAddress: fromAddress, subject: subject)
    }
}

private let claudeTint = Color(red: 0.85, green: 0.47, blue: 0.34)

/// Een heel mailgesprek: alle mails als blokken, analyses van Claude ertussen en onderaan (of bovenaan) het antwoord.
/// Aan de drie streepjes bovenaan pak je het gesprek vast en sleep je het naar een kolom, de agenda of het Claude-icoon.
struct MailWindowView: View {
    @Environment(\.mailMode) private var mailModeStore
    let ref: MailRef
    /// In de mailmodus: alleen het gesprek (kop en knoppen staan in de mailmodus zelf).
    var embedded = false
    /// In een eigen venster (⌘O, `MailFileCommands`).
    var detached = false
    /// De mailmodus vraagt om een antwoord (toets R of het Claude-concept).
    var trigger: MailReplyTrigger?
    /// Mailmodus: na versturen wordt het gesprek gearchiveerd en opent de volgende mail.
    var onReplySent: (() -> Void)?
    /// Mailmodus: de gekozen mail is een concept; dat komt in het antwoordblok om verder te schrijven.
    var opensDraft = false
    /// Mailmodus: het concept is weggegooid (uit de lijst Concepten).
    var onDraftDiscarded: (() -> Void)?

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var closeWindow
    @Query(sort: \ColumnRecord.sortOrder) private var columnRecords: [ColumnRecord]
    @AppStorage(MailSettings.newestAtBottomKey) private var newestAtBottom = true

    private let gmail = GmailSession.shared

    @State private var model: MailThreadModel
    @State private var wasInList = false
    @State private var showTaskRow = false
    /// De regel voor een nieuwe aantekening staat open.
    @State private var addingNote = false
    @State private var taskTitle = ""
    @State private var minutesText = ""
    @State private var targetColumnID = BoardColumn.inboxID
    /// Op welke mail het antwoordblok antwoordt (en hoe).
    @State private var replyRef: ComposeRef?
    @State private var replyBody = ""
    /// Bijlagen voor het volgende antwoord (de uitnodiging bij Inplannen in de mailmodus).
    @State private var replyAttachments: [MailAttachment] = []
    /// Het conceptantwoord dat al is overgenomen of overgeslagen.
    @State private var usedDraftID: UUID?
    /// Een blok waar het gesprek naartoe moet scrollen (bijv. een net gestarte analyse).
    @State private var scrollTarget: String?
    /// De hoogte van de onderste regel van het antwoord, die vast onder in het venster staat: zoveel ruimte blijft er
    /// onder het gesprek, zodat het laatste stuk er niet achter verdwijnt.
    @State private var footerHeight: CGFloat = 0

    init(ref: MailRef, embedded: Bool = false, detached: Bool = false, trigger: MailReplyTrigger? = nil, opensDraft: Bool = false,
         onReplySent: (() -> Void)? = nil, onDraftDiscarded: (() -> Void)? = nil) {
        self.ref = ref
        self.embedded = embedded
        self.detached = detached
        self.trigger = trigger
        self.opensDraft = opensDraft
        self.onReplySent = onReplySent
        self.onDraftDiscarded = onDraftDiscarded
        _model = State(initialValue: MailThreadModel(ref: ref))
    }

    private var isBusy: Bool { gmail.busyMessageIDs.contains(ref.messageID) }

    /// Het Mail-paneel heeft geen mailmodus die om een antwoord vraagt: dan vragen de knoppen het zelf.
    @State private var ownTrigger = MailReplyTrigger()
    private var replyTrigger: MailReplyTrigger { trigger ?? ownTrigger }

    /// De nieuwste mail van de afzender (niet een eigen antwoord): daar staat de handtekening in.
    private var senderRef: MailRef {
        var sender = ref
        if let mail = model.mails.last(where: { !$0.isSent }) { sender.messageID = mail.id }
        return sender
    }

    private func analyzeNewest() {
        if let newest = model.mails.last, let block = model.analyze(messageID: newest.id) {
            scrollTarget = "analyse-\(block.id)"
        }
    }

    var body: some View {
        // Een mailpaneel (niet in de mailmodus, niet los) zakt bij archiveren in het water (`PanelStore`).
        content.waterSinkable(embedded || detached ? "" : PanelKind.mail(ref).id)
    }

    @ViewBuilder private var content: some View {
        VStack(spacing: 0) {
            if !embedded {
                grabber
                header
                notesRow
                if showTaskRow { taskRow }
                Rectangle().fill(ThingsColor.separator).frame(height: 1)
            } else {
                notesRow.padding(.top, 10)
            }
            conversation
        }
        .onChange(of: trigger?.noteRequest) { _, _ in addingNote = true }
        .onChange(of: trigger?.analyzeRequest) { _, _ in analyzeNewest() }
        .background(ThingsColor.backgroundContent)
        .task(id: ref.messageID) { await start() }
        // Mailmodus: een antwoord met tekst melden (dan archiveert een handeling het gesprek niet) en bewaren als deze
        // weergave weggaat, zodat het er weer staat als je terugkomt.
        .onChange(of: hasUnsentReply) { _, open in
            if embedded { mailModeStore.replyChanged(threadID: ref.threadID, open: open) }
        }
        .onDisappear {
            guard embedded else { return }
            let kept = hasUnsentReply
                ? replyRef.map { MailModeStore.KeptReply(ref: $0, body: replyBody, attachments: replyAttachments) }
                : nil
            mailModeStore.leaveReply(threadID: ref.threadID, keeping: kept)
        }
        // Begonnen aan een antwoord, analyse of taak: niet meer sluiten bij een klik ernaast.
        .onChange(of: replyRef) { _, new in if new != nil { markEngaged() } }
        .onChange(of: model.analyses.count) { _, _ in markEngaged() }
        .onChange(of: showTaskRow) { _, shown in if shown { markEngaged() } }
        // Is het gesprek gearchiveerd (of via slepen een kaart geworden en gearchiveerd), dan is dit paneel klaar.
        .onChange(of: gmail.messages) { _, new in
            guard wasInList, !new.contains(where: { $0.threadID == ref.threadID }) else { return }
            // Net gesleept: het paneel staat nog onzichtbaar, dus valt er niets te zien zakken.
            if !detached, MailDragState.shared.isDragging {
                PanelStore.shared.closeMailInstantly(messageID: ref.messageID)
            } else {
                dismiss(archived: true)
            }
        }
    }

    /// `archived`: in Glas zonder vouw (het paneel zakt in het water, een los venster is meteen weg).
    private func dismiss(archived: Bool = false) {
        guard detached else {
            PanelStore.shared.closeMail(messageID: ref.messageID, archived: archived)
            return
        }
        if archived, ThemeStore.shared.look == .glas { DuoWindowFold.shared.skipFold() }
        closeWindow()
    }

    private func markEngaged() { PanelStore.shared.markEngaged(PanelKind.mail(ref).id) }

    /// Een antwoord met tekst of een bijlage dat nog niet verstuurd is.
    private var hasUnsentReply: Bool {
        replyRef != nil && (!replyBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !replyAttachments.isEmpty)
    }

    private func start() async {
        // Mailmodus: het antwoord dat nog openstond toen je wegging, weer neerzetten.
        if embedded, replyRef == nil, let kept = mailModeStore.takeKeptReply(threadID: ref.threadID) {
            replyAttachments = kept.attachments
            // Zonder opmaak bewaard: afbeeldingen in de tekst gaan niet mee (hun teken wel; dat eruit).
            replyBody = kept.body.replacingOccurrences(of: "\u{FFFC}", with: "")
            replyRef = kept.ref
        }
        taskTitle = ref.subject
        wasInList = gmail.messages.contains { $0.threadID == ref.threadID }
        // Mailmodus: niet tijdens het inschuiven (`ScreenSwap`), anders hapert dat.
        let slideEnd = mailModeStore.slideEnd.flatMap { $0 > .now ? $0 : nil }
        await model.load(notBefore: embedded ? slideEnd : ContinuousClock.now + .seconds(FoldSpeed.mailOpen.duration))
        if opensDraft, replyRef == nil { await openDraft() }
        // Geen antwoordblok vooraf: dat komt pas bij ⌘R, Beantwoorden, Allen of Doorsturen.
        if ref.analyze, ClaudeKeychain.read() != nil {
            let target = model.mails.contains { $0.id == ref.messageID } ? ref.messageID : (model.mails.last?.id ?? ref.messageID)
            if let block = model.analyze(messageID: target) { scrollTarget = "analyse-\(block.id)" }
        }
    }

    /// Een concept verder schrijven: zijn ontvangers, onderwerp, tekst (zonder het citaat; dat komt bij versturen weer
    /// uit de mail waarop het antwoordt) en bijlagen in het antwoordblok. Bewaren werkt hetzelfde concept in Gmail bij.
    private func openDraft() async {
        let account = gmail.account(for: ref.messageID) ?? ref.account ?? gmail.activeAccount ?? ""
        guard let raw = try? await gmail.rawMessageData(id: ref.messageID) else { return }
        let content = await Task.detached(priority: .userInitiated) { MailContentParser.parse(raw) }.value
        let draftID = await gmail.draftID(forMessageID: ref.messageID, account: account)
        let prefill = MailPrefill(to: content.to, cc: content.cc, subject: content.subject)
        // Een antwoord in een gesprek: op de nieuwste mail ervan; anders een nieuwe mail.
        var compose = model.mails.last.map { composeRef(.replyAll, for: $0) } ?? ComposeRef(mode: .new, source: nil)
        compose.prefill = prefill
        compose.fromAccount = account
        if let draftID { GmailDrafts.set((draftID, account), for: compose.id) }
        replyAttachments = content.files
        replyBody = QuoteSplitter.mainText(of: content)
        replyRef = compose
    }

    private func composeRef(_ mode: ComposeRef.Mode, for mail: ThreadMail) -> ComposeRef {
        let sender = MailAddress.parse(mail.from).valid.first
        let source = MailRef(messageID: mail.id, threadID: ref.threadID,
                             subject: mail.subject.isEmpty ? ref.subject : mail.subject,
                             fromName: sender?.name, fromAddress: sender?.address, account: ref.account)
        return ComposeRef(mode: mode, source: source)
    }

    // MARK: Greep

    private var grabber: some View {
        Image(systemName: "line.3.horizontal")
            .font(.werk(size: 15, weight: .semibold))
            .foregroundStyle(ThingsColor.textTertiary)
            .frame(width: 96, height: 24)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ThingsColor.backgroundSidebar))
            .overlay {
                MailGrabSource(subject: ref.subject, payload: dragPayload) {
                    MailDragState.shared.begin(account: ref.account ?? gmail.account(for: ref.messageID),
                                               onLoose: detached ? nil : { loosen(at: $0) })
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 6)
            .help("Pak vast en sleep naar een kolom, de agenda of het Claude-icoon; ergens anders loslaten: eigen venster (⌘O)")
            .accessibilityLabel("Sleep deze mail")
    }

    private var dragPayload: Data {
        let summary = ref.summary
        let payload = GmailDragPayload(messageID: summary.id, threadID: summary.threadID, subject: summary.subject)
        return (try? JSONEncoder().encode(payload)) ?? Data()
    }

    /// Losgelaten naast een doel: op die plek blijft de bubbel staan en daaruit groeit het losse venster; het paneel is
    /// meteen weg (het stond tijdens het slepen al onzichtbaar), zonder vouw.
    private func loosen(at point: NSPoint) {
        var loose = ref
        loose.analyze = false
        if let image = MailDragBubble.image(subject: ref.subject, scale: NSScreen.main?.backingScaleFactor ?? 2),
           let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            DuoWindowFold.shared.showBubble(cgImage, size: image.size, at: point)
        }
        openWindow(value: loose)
        PanelStore.shared.closeMailInstantly(messageID: ref.messageID)
        Task { @MainActor in
            // Het nieuwe venster bestaat pas een paar beelden later; daarna het greepje onder de muis.
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(25))
                guard let window = NSApp.keyWindow, window.identifier?.rawValue.hasPrefix("mail") == true else { continue }
                var origin = NSPoint(x: point.x - window.frame.width / 2, y: point.y + 20 - window.frame.height)
                if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame {
                    origin.x = min(max(origin.x, screen.minX), screen.maxX - window.frame.width)
                    origin.y = min(max(origin.y, screen.minY), screen.maxY - window.frame.height)
                }
                window.setFrameOrigin(origin)
                return
            }
        }
    }

    // MARK: Kop

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ref.subject.isEmpty ? "(geen onderwerp)" : ref.subject)
                .font(.werk(size: 17, weight: .semibold))
                .foregroundStyle(ThingsColor.textPrimary)
                .textSelection(.enabled)
                .padding(.trailing, 28)
            HStack(spacing: 10) {
                MailActionBar(disabled: isBusy,
                              archive: {
                                  // Eerst weg, daarna pas naar Gmail.
                                  gmail.note(account: ref.account, forMessageID: ref.threadID)
                                  dismiss(archived: true)
                                  Task { await gmail.archiveMessage(ref.summary, appState: appState) }
                              },
                              trash: {
                                  Task {
                                      gmail.note(account: ref.account, forMessageID: ref.threadID)
                                      if await gmail.trashBulk(threadIDs: [ref.threadID]).isEmpty {
                                          appState.showToast("Verwijderen mislukt", seconds: 4)
                                      } else {
                                          appState.announce("Mail in de prullenbak")
                                          dismiss()
                                      }
                                  }
                              },
                              reply: { replyTrigger.reply($0) },
                              note: { addingNote = true },
                              task: { withAnimation(.easeOut(duration: 0.15)) { showTaskRow.toggle() } },
                              claude: analyzeNewest,
                              contact: { ContactCapture.run(senderRef) })

                Spacer()
                if model.isLoading { ProgressView().controlSize(.small) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    /// Aantekeningen bij dit gesprek, voluit, en de regel voor een nieuwe.
    @ViewBuilder private var notesRow: some View {
        let notes = MailNotes.shared.notes(for: ref.threadID)
        if !notes.isEmpty || addingNote {
            VStack(alignment: .leading, spacing: 6) {
                MailNoteLines(notes: notes, collapsible: false, size: 12)
                if addingNote {
                    MailNoteField(threadID: ref.threadID, size: 12) { addingNote = false }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    private var taskRow: some View {
        HStack(spacing: 8) {
            TextField("Titel van de taak", text: $taskTitle)
                .textFieldStyle(.roundedBorder)
            TextField("0", text: $minutesText)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 44)
            Text("min")
                .thingsFont(.metadata)
                .foregroundStyle(ThingsColor.textSecondary)
            Picker("In kolom", selection: $targetColumnID) {
                ForEach(columnRecords) { Text($0.title).tag($0.key) }
            }
            .labelsHidden()
            .frame(maxWidth: 150)
            Button("Maak taak") {
                let column = columnRecords.first { $0.key == targetColumnID }?.column ?? .inbox
                let minutes = Int(minutesText.trimmingCharacters(in: .whitespaces)) ?? 0
                Task {
                    await gmail.createTask(from: ref.summary, title: taskTitle, minutes: minutes,
                                           column: column, context: context, appState: appState)
                    dismiss(archived: true)
                }
            }
            .werkProminent()
            .disabled(isBusy || taskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    // MARK: Gesprek

    private enum Entry: Identifiable {
        case mail(ThreadMail)
        case analysis(ThreadAnalysisBlock)

        var id: String {
            switch self {
            case .mail(let mail): "mail-\(mail.id)"
            case .analysis(let block): "analyse-\(block.id)"
            }
        }
    }

    /// Mails op volgorde, met elke analyse direct na de mail waar hij over gaat.
    private var entries: [Entry] {
        var result: [Entry] = []
        let known = Set(model.mails.map(\.id))
        for mail in model.mails {
            result.append(.mail(mail))
            for block in model.analyses.filter({ $0.anchorMessageID == mail.id }).sorted(by: { $0.createdAt < $1.createdAt }) {
                result.append(.analysis(block))
            }
        }
        for block in model.analyses where !known.contains(block.anchorMessageID) && !model.mails.isEmpty {
            result.append(.analysis(block))
        }
        return newestAtBottom ? result : result.reversed()
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    if let error = model.loadError {
                        Text(error)
                            .thingsFont(.notes)
                            .foregroundStyle(ThingsColor.deadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !newestAtBottom { replyBlock.id("reply") }
                    ForEach(entries) { entry in
                        switch entry {
                        case .mail(let mail):
                            ThreadMailCard(mail: mail,
                                           showsHistoryByDefault: model.mails.first?.id == mail.id,
                                           isExpanded: model.isExpanded(mail.id),
                                           onToggle: { model.toggle(mail.id) },
                                           onReply: { mode in
                                               replyAttachments = []
                                               replyRef = composeRef(mode, for: mail)
                                               withAnimation { proxy.scrollTo("reply", anchor: .center) }
                                           },
                                           onAnalyze: {
                                               if let block = model.analyze(messageID: mail.id) {
                                                   scrollTarget = "analyse-\(block.id)"
                                               }
                                           })
                                .id(entry.id)
                        case .analysis(let block):
                            ThreadAnalysisView(block: block,
                                               onAsk: { question in
                                                   markEngaged()
                                                   model.ask(question, in: block)
                                               },
                                               onInsert: insertIntoReply,
                                               onRemove: { model.remove(block) })
                                .id(entry.id)
                        }
                    }
                    if newestAtBottom { replyBlock.id("reply") }
                }
                // Ook leeg (tijdens het laden) over de hele breedte, anders is de grijze achtergrond een smal balkje.
                .frame(maxWidth: .infinity)
                .padding(14)
                .padding(.bottom, footerHeight)
            }
            .scrollIndicators(.never)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ThingsColor.backgroundSidebar)
            // De onderste regel van het antwoord (bijlage, opvolgen, versturen …) staat vast onder in het venster.
            .overlayPreferenceValue(ComposeFooterKey.self, alignment: .bottom) { box in
                if let box {
                    box.view
                        .background(ThingsColor.mailPaper)
                        .background {
                            GeometryReader { geometry in
                                Color.clear
                                    .onAppear { footerHeight = geometry.size.height }
                                    .onChange(of: geometry.size.height) { _, height in footerHeight = height }
                            }
                        }
                        .onDisappear { footerHeight = 0 }
                }
            }
            .background {
                // ⌘R: allen beantwoorden op de nieuwste mail.
                Button("") {
                    guard let newest = model.mails.last else { return }
                    replyAttachments = []
                    replyRef = composeRef(.replyAll, for: newest)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        withAnimation { proxy.scrollTo("reply", anchor: .center) }
                    }
                }
                .keyboardShortcut("r", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
            }
            .onChange(of: replyTrigger.request?.id) { _, _ in
                // De mailmodus of een knop vraagt om een antwoord op de nieuwste mail, eventueel met tekst erin.
                guard let request = replyTrigger.request, let newest = model.mails.last else { return }
                replyAttachments = request.attachments
                replyRef = composeRef(request.mode, for: newest)
                if let text = request.text { replyBody = text }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    withAnimation { proxy.scrollTo("reply", anchor: .center) }
                }
            }
            // De knop Beantwoord op een melding: het gesprek stond er al, of de mail is er net bij gekomen.
            .onChange(of: trigger?.pending?.id, initial: true) { _, _ in openPendingReply(proxy) }
            .onChange(of: model.mails.last?.id) { _, _ in openPendingReply(proxy) }
            // In de lijst een andere mail van dit gesprek aangeklikt (of weer de bovenste): die open en in beeld.
            .onChange(of: ref.focus) { _, focus in
                guard let id = focus ?? model.mails.last?.id, model.mails.contains(where: { $0.id == id }) else { return }
                model.focus(id)
                scrollTarget = "mail-\(id)"
            }
            .onChange(of: scrollTarget) { _, target in
                guard let target else { return }
                // Even wachten tot het nieuwe blok in de lijst staat.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(target, anchor: .top) }
                    scrollTarget = nil
                }
                // Nog een keer als de mails erboven intussen hoger zijn geworden (webweergaven meten zich na).
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(target, anchor: .top) }
                }
            }
            .onChange(of: model.mails.count) { _, count in
                guard count > 0 else { return }
                // Naar de mail die in de lijst is aangeklikt, anders naar de nieuwste.
                if let focus = ref.focus, model.mails.contains(where: { $0.id == focus }) {
                    model.expand(focus)
                    scrollTarget = "mail-\(focus)"
                    return
                }
                let newest = model.mails.last.map { "mail-\($0.id)" } ?? "reply"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    proxy.scrollTo(newest, anchor: newestAtBottom ? .top : .bottom)
                }
            }
        }
    }

    /// De knop Beantwoord op een melding van nieuwe mail: het antwoord (allen, zoals toets R) openen zodra die mail in
    /// het gesprek staat. Een antwoord dat er al stond blijft staan.
    private func openPendingReply(_ proxy: ScrollViewProxy) {
        guard embedded, let trigger, let messageID = trigger.pendingMessage(threadID: ref.threadID),
              model.mails.contains(where: { $0.id == messageID }), let newest = model.mails.last else { return }
        trigger.clearPending()
        if replyRef == nil {
            replyAttachments = []
            replyRef = composeRef(.replyAll, for: newest)
        }
        // Na het scrollen naar de nieuwste mail van het net geladen gesprek.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            withAnimation { proxy.scrollTo("reply", anchor: .center) }
        }
    }

    @ViewBuilder private var replyBlock: some View {
        if let replyRef {
            // Een antwoord hoort bij een mail uit het gesprek; een concept voor een nieuwe mail heeft er geen.
            let mail = model.mails.first { $0.id == replyRef.source?.messageID }
            if mail != nil || replyRef.source == nil {
                let draft = model.latestDraft
                ComposeView(ref: replyRef, embedded: true, preloaded: mail?.content, externalBody: $replyBody,
                            suggestion: draft.flatMap { $0.id == usedDraftID ? nil : $0.text },
                            onSuggestionDone: { usedDraftID = model.latestDraft?.id },
                            onSent: {
                                if embedded {
                                    self.replyRef = nil
                                    onReplySent?()
                                } else {
                                    // Verstuurd: het gesprek vouwt weg.
                                    PanelStore.shared.closeAfterSending(id: PanelKind.mail(ref).id)
                                }
                            },
                            onDiscard: {
                                usedDraftID = model.latestDraft?.id
                                replyAttachments = []
                                self.replyRef = nil
                                if opensDraft { onDraftDiscarded?() }
                            },
                            archivesOnSend: embedded,
                            initialAttachments: replyAttachments,
                            pinsFooter: true)
                    .id(replyRef.id)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(ThingsColor.separator))
            }
        }
    }

    /// "Concept in antwoord": voegt de tekst toe onder wat er al staat.
    private func insertIntoReply(_ text: String) {
        if replyRef == nil, let newest = model.mails.last { replyRef = composeRef(.replyAll, for: newest) }
        let current = replyBody.trimmingCharacters(in: .whitespacesAndNewlines)
        replyBody = current.isEmpty ? text : replyBody + "\n\n" + text
        usedDraftID = model.latestDraft?.id
    }
}

// MARK: - Eén mail in het gesprek

private struct ThreadMailCard: View {
    let mail: ThreadMail
    /// Er staan geen eerdere mails als blok in het gesprek: dan is de geciteerde geschiedenis de enige plek waar
    /// die te lezen is, en staat ze meteen open.
    var showsHistoryByDefault = false
    let isExpanded: Bool
    let onToggle: () -> Void
    let onReply: (ComposeRef.Mode) -> Void
    let onAnalyze: () -> Void

    @State private var showHistory = false
    @State private var bodyHeight: CGFloat = 40
    @State private var historyHeight: CGFloat = 40
    /// Klik op de afzender: het adres staat erachter, met een knop om het te kopiëren.
    @State private var showsAddress = false
    /// Meer dan `recipientLimit` ontvangers: de rest pas na een klik op "+N".
    @State private var showsAllRecipients = false

    private var sender: (name: String, address: String) {
        if let first = MailAddress.parse(mail.from).valid.first {
            return (first.name ?? first.address, first.address)
        }
        return (mail.from, "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Button(action: toggleAddress) {
                    SenderAvatar(name: sender.name, address: sender.address, isSent: mail.isSent)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        senderLabel
                        Spacer()
                        Text(Self.dateText(mail.date))
                            .thingsFont(.metadata)
                            .foregroundStyle(ThingsColor.textTertiary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    if isExpanded {
                        recipients
                    } else {
                        Text(mail.snippet)
                            .thingsFont(.metadata)
                            .foregroundStyle(ThingsColor.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            // Klik op de kop klapt de mail open of dicht (op de afzender: het adres, zie `senderLabel`).
            .contentShape(Rectangle())
            .onTapGesture(perform: onToggle)

            if isExpanded { expandedBody }
        }
        .task(id: mail.id) { if showsHistoryByDefault { showHistory = true } }
        .padding(isExpanded ? 14 : 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ThingsColor.messagePaper))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(ThingsColor.separator))
    }

    @ViewBuilder private var expandedBody: some View {
        if let error = mail.loadError {
            Text(error)
                .thingsFont(.metadata)
                .foregroundStyle(ThingsColor.deadline)
        } else if mail.content == nil {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            AutoHeightMailWebView(html: mail.mainHTML, height: $bodyHeight, margin: "12px 14px",
                                  paper: ThingsColor.messagePaperLight)
                .frame(height: bodyHeight)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            if let history = mail.historyHTML {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { showHistory.toggle() }
                } label: {
                    Label(showHistory ? "Verberg geschiedenis" : "Toon geschiedenis", systemImage: "clock.arrow.circlepath")
                        .thingsFont(.metadata)
                }
                .buttonStyle(.plain)
                .foregroundStyle(ThingsColor.accent)
                if showHistory {
                    AutoHeightMailWebView(html: history, height: $historyHeight, margin: "12px 14px",
                                          paper: ThingsColor.messagePaperLight)
                        .frame(height: historyHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }

            if let files = mail.content?.files, !files.isEmpty {
                MailAttachmentsView(files: files, folderName: mail.id)
            }

            HStack(spacing: glass ? 6 : 14) {
                Spacer()
                action("Beantwoorden", "arrowshape.turn.up.left") { onReply(.reply) }
                action("Allen", "arrowshape.turn.up.left.2") { onReply(.replyAll) }
                action("Doorsturen", "arrowshape.turn.up.right") { onReply(.forward) }
                if !Klantversie.aan {
                    Group {
                        if glass {
                            MailGlassButton(surface: paperRGB, action: onAnalyze) {
                                HStack(spacing: 5) {
                                    ClaudeSpark().frame(width: 12, height: 12)
                                    Text("Analyse")
                                }
                            }
                        } else {
                            Button(action: onAnalyze) {
                                HStack(spacing: 4) {
                                    ClaudeSpark().frame(width: 12, height: 12)
                                    Text("Analyse").thingsFont(.metadata)
                                }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(ThingsColor.textSecondary)
                        }
                    }
                    .help("Laat Claude deze mail analyseren, met het hele gesprek als context")
                }
                Spacer()
            }
        }
    }

    /// De afzender. Een klik op de naam (of het rondje ervoor) laat het e-mailadres erachter zien, te selecteren en met
    /// een knop te kopiëren; nog een klik haalt het weer weg. De rest van de kop klapt de mail open of dicht.
    private var senderLabel: some View {
        MailPersonView(name: sender.name, address: sender.address, nameFont: .werk(size: 13, weight: .semibold),
                       addressFont: .werk(size: 12), showsAddress: $showsAddress)
    }

    private func toggleAddress() {
        guard !sender.address.isEmpty else { return }
        withAnimation(ThingsMotion.reveal) { showsAddress.toggle() }
    }

    /// Aan, Cc en Bcc: per persoon de naam; een klik zet het e-mailadres erachter, net als bij de afzender
    /// (`MailPersonView`).
    @ViewBuilder private var recipients: some View {
        let list = recipientEntries(limit: showsAllRecipients ? Int.max : Self.recipientLimit)
        if !list.entries.isEmpty {
            WrapStack(spacing: 4) {
                ForEach(Array(list.entries.enumerated()), id: \.offset) { _, entry in
                    switch entry {
                    case .label(let text):
                        Text(text)
                    case .person(let person, let comma):
                        RecipientView(person: person, trailingComma: comma)
                    case .plain(let text):
                        Text(text).textSelection(.enabled)
                    }
                }
                if list.hidden > 0 {
                    Button("+\(list.hidden)") { showsAllRecipients = true }
                        .buttonStyle(.plain)
                        .help("Alle ontvangers")
                }
            }
            // Zo groot als de namen er altijd al stonden, zodat "Aan:" op dezelfde lijn staat.
            .font(.werk(size: 13))
            .foregroundStyle(ThingsColor.accent)
        }
    }

    private enum RecipientEntry {
        case label(String)
        case person(MailAddress, comma: Bool)
        /// Een regel die niet als adressen te lezen is ("undisclosed-recipients:;").
        case plain(String)
    }

    private static let recipientLimit = 12

    /// De ontvangers op volgorde (Aan, Cc, Bcc), hooguit `limit` personen; `hidden`: hoeveel er niet bij staan.
    private func recipientEntries(limit: Int) -> (entries: [RecipientEntry], hidden: Int) {
        var entries: [RecipientEntry] = []
        var shown = 0
        var hidden = 0
        for (label, list) in [("Aan", mail.to), ("Cc", mail.cc), ("Bcc", mail.bcc)] where !list.isEmpty {
            let people = MailAddress.parse(list).valid
            if people.isEmpty {
                entries.append(.label(label + ":"))
                entries.append(.plain(list))
                continue
            }
            let visible = Array(people.prefix(max(0, limit - shown)))
            hidden += people.count - visible.count
            guard !visible.isEmpty else { continue }
            entries.append(.label(label + ":"))
            for (index, person) in visible.enumerated() {
                entries.append(.person(person, comma: index < visible.count - 1))
            }
            shown += visible.count
        }
        return (entries, hidden)
    }

    @ViewBuilder
    private func action(_ title: String, _ symbol: String, perform: @escaping () -> Void) -> some View {
        if glass {
            MailGlassButton(surface: paperRGB, action: perform) { Label(title, systemImage: symbol) }
        } else {
            Button(action: perform) {
                Label(title, systemImage: symbol).thingsFont(.metadata)
            }
            .buttonStyle(.plain)
            .foregroundStyle(ThingsColor.textSecondary)
        }
    }

    private var glass: Bool { ThemeStore.shared.look == .glas }

    /// De kleur van het papier onder de knoppen (`messagePaper`), voor het glas.
    private var paperRGB: SIMD3<Double> {
        ThemeStore.shared.isDark ? ThemeStore.shared.rgb(.surface) : GlassPalette.rgb(ThingsColor.messagePaperLight)
    }

    private static func dateText(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).hour().minute().locale(Locale(identifier: "nl_NL")))
    }
}

// MARK: - Personen in de kop van een mail

/// Eén persoon in de kop van een mail (van, aan, cc, bcc). Een klik op de naam zet het e-mailadres erachter, te
/// selecteren en met een knopje te kopiëren (melding "Adres gekopieerd"); nog een klik haalt het weer weg.
private struct MailPersonView: View {
    let name: String
    let address: String
    /// `nil`: de letter van de regel eromheen.
    var nameFont: Font? = nil
    var nameColor: Color = ThingsColor.textPrimary
    var addressFont: Font? = nil
    /// Wat er achter deze persoon komt als er nog iemand volgt (een komma).
    var trailing = ""
    @Binding var showsAddress: Bool
    /// De letter van de regel; `.font(nil)` zou de standaardletter van het systeem geven (en de naam uit de lijn).
    @Environment(\.font) private var lineFont

    var body: some View {
        HStack(spacing: 5) {
            Button(action: toggle) {
                Text(showsAddress ? name : name + trailing)
                    .font(nameFont ?? lineFont)
                    .foregroundStyle(nameColor)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .help(address)
            if showsAddress, !address.isEmpty {
                // Zonder naam staat het adres er al als naam: dan alleen de knop.
                if name != address {
                    Text(address)
                        .font(addressFont ?? lineFont)
                        .foregroundStyle(ThingsColor.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .transition(.opacity)
                }
                Button(action: copy) {
                    Image(systemName: "doc.on.doc")
                        .font(.werk(size: 11, weight: .medium))
                        .frame(width: 18, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(ThingsColor.textSecondary)
                .help("Kopieer adres")
                .accessibilityLabel("Kopieer adres van \(name)")
                .transition(.opacity)
                if !trailing.isEmpty {
                    Text(trailing).font(nameFont ?? lineFont).foregroundStyle(nameColor)
                }
            }
        }
    }

    private func toggle() {
        guard !address.isEmpty else { return }
        withAnimation(ThingsMotion.reveal) { showsAddress.toggle() }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address, forType: .string)
        AppState.shared.announce("Adres gekopieerd")
    }
}

/// Een ontvanger (Aan, Cc, Bcc) met zijn eigen open of dicht.
private struct RecipientView: View {
    let person: MailAddress
    let trailingComma: Bool
    @State private var showsAddress = false

    var body: some View {
        MailPersonView(name: person.name ?? person.address, address: person.address, nameColor: ThingsColor.accent,
                       trailing: trailingComma ? "," : "", showsAddress: $showsAddress)
    }
}

// MARK: - Analyse door Claude in het gesprek

private struct ThreadAnalysisView: View {
    let block: ThreadAnalysisBlock
    let onAsk: (String) -> Void
    let onInsert: (String) -> Void
    let onRemove: () -> Void

    @State private var question = ""
    @State private var isExpanded: Bool

    init(block: ThreadAnalysisBlock, onAsk: @escaping (String) -> Void, onInsert: @escaping (String) -> Void,
         onRemove: @escaping () -> Void) {
        self.block = block
        self.onAsk = onAsk
        self.onInsert = onInsert
        self.onRemove = onRemove
        // Een nieuwe analyse staat open; een eerdere (bewaarde) staat dicht met alleen de samenvatting.
        _isExpanded = State(initialValue: block.turns.isEmpty || block.phase.isBusy)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ClaudeSpark().frame(width: 18, height: 18)
                Text("Analyse door Claude")
                    .font(.werk(size: 13, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                Text("\(block.modelTitle) · \(block.createdAt.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "nl_NL"))))")
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.textTertiary)
                Spacer()
                if block.phase.isBusy { ProgressView().controlSize(.small) }
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.plain)
                .iconHover()
                .foregroundStyle(ThingsColor.textSecondary)
                Menu {
                    if block.phase.isBusy { Button("Stoppen") { block.cancel() } }
                    Button("Verwijder analyse", role: .destructive, action: onRemove)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() } }

            if !isExpanded, let summary = block.summary {
                Text(summary)
                    .font(.werk(size: 12))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .lineLimit(2)
                    .padding(.leading, 26)
            }

            if isExpanded {
                ForEach(block.turns) { turn in
                    if let q = turn.question { bubble(q) }
                    MarkdownLite(text: turn.answer)
                }
                if let q = block.liveQuestion { bubble(q) }
                status
                if !block.liveAnswer.isEmpty { MarkdownLite(text: block.liveAnswer) }

                if let usage = block.usage {
                    Text(usage).thingsFont(.metadata).foregroundStyle(ThingsColor.textTertiary)
                }
                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Vervolgvraag…", text: $question, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                        .onSubmit(send)
                    Button("Stuur", action: send)
                        .disabled(block.phase.isBusy || block.turns.isEmpty
                                  || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let draft = block.draft {
                        Button {
                            onInsert(draft)
                        } label: {
                            Label("Concept in antwoord", systemImage: "text.append")
                        }
                        .werkProminent()
                        .tint(claudeTint)
                        .help("Voegt het conceptantwoord toe aan je antwoord onderaan")
                    }
                }
                MemoryInputRow()
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(claudeTint.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(claudeTint.opacity(0.45)))
    }

    private func send() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !block.phase.isBusy, !block.turns.isEmpty else { return }
        question = ""
        onAsk(text)
    }

    private func bubble(_ text: String) -> some View {
        Text(text)
            .thingsFont(.notes)
            .foregroundStyle(ThingsColor.textPrimary)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ThingsColor.backgroundContent))
    }

    @ViewBuilder private var status: some View {
        switch block.phase {
        case .preparing, .waiting:
            Label("Claude leest het gesprek en de bijlagen…", systemImage: "ellipsis.circle")
                .thingsFont(.metadata).foregroundStyle(ThingsColor.textSecondary)
        case .failed(let message):
            Text(message)
                .thingsFont(.notes)
                .foregroundStyle(ThingsColor.deadline)
                .textSelection(.enabled)
        default:
            EmptyView()
        }
    }
}

// MARK: - HTML met meegroeiende hoogte

/// Er ligt altijd één leeg webvlak klaar met een lopend proces, voor de volgende mail: met een nieuw proces duurt het
/// 70 tot 100 ms voor een mail er staat (de eerste keer 350), met een klaarliggend vlak 15 (gemeten).
@MainActor
enum WebKitWarmup {
    private static var view: PassthroughWebView?

    static func start() {
        guard view == nil else { return }
        let warm = make()
        warm.loadHTMLString("<html><body></body></html>", baseURL: nil)
        view = warm
    }

    static func take() -> PassthroughWebView {
        let ready = view ?? make()
        view = nil
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))   // niet tijdens het openen
            start()
        }
        return ready
    }

    private static func make() -> PassthroughWebView {
        let configuration = WKWebViewConfiguration.mail()
        configuration.setURLSchemeHandler(MailImageLoader(), forURLScheme: MailImageLoader.scheme)
        return PassthroughWebView(frame: NSRect(x: 0, y: 0, width: 10, height: 10), configuration: configuration)
    }
}

/// Mail-HTML in een gesprek: zo hoog als de inhoud (gemeten na het laden), scrollen gaat naar het gesprek eromheen.
struct AutoHeightMailWebView: NSViewRepresentable {
    let html: String
    @Binding var height: CGFloat
    /// Ruimte rond de inhoud (CSS-marge van de body).
    var margin = "0"
    /// De kleur van het papier (hex). Wit; een bericht dat je leest geeft `ThingsColor.messagePaperLight` mee.
    var paper = ThingsColor.mailPaperLight
    // Andere citaatkleuren in Voorkeuren: opnieuw tekenen.
    @AppStorage(QuoteColors.enabledKey) private var quoteColorsOn = true
    @AppStorage(QuoteColors.colorsKey) private var quoteColors = ""

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> PassthroughWebView {
        let view = WebKitWarmup.take()
        view.navigationDelegate = context.coordinator
        view.postsFrameChangedNotifications = true
        context.coordinator.observe(view)
        return view
    }

    func updateNSView(_ view: PassthroughWebView, context: Context) {
        context.coordinator.parent = self
        // Vergelijk de HTML zelf; het document eromheen pas bouwen als er echt iets anders te tonen is (ook een ander
        // papier: een ander thema).
        let style = QuoteColors.signature + String(paper)
        guard context.coordinator.lastHTML != html || context.coordinator.lastStyle != style else { return }
        context.coordinator.lastHTML = html
        context.coordinator.lastStyle = style
        context.coordinator.navigation = view.loadHTMLString(
            MailWebView.document(html, allowRemote: true, margin: margin, fitsContent: true, paper: paper), baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: AutoHeightMailWebView
        var lastHTML: String?
        var lastStyle: String?
        /// Het laden van de mail zelf. Tot dat klaar is niet meten: het klaarliggende vlak toont dan nog zijn lege pagina.
        var navigation: WKNavigation?
        private var isLoaded = false
        private weak var webView: WKWebView?
        private var lastWidth: CGFloat = 0
        private var observer: NSObjectProtocol?

        init(_ parent: AutoHeightMailWebView) { self.parent = parent }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

        func observe(_ view: WKWebView) {
            webView = view
            observer = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view,
                                                              queue: .main) { [weak self] _ in
                guard let self, let view = self.webView, abs(view.frame.width - self.lastWidth) > 1 else { return }
                self.lastWidth = view.frame.width
                self.measure()
            }
        }

        func measure() {
            guard isLoaded else { return }
            // Script van de app zelf (niet van de mail): mag ook als JavaScript voor de inhoud uit staat.
            // Inclusief de marges (body.scrollHeight telt die niet mee): anders blijft er een scrollbalk over.
            let script = "Math.ceil(Math.max(document.body.scrollHeight, document.documentElement.scrollHeight))"
            webView?.evaluateJavaScript(script, in: nil, in: .defaultClient) { [weak self] result in
                guard let self, case .success(let value) = result else { return }
                let height = (value as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
                if height > 0, abs(height - self.parent.height) > 1 {
                    DispatchQueue.main.async { self.parent.height = height + 4 }
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard navigation === self.navigation else { return }
            isLoaded = true
            measure()
            // Afbeeldingen en lettertypen kunnen de hoogte nog veranderen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.measure() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.measure() }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated {
                if let url = action.request.url, ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    NSWorkspace.shared.open(url)
                }
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }
    }
}

/// WKWebView die scrollen doorgeeft aan het gesprek eromheen.
final class PassthroughWebView: WKWebView {
    override func scrollWheel(with event: NSEvent) {
        nextResponder?.scrollWheel(with: event)
    }

    /// Met tekst geselecteerd (het menu heeft dan Kopieer): ook "Bewaar als snippet…".
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        if menu.items.contains(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierCopy" }) {
            SnippetSaving.addItem(to: menu, target: self, action: #selector(saveSnippet))
        }
    }

    @objc private func saveSnippet() {
        Task { @MainActor in
            guard let text = await SnippetSaving.selection(in: self) else { return NSSound.beep() }
            SnippetSaving.present(text, over: window)
        }
    }
}

// MARK: - Weergave van de HTML

/// WKWebView zonder JavaScript en met een beveiligingsregel die alles van het internet blokkeert (tot je "Laden" kiest):
/// geen tracking-pixels, geen scripts. Links openen in de browser. Bewegende GIF's spelen één keer af (`GIFLoop`; die
/// van het web via `MailImageLoader`).
struct MailWebView: NSViewRepresentable {
    let html: String
    let allowRemote: Bool
    // Andere citaatkleuren in Voorkeuren: opnieuw tekenen.
    @AppStorage(QuoteColors.enabledKey) private var quoteColorsOn = true
    @AppStorage(QuoteColors.colorsKey) private var quoteColors = ""

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration.mail()
        configuration.setURLSchemeHandler(MailImageLoader(), forURLScheme: MailImageLoader.scheme)
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        // De invoer vergelijken; het document (met bewerkingen over de hele HTML) alleen bouwen als die anders is.
        let style = QuoteColors.signature
        if let last = context.coordinator.lastInput, last.html == html, last.allowRemote == allowRemote, last.style == style {
            return
        }
        context.coordinator.lastInput = (html, allowRemote, style)
        view.loadHTMLString(Self.document(html, allowRemote: allowRemote), baseURL: nil)
    }

    /// Een citaat: `blockquote type="cite"` (Apple Mail, Werkbank, platte tekst met ">") of `blockquote.gmail_quote`.
    private static let quote = #":is(blockquote[type="cite" i], blockquote.gmail_quote)"#

    /// `paper`: de kleur van het papier (hex). Wit; een bericht dat je leest kan een andere meegeven
    /// (`ThingsColor.messagePaperLight`, in Diskette stofblauw). Een mail die zelf een witte achtergrond meegeeft
    /// (veel nieuwsbrieven) houdt die.
    static func document(_ inner: String, allowRemote: Bool, margin: String = "18px 22px", fitsContent: Bool = false,
                         paper: UInt32 = ThingsColor.mailPaperLight) -> String {
        let images = allowRemote ? "img-src data: https: http: \(MailImageLoader.scheme):" : "img-src data:"
        let body = GIFLoop.playOnce(inHTML: allowRemote ? MailImageLoader.route(QuoteLevels.nest(inner))
                                                        : QuoteLevels.nest(inner))
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; \(images); style-src 'unsafe-inline'; font-src data:">
        <meta name="color-scheme" content="light">
        <style>
        html { color-scheme: light; }
        body { margin: \(margin); background: \(String(format: "#%06X", paper)); color: #1d1d1f;
               font: 14px -apple-system, "Helvetica Neue", sans-serif; line-height: 1.45; word-wrap: break-word; }
        img { max-width: 100%; height: auto; }
        /* Platte tekst in de letter van de rest, zoals Apple Mail en de iPhone (niet in een typemachineletter). */
        pre.plain { white-space: pre-wrap; font: inherit; margin: 0; }
        blockquote { margin: 8px 0 8px 4px; padding-left: 12px; border-left: 3px solid #d0d0d5; color: #55555a; }
        /* Citaten per niveau in een eigen kleur en ingesprongen, zoals in Apple Mail (Voorkeuren › Mail: standaard paars,
           groenblauw, groen, en weer van voren af). Ook als de afzender er zelf een grijze streep aan gaf. */
        \(QuoteColors.css(quote: Self.quote))
        table { max-width: 100%; }
        \(fitsContent ? "html, body { overflow: hidden; }" : "")
        </style></head><body>\(body)</body></html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastInput: (html: String, allowRemote: Bool, style: String)?

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated {
                if let url = action.request.url, ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    NSWorkspace.shared.open(url)
                }
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)   // alleen het laden van onze eigen HTML
            }
        }
    }
}

/// Menu Archief: ⌥⌘N nog een Zwoegbank-venster (met zijn eigen weergave), ⌘N nieuwe mail en ⌘O de geopende mail in een eigen venster. ⌘O is een menu-item, want een sneltoets
/// op een knop in de mailweergave kwam niet aan. Vanuit een paneel gaat het paneel dicht; in de mailmodus blijft de
/// mail ook daar staan. Eén groep: een tweede groep naast `.newItem` verscheen niet in het menu.
struct MailFileCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    /// De mail in een los venster dat vooraan staat (⌘P).
    @FocusedValue(\.looseMail) private var looseMail

    var body: some Commands {
        // Het menu leeft zolang de app draait, ook zonder venster: hier leert `WindowRouter` hoe vensters opengaan.
        let _ = WindowRouter.install(openWindow)
        CommandGroup(replacing: .newItem) {
            Button("Nieuw venster") { WindowRouter.openWindow?() }
                .keyboardShortcut("n", modifiers: [.option, .command])
            Button("Nieuwe mail") { DefaultMailApp.composeNew() }
                .keyboardShortcut("n", modifiers: .command)
            Button("Mail in eigen venster") { loosen() }
                .keyboardShortcut("o", modifiers: .command)
        }
        CommandGroup(replacing: .printItem) {
            Button("Mail afdrukken…") { printMail() }
                .keyboardShortcut("p", modifiers: .command)
        }
    }

    /// Een los mailvenster vooraan: die mail; anders dezelfde mail als ⌘O (bovenste mailpaneel, dan de mailmodus).
    @MainActor
    private func printMail() {
        guard let main = DuoWindowFold.shared.mainWindow else { return }
        if let key = NSApp.keyWindow, key !== main {
            if let looseMail { MailPrint.start(looseMail) }
            return
        }
        if let ref = PanelStore.shared.panels.reversed().lazy.compactMap({ panel -> MailRef? in
            if case .mail(let ref) = panel { return ref }
            return nil
        }).first {
            MailPrint.start(ref)
        } else if MailModeStore.shared.isActive, let item = MailModeStore.shared.selected {
            MailPrint.start(MailRef(message: item.summary))
        }
    }

    /// Eerst het laatst geopende mailpaneel: dat ligt bovenop, ook over de mailmodus (Mail in kolommen met ⌘3 laat
    /// de mailmodus eronder open staan). Anders de gekozen mail in de mailmodus.
    @MainActor
    private func loosen() {
        // Staat er een ander venster van Werkbank vooraan (een losse mail, Voorkeuren), dan niets.
        guard let main = DuoWindowFold.shared.mainWindow else { return }
        if let key = NSApp.keyWindow, key !== main { return }
        let mailMode = MailModeStore.shared
        if let ref = PanelStore.shared.panels.reversed().lazy.compactMap({ panel -> MailRef? in
            if case .mail(let ref) = panel { return ref }
            return nil
        }).first {
            open(ref)
            PanelStore.shared.closeMail(messageID: ref.messageID)
        } else if mailMode.isActive, !mailMode.isReceded, let item = mailMode.selected {
            open(MailRef(message: item.summary))
        }
    }

    private func open(_ ref: MailRef) {
        var loose = ref
        loose.analyze = false
        openWindow(value: loose)
    }
}

extension FocusedValues {
    @Entry var looseMail: MailRef?
}

// MARK: - Knoppen bij een mail

/// De knoppen bij een geopende mail, alleen iconen: bij aanwijzen schuift een knop uit en staat de naam erbij. Dezelfde
/// in het Mail-paneel van Zwoegbank en in de mailmodus. Beantwoorden, Allen beantwoorden en Doorsturen staan samen in
/// één groep.
struct MailActionBar: View {
    var disabled = false
    /// Mailmodus: de toetsen staan bij de naam.
    var showsKeys = false
    let archive: () -> Void
    let trash: () -> Void
    let reply: (ComposeRef.Mode) -> Void
    let note: () -> Void
    let task: () -> Void
    let claude: () -> Void
    let contact: () -> Void

    /// De knop onder de muis: die toont zijn naam.
    @State private var hovered: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var glas: Bool { ThemeStore.shared.look == .glas }

    var body: some View {
        HStack(spacing: 6) {
            icon("Archiveren", key: .archive, prominent: true, action: archive) { Image(systemName: "archivebox") }
                .disabled(disabled)
            icon("Verwijderen", action: trash) { Image(systemName: "trash") }
                .disabled(disabled)
            replyGroup
            icon("Aantekening", action: note) { Image(systemName: "note.text") }
            icon("Taak", help: "Taak maken", key: .task, action: task) { Image(systemName: "checkmark.circle") }
            if !Klantversie.aan {
                icon("Claude", help: "Laat Claude het gesprek analyseren", action: claude) {
                    ClaudeSpark().frame(width: 13, height: 13)
                }
            }
            icon("Contact toevoegen", action: contact) { Image(systemName: "person.crop.circle.badge.plus") }
        }
    }

    private var replyGroup: some View {
        let parts: [(String, String, ComposeRef.Mode, MailModeAction?)] = [
            ("Beantwoorden", "arrowshape.turn.up.left", .reply, nil),
            ("Allen beantwoorden", "arrowshape.turn.up.left.2", .replyAll, .reply),
            ("Doorsturen", "arrowshape.turn.up.right", .forward, nil),
        ]
        return HStack(spacing: 0) {
            ForEach(parts, id: \.0) { title, symbol, mode, key in
                let open = hovered == title
                Button { reply(mode) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: symbol)
                        if open { name(title) }
                    }
                    .font(.werk(size: 12, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .padding(.horizontal, open ? 10 : 0)
                    .frame(minWidth: 32, minHeight: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(GlasPressStyle())
                .onHover { hover(title, $0) }
                .help(helpText(title, key))
                .accessibilityLabel(title)
            }
        }
        .padding(.horizontal, 3)
        .background {
            if glas {
                GlasSheen(shape: Capsule(), raised: false)
            } else {
                RoundedRectangle(cornerRadius: MailModeMetrics.radius, style: .continuous).fill(ThingsColor.cardBackground)
                    .overlay(RoundedRectangle(cornerRadius: MailModeMetrics.radius, style: .continuous)
                        .strokeBorder(ThingsColor.separator))
            }
        }
    }

    @ViewBuilder
    private func icon<L: View>(_ title: String, help: String? = nil, key: MailModeAction? = nil, prominent: Bool = false,
                               action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        let open = hovered == title
        let content = HStack(spacing: 5) {
            label()
            if open { name(title) }
        }
        Group {
            if glas {
                MailGlassButton(surface: ThemeStore.shared.rgb(.surface), tinted: prominent, height: 30,
                                width: open ? nil : 30, action: action) { content }
            } else {
                Button(action: action) { content.frame(minWidth: 14, minHeight: 14) }
                    .buttonStyle(MailModeButtonStyle(prominent: prominent))
            }
        }
        .onHover { hover(title, $0) }
        .help(helpText(help ?? title, key))
        .accessibilityLabel(help ?? title)
    }

    private func name(_ title: String) -> some View {
        Text(title)
            .lineLimit(1)
            .fixedSize()
            .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
    }

    private func hover(_ title: String, _ inside: Bool) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.82)) {
            if inside { hovered = title } else if hovered == title { hovered = nil }
        }
    }

    private func helpText(_ title: String, _ key: MailModeAction?) -> String {
        guard showsKeys, let key else { return title }
        return "\(title) (\(MailModeKeys.key(for: key)))"
    }
}
