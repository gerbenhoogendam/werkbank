import QuickLook
import SwiftData
import SwiftUI
import WebKit
import WerkbankCore

/// Een gesprek: de oudere mails ingeklapt, de nieuwste open als kaart die naar voren komt. In de kaart de knoppen
/// voor wat je met de mail doet (Claude, taak, inplannen, tijd, contact); onderaan beantwoorden en archiveren.
struct PhoneThreadView: View {
    let mail: PhoneMail
    /// Na archiveren de volgende mail openen (voorkeur "Na archiveren": volgende); zonder dit terug naar de lijst.
    var onArchived: ((PhoneMail) -> Void)? = nil
    /// In een blad (zoeken, klant): de knoppen staan even ver van de bovenrand als van de zijkant, anders steekt de
    /// laatste uit de ronde hoek.
    var inSheet = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @AppStorage(PhoneMailSettings.afterArchiveKey) private var afterArchive = "lijst"
    @AppStorage(PhoneMailSettings.imagesKey) private var images = "altijd"
    @AppStorage(PhoneMailSettings.clientTimerKey) private var clientTimer = false
    private let gmail = PhoneGmail.shared
    private let stars = PhoneStars.shared

    @State private var messages: [GmailThreadMessage] = []
    @State private var contents: [String: MailContent] = [:]
    @State private var open: Set<String> = []
    @State private var loadError: String?
    @State private var compose: PhoneComposeRequest?
    @State private var action: PhoneMailAction?
    @State private var preview: URL?
    @State private var showActions = false
    /// Waar de mail staat (in het venster), om bij archiveren in het water te laten zakken (`PhoneWaterDrop`).
    @State private var mailFrame: CGRect = .zero
    /// De titel en de mail zelf (zonder de lege ruimte eronder).
    @State private var contentFrame: CGRect = .zero

    private var newest: GmailThreadMessage? { messages.last }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 6) {
                        // Glas: het aantal alleen als het iets zegt (meer dan één bericht).
                        if !Ph.isGlas || messages.count > 1 {
                            PhEyebrow(text: messages.count == 1 ? "1 bericht" : "\(messages.count) berichten")
                        }
                        Text((mail.item.subject.isEmpty ? "(geen onderwerp)" : mail.item.subject).phCaps)
                            .font(Ph.poster(38))
                            .foregroundStyle(Ph.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // Glas: de titel lijnt met de kaart eronder.
                    .padding(.horizontal, Ph.isGlas ? 0 : 4)
                    .padding(.bottom, 4)
                    if let loadError {
                        Text(loadError).font(Ph.text(13)).foregroundStyle(Ph.danger)
                    }
                    ForEach(messages, id: \.id) { message in
                        if open.contains(message.id) {
                            expanded(message)
                        } else {
                            collapsed(message)
                        }
                    }
                }
                .padding(.horizontal, Ph.isGlas ? PhSize.pad : 14)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { contentFrame = $0 }
            }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { mailFrame = $0 }
            // Glas: de knoppen zweven boven de mail; die loopt eronder door in plaats van er recht op af te breken.
            .safeAreaInset(edge: .bottom, spacing: 0) { if Ph.isGlas { bottomBar } }
            if !Ph.isGlas { bottomBar }
        }
        .phScreen()
        .toolbar(.hidden, for: .navigationBar)
        .background(PhSwipeBack())
        .task { await load() }
        // Gearchiveerd met de knop in de balk Verstuurd: dit gesprek sluit.
        .onChange(of: PhoneOutbox.shared.archivedThreadID) { _, id in
            if id == mail.item.threadID { dismiss() }
        }
        .phFlipCover(item: $compose) { request in
            PhoneComposeView(request: request)
        }
        .sheet(item: $action) { action in
            PhoneMailActionSheet(action: action)
                .presentationBackground { if Ph.isGlas { Ph.sheet } else { PhPaper() } }
                .phDetents([.medium, .large])
                .presentationDragIndicator(Ph.isGlas ? .visible : .automatic)
        }
        .confirmationDialog("Meer", isPresented: $showActions) {
            Button(stars.contains(mail.item.threadID) ? "Ster eraf" : "Ster") { stars.toggle([mail.item.threadID]) }
            Button("Markeer als ongelezen") { markUnread() }
            Button("Verplaats naar mailbox") { action = PhoneMailAction(kind: .move, mail: mail) }
            Button("Naar de prullenbak", role: .destructive) { trash() }
        }
        .quickLookPreview($preview)
    }

    // MARK: Kop en voet

    @ViewBuilder private var topBar: some View {
        if Ph.isGlas { glasTopBar } else { etiketTopBar }
    }

    /// Glas: terug als glazen capsule, de drie handelingen als glazen rondjes; één rij van 40 hoog.
    private var glasTopBar: some View {
        HStack(spacing: PhSize.gap) {
            Button { dismiss() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                    Text(gmail.displayName(mail.account)).font(.geist(PhSize.label, .semibold))
                }
                .foregroundStyle(Ph.ink)
                .padding(.leading, 12)
                .padding(.trailing, 16)
                .frame(height: PhSize.rowSmall)
                .background(PhGlass())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Terug naar \(gmail.displayName(mail.account))")
            Spacer(minLength: 8)
            Button { stars.toggle([mail.item.threadID]) } label: {
                if stars.contains(mail.item.threadID) {
                    PhStar(size: 17)
                } else {
                    Image(systemName: "star")
                }
            }
            .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
            .accessibilityLabel("Ster")
            Button { markUnread() } label: { Image(systemName: "envelope.badge") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                .accessibilityLabel("Markeer als ongelezen")
            // Geen menu met tekst: verplaatsen en de prullenbak staan er gewoon als knop.
            if gmail.accounts.count > 1 {
                Button { action = PhoneMailAction(kind: .move, mail: mail) } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                .accessibilityLabel("Verplaats naar mailbox")
            }
            Button { trash() } label: { Image(systemName: "trash") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                .accessibilityLabel("Naar de prullenbak")
        }
        .padding(.horizontal, PhSize.pad)
        .padding(.top, inSheet ? PhSize.pad : 4)
    }

    private var etiketTopBar: some View {
        HStack {
            Button { dismiss() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 14, weight: .bold))
                    PhCaps(text: gmail.displayName(mail.account), size: 12, color: Ph.ink)
                }
                .frame(height: 44)
            }
            .buttonStyle(.plain)
            .padding(.leading, 12)
            Spacer()
            Button { stars.toggle([mail.item.threadID]) } label: {
                if stars.contains(mail.item.threadID) {
                    PhStar(size: 19)
                } else {
                    Image(systemName: "star").font(.system(size: 18))
                }
            }
            .buttonStyle(.plain)
            .frame(width: 44, height: 44)
            .accessibilityLabel("Ster")
            Button { markUnread() } label: { Image(systemName: "envelope.badge").font(.system(size: 17)) }
                .buttonStyle(.plain)
                .frame(width: 44, height: 44)
                .accessibilityLabel("Markeer als ongelezen")
            Button { showActions = true } label: { Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold)) }
                .buttonStyle(.plain)
                .frame(width: 44, height: 44)
                .accessibilityLabel("Meer")
        }
        .foregroundStyle(Ph.ink)
        .padding(.trailing, 8)
    }

    /// Archiveren links (een vijfde van de breedte), Antwoord rechts; lang drukken op Antwoord voor allen of doorsturen.
    @ViewBuilder private var bottomBar: some View {
        if Ph.isGlas { glasBottomBar } else { etiketBottomBar }
    }

    /// Glas: antwoord, allen en doorsturen als ronde glazen knoppen; archiveren rechts als de ene blauwe handeling.
    private var glasBottomBar: some View {
        HStack(spacing: PhSize.gap) {
            Button { reply(.reply) } label: { Image(systemName: "arrowshape.turn.up.left") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                .accessibilityLabel("Antwoord")
            Button { reply(.replyAll) } label: { Image(systemName: "arrowshape.turn.up.left.2") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                .accessibilityLabel("Allen beantwoorden")
            Button { reply(.forward) } label: { Image(systemName: "arrowshape.turn.up.right") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                .accessibilityLabel("Doorsturen")
            Spacer(minLength: 0)
            Button { archive() } label: { Image(systemName: "archivebox") }
                .buttonStyle(PhActionCircleStyle())
                .accessibilityLabel("Archiveer")
                // Net verstuurd: dan staan ongedaan maken en archiveren rechtsonder (`PhoneOutboxBar`).
                .opacity(PhoneOutbox.shared.pending == nil ? 1 : 0)
        }
        .disabled(newest == nil)
        .padding(.horizontal, PhSize.pad)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var etiketBottomBar: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 6
            let archiveWidth = ((proxy.size.width - spacing) * 0.2).rounded()
            HStack(spacing: spacing) {
                Button { archive() } label: {
                    Image(systemName: "archivebox").font(.system(size: 19, weight: .medium))
                }
                .buttonStyle(PhInkStyle(height: 50))
                .frame(width: archiveWidth)
                .accessibilityLabel("Archiveer")
                Button { reply(.reply) } label: { Text(Ph.caps("ANTWOORD")) }
                    .buttonStyle(PhPrimaryStyle(height: 50))
                    .contextMenu {
                        Button { reply(.replyAll) } label: { Label("Allen beantwoorden", systemImage: "arrowshape.turn.up.left.2") }
                        Button { reply(.forward) } label: { Label("Doorsturen", systemImage: "arrowshape.turn.up.right") }
                    }
                    .accessibilityAction(named: "Allen beantwoorden") { reply(.replyAll) }
                    .accessibilityAction(named: "Doorsturen") { reply(.forward) }
            }
        }
        .frame(height: 53)
        .disabled(newest == nil)
        .padding(.horizontal, Ph.isGlas ? PhSize.pad : 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Ph.paper)
        .overlay(alignment: .top) { PhRect().fill(Ph.rule).frame(height: 2) }
    }

    // MARK: Mails

    private func collapsed(_ message: GmailThreadMessage) -> some View {
        Button {
            open.insert(message.id)
            Task { await loadContent(message.id) }
        } label: {
            HStack(spacing: 10) {
                PhAvatar(name: senderName(message.from), size: 28, isMe: message.labels.contains("SENT"),
                         address: message.from)
                VStack(alignment: .leading, spacing: 1) {
                    HStack {
                        Text(senderName(message.from)).font(Ph.text(13.5, .semibold))
                        Spacer()
                        Text(PhoneMailSettings.timeText(message.date)).font(Ph.text(12)).foregroundStyle(Ph.ink2)
                    }
                    Text(message.snippet).font(Ph.text(12.5)).foregroundStyle(Ph.ink2).lineLimit(1)
                }
            }
            .foregroundStyle(Ph.ink)
            .padding(.horizontal, Ph.isGlas ? 14 : 12)
            .padding(.vertical, Ph.isGlas ? 14 : 9)
            .phCard()
        }
        .buttonStyle(.plain)
    }

    private func expanded(_ message: GmailThreadMessage) -> some View {
        let content = contents[message.id]
        let isNewest = message.id == newest?.id
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                action = PhoneMailAction(kind: .sender(message.from, html: content?.displayHTML), mail: mail)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    PhAvatar(name: senderName(message.from), size: 36, isMe: message.labels.contains("SENT"),
                             address: message.from)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(senderName(message.from)).font(Ph.text(15, .semibold))
                            Spacer()
                            Text(DutchDate.dayAndTime(message.date))
                                .font(Ph.text(12.5)).foregroundStyle(Ph.ink2)
                        }
                        Text(recipientsLine(message)).font(Ph.text(12.5)).foregroundStyle(Ph.ink2).lineLimit(1)
                    }
                }
                .foregroundStyle(Ph.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, Ph.isGlas ? 14 : 12)
            }
            .buttonStyle(.plain)
            PhRect().fill(Ph.hair).frame(height: 1)
            if let content {
                // Glas, donker: het lichte papier loopt tot de rand van de kaart. Ligt de mail onderaan de kaart, dan
                // volgt hij de ronde hoeken.
                let bleeds = Ph.isGlas && Ph.isDark
                let corner = Ph.isGlas && !isNewest && content.files.isEmpty ? PhSize.card - (bleeds ? 0 : 8) : 0
                PhoneMailWebView(html: content.displayHTML, remoteImages: allowsImages(from: message.from),
                                 placeholder: content.quotableText)
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous))
                    .padding(.horizontal, bleeds ? 0 : 8)
                    .padding(.top, bleeds ? 0 : 6)
                    .padding(.bottom, bleeds ? (content.files.isEmpty ? 0 : 14) : 6)
                if !content.files.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(Array(content.files.enumerated()), id: \.offset) { _, file in
                            Button { preview = PhoneFiles.temporaryURL(for: file) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "doc").font(.system(size: 14))
                                    Text(file.name).font(Ph.text(13)).lineLimit(1)
                                    Spacer()
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(file.data.count), countStyle: .file))
                                        .font(Ph.text(12)).foregroundStyle(Ph.ink2)
                                }
                                .foregroundStyle(Ph.ink)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 40)
                                .phWell(Ph.paper)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Ph.isGlas ? 14 : 12)
                    .padding(.bottom, Ph.isGlas ? (isNewest ? 0 : 14) : 6)
                }
            } else {
                ProgressView().tint(Ph.ink).frame(maxWidth: .infinity, minHeight: 80)
            }
            if isNewest { tools }
        }
        .modifier(PhExpandedCard(isNewest: isNewest))
        .padding(.bottom, isNewest ? 4 : 0)
    }

    private var tools: some View {
        HStack(spacing: Ph.isGlas ? 0 : 5) {
            tool("Claude", symbol: "sparkle", tint: Ph.claude) { action = PhoneMailAction(kind: .claude, mail: mail) }
            toolGap
            tool("Taak", symbol: "checkmark.square") { action = PhoneMailAction(kind: .task, mail: mail) }
            toolGap
            tool("Plan", symbol: "calendar") { action = PhoneMailAction(kind: .plan, mail: mail) }
            toolGap
            tool("Tijd", symbol: "clock") { action = PhoneMailAction(kind: .time, mail: mail) }
            toolGap
            tool("Contact", symbol: "person.crop.circle.badge.plus") {
                action = PhoneMailAction(kind: .contact(newest?.from ?? "", html: newest.flatMap { contents[$0.id]?.displayHTML }),
                                         mail: mail)
            }
        }
        .padding(.horizontal, Ph.isGlas ? 14 : 12)
        .padding(.vertical, Ph.isGlas ? 14 : 12)
    }

    /// Glas: de knoppen verdelen zich van rand tot rand van de kaart.
    @ViewBuilder private var toolGap: some View {
        if Ph.isGlas { Spacer(minLength: 0) }
    }

    private func tool(_ title: String, symbol: String, tint: Color = Ph.ink, action: @escaping () -> Void) -> some View {
        if Ph.isGlas {
            // Glas: een rond knopje met alleen het icoon, eerlijk verdeeld over de breedte.
            return AnyView(Button(action: action) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(tint)
            }
            .buttonStyle(PhIconButtonStyle(size: PhSize.row))
            .accessibilityLabel(title))
        }
        return AnyView(Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(tint)
                Text(title.phCaps).font(Ph.text(9.5, .semibold)).phTracking(1.2)
            }
            .foregroundStyle(Ph.ink)
            .frame(maxWidth: .infinity, minHeight: 54)
            .phCard()
        }
        .buttonStyle(.plain))
    }

    // MARK: Laden en handelingen

    private func load() async {
        if images == "bekend" && ClientDirectory.shared.domainMap.isEmpty { await ClientDirectory.shared.refresh() }
        // Eerst wat bewaard is (meteen te lezen), daarna het actuele gesprek van Gmail.
        if let cached = gmail.cachedThread(mail.item.threadID) {
            show(cached)
            for id in open where contents[id] == nil {
                if let content = await gmail.cachedContent(id) { contents[id] = content }
            }
        }
        do {
            let list = try await gmail.thread(mail.item.threadID, account: mail.account)
            show(list)
            for id in open { await loadContent(id) }
            if list.contains(where: { $0.labels.contains("UNREAD") }) {
                await gmail.setUnread(false, [(threadID: mail.item.threadID, account: mail.account)])
            }
        } catch {
            if messages.isEmpty { loadError = "Gesprek ophalen mislukt" }
        }
        if clientTimer { await startClientTimer() }
    }

    /// Voorkeur "Timer bij openen klantmail": mail van een bekende klant start een timer voor die klant, tenzij er
    /// al een voor die klant loopt.
    private func startClientTimer() async {
        if ClientDirectory.shared.domainMap.isEmpty { await ClientDirectory.shared.refresh() }
        guard let address = mail.item.fromAddress,
              !gmail.accounts.contains(where: { $0.caseInsensitiveCompare(address) == .orderedSame }),
              let client = PhoneClients.knownClient(forAddress: address) else { return }
        let running = TimerService.runningEntries(in: context)
        guard !running.contains(where: { $0.client.caseInsensitiveCompare(client) == .orderedSame }) else { return }
        let entry = TimerService.startSupport(client: client, caseTitle: mail.item.subject, in: context)
        entry.mailThreadID = mail.item.threadID
        TimerService.save(context)
        appState.showToast("Tijd loopt · \(client)")
    }

    /// Voorkeur "Afbeeldingen laden": altijd, alleen van bekende afzenders (een klant of een eigen mailbox) of nooit.
    private func allowsImages(from header: String) -> Bool {
        switch images {
        case "nooit":
            return false
        case "bekend":
            guard let address = MailAddress.parse(header).valid.first?.address else { return false }
            if gmail.accounts.contains(where: { $0.caseInsensitiveCompare(address) == .orderedSame }) { return true }
            return PhoneClients.knownClient(forAddress: address) != nil
        default:
            return true
        }
    }

    /// Open blijft wat al open stond; de laatste en de ongelezen gaan erbij.
    private func show(_ list: [GmailThreadMessage]) {
        messages = list
        open.formUnion(list.filter { $0.labels.contains("UNREAD") }.map(\.id))
        if let last = list.last { open.insert(last.id) }
    }

    private func loadContent(_ id: String) async {
        guard contents[id] == nil else { return }
        if let content = try? await gmail.content(id, account: mail.account) { contents[id] = content }
    }

    private func reply(_ mode: PhoneComposeRequest.Mode) {
        guard let newest else { return }
        compose = PhoneComposeRequest(mode: mode, account: mail.account, threadID: mail.item.threadID,
                                      source: newest, content: contents[newest.id])
    }

    private func archive() {
        let thread = (threadID: mail.item.threadID, account: mail.account)
        // Glas: de mail zakt in het water; eronder staat dan al de lijst of de volgende mail.
        PhoneWaterDrop.sink(contentFrame.intersection(mailFrame)) {
            if afterArchive == "volgende", let onArchived {
                onArchived(mail)
            } else {
                dismiss()
            }
        }
        let drop = PhoneWaterDrop.current
        let starred: Set<String> = PhoneStars.shared.contains(thread.threadID) ? [thread.threadID] : []
        let detail = mail.item.subject.isEmpty ? mail.item.senderDisplay : mail.item.subject
        Task {
            guard await gmail.archive([thread]) > 0 else { return appState.showToast("Archiveren mislukt") }
            await PhoneWaterDrop.settled(drop)   // de val ligt over het knopje: pas daarna aftellen
            PhoneUndo.shared.show("Gearchiveerd", detail: detail) {
                await PhoneGmail.shared.unarchive([thread], starred: starred)
            }
        }
    }

    private func trash() {
        let thread = (threadID: mail.item.threadID, account: mail.account)
        dismiss()
        Task {
            _ = await gmail.trash([thread])
            appState.showToast("Mail in de prullenbak")
        }
    }

    private func markUnread() {
        let thread = (threadID: mail.item.threadID, account: mail.account)
        dismiss()
        Task { await gmail.setUnread(true, [thread]) }
    }

    private func senderName(_ from: String) -> String {
        let address = MailAddress.parse(from).valid.first
        if let name = address?.name, !name.isEmpty { return name }
        return address?.address ?? from
    }

    private func recipientsLine(_ message: GmailThreadMessage) -> String {
        let to = MailAddress.parse(message.to).valid.map { $0.name ?? $0.address }
        let cc = MailAddress.parse(message.cc).valid.map { $0.name ?? $0.address }
        var line = "aan " + to.joined(separator: ", ")
        if !cc.isEmpty { line += " · cc " + cc.joined(separator: ", ") }
        return line
    }
}

/// De nieuwste mail komt naar voren (inktrand, harde schaduw); oudere geopende mails zijn gewone kaarten.
private struct PhExpandedCard: ViewModifier {
    let isNewest: Bool

    func body(content: Content) -> some View {
        if isNewest { content.phRaisedCard() } else { content.phCard() }
    }
}

/// De mail zelf in een webweergave die zo hoog wordt als de inhoud (de pagina scrollt, niet de mail).
struct PhoneMailWebView: View {
    let html: String
    /// Afbeeldingen van internet laden; zonder alleen ingesloten afbeeldingen (`data:` en `cid:`).
    var remoteImages = true
    /// De tekst zonder opmaak: staat er meteen, tot de webweergave klaar is (die kost bij openen een paar tellen).
    var placeholder = ""
    @State private var height: CGFloat?

    var body: some View {
        ZStack(alignment: .topLeading) {
            PhoneMailWebRepresentable(html: html, remoteImages: remoteImages) { measured in
                withAnimation(.smooth(duration: 0.3)) { height = measured }
            }
            .opacity(height == nil ? 0 : 1)
            if height == nil {
                Text(placeholder.isEmpty ? " " : placeholder)
                    .font(Ph.mail(15))
                    // Regels van 22,5 zoals in de webweergave: dan verspringt de tekst niet als die het overneemt.
                    .lineSpacing(5.25)
                    .foregroundStyle(Color(hex: 0x0B0B0B))
                    .lineLimit(14)
                    .padding(.horizontal, Ph.isDark ? 14 : 6)
                    .padding(.vertical, (Ph.isDark ? 10 : 6) + 2.6)
                    .frame(maxWidth: .infinity, minHeight: placeholder.isEmpty ? 120 : nil, alignment: .topLeading)
                    .transition(.opacity)
            }
        }
        .frame(height: height)
        // Donker: de mail zelf blijft op licht papier (mails hebben hun eigen, meestal donkere, tekstkleuren).
        .background(Ph.isDark ? Color(hex: 0xF6F6F1) : .clear)
        // Buiten het webvlak: anders telt deze ruimte mee als de mail opnieuw laadt (licht of donker) en groeit hij.
        // Donker: niets, daar zie je de rand van het papier.
        .padding(.bottom, Ph.isDark ? 0 : 16)
    }

    /// Er ligt altijd één webvlak klaar met een lopend proces, voor de volgende mail: een nieuw proces starten kost veel
    /// meer dan de mail tonen.
    @MainActor static func warmUp() {
        guard warm == nil else { return }
        let view = WKWebView(frame: .zero, configuration: .mail())
        view.loadHTMLString("<html><body></body></html>", baseURL: nil)
        warm = view
    }

    @MainActor fileprivate static func take() -> WKWebView {
        let view = warm ?? WKWebView(frame: .zero, configuration: .mail())
        warm = nil
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))   // niet tijdens het openen
            warmUp()
        }
        return view
    }
    @MainActor private static var warm: WKWebView?
}

private struct PhoneMailWebRepresentable: UIViewRepresentable {
    let html: String
    let remoteImages: Bool
    let onHeight: (CGFloat) -> Void
    var dark: Bool = Ph.isDark

    func makeCoordinator() -> Coordinator { Coordinator(onHeight: onHeight) }

    func makeUIView(context: Context) -> WKWebView {
        let view = PhoneMailWebView.take()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let images = remoteImages ? "data: https: cid:" : "data: cid:"
        let page = """
        <html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(images); style-src 'unsafe-inline'; font-src data: https:">
        <style>body{margin:6px;font:15px/1.5 Helvetica,Arial,sans-serif;color:#0B0B0B;word-wrap:break-word}
        \(dark ? "body{margin:0;padding:10px 14px}" : "")
        img{max-width:100%;height:auto}table{max-width:100%}pre{white-space:pre-wrap;font:inherit}
        blockquote{margin:0 0 0 8px;padding-left:8px;border-left:2px solid #DADAD2;color:#55554F}</style></head>
        <body>\(html)</body></html>
        """
        guard context.coordinator.loaded != page else { return }
        context.coordinator.loaded = page
        context.coordinator.navigation = view.loadHTMLString(page, baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onHeight: (CGFloat) -> Void
        var loaded: String?
        var navigation: WKNavigation?

        init(onHeight: @escaping (CGFloat) -> Void) { self.onHeight = onHeight }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard navigation === self.navigation else { return }   // de lege pagina van het klaarliggende vlak
            webView.evaluateJavaScript("document.body.scrollHeight") { value, _ in
                if let number = value as? CGFloat {
                    DispatchQueue.main.async { self.onHeight(number) }
                } else if let number = value as? Double {
                    DispatchQueue.main.async { self.onHeight(CGFloat(number)) }
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}

/// Bijlagen als tijdelijk bestand, om te bekijken of te delen.
enum PhoneFiles {
    static func temporaryURL(for file: MailAttachment) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Bijlagen", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = file.name.isEmpty ? "bijlage" : file.name.replacingOccurrences(of: "/", with: "-")
        let url = folder.appendingPathComponent(name)
        do {
            try file.data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
