import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import WerkbankCore

/// Uitklapvenster links: je Gmail-inbox. Sleep een mail naar een kolom van het board; daarna wordt hij in Gmail gearchiveerd.
struct GmailPanel: View {
    private let gmail = GmailSession.shared
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var context
    /// De mail die is aangeklikt (alleen markering; lezen doe je met dubbelklikken).
    private let selection = MailSelection.shared
    /// "Verplaatsen naar" bovenin staat open (tijdens het slepen van een mail).
    @State private var moveZoneOpen = false
    /// Hoogte van kop en tabs: daar klapt "Verplaatsen naar" open.
    @State private var topBarHeight: CGFloat = 74
    /// Mailbox waarvan de tabnaam wordt gewijzigd.
    @State private var renaming: String?
    @State private var renameText = ""
    private let dragState = MailDragState.shared

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                if look == .standaard { Rectangle().fill(ThingsColor.separator).frame(height: 1) }
                if gmail.accounts.count > 1 { tabs }
            }
            .background(WindowGradient.inner(ThingsColor.mailHeaderBackground))
            .darkScheme(ThemeStore.shared.theme.darkMailHeader)
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { topBarHeight = proxy.size.height }
                    .onChange(of: proxy.size.height) { _, height in topBarHeight = height }
            })
            content
                .blur(radius: moveZoneOpen ? 4 : 0)
                .animation(.easeOut(duration: 0.18), value: moveZoneOpen)
        }
        .frame(maxHeight: .infinity)
        // Sneeuwwitje: de glans van het glazen deksel over het paneel.
        .background { if look == .sneeuwwitje { LidSheen() } }
        .background(WindowGradient.inner(ThingsColor.mailBackground))
        .darkScheme(ThemeStore.shared.theme.darkMail)
        // Tischsuper: een teakrand langs de buitenkant, zoals de platenspeler (de andere zit rechts van Tijd schrijven).
        // Buiten het donkere mailpaneel, zodat het hout links en rechts dezelfde kleur heeft.
        .padding(.leading, look == .tischsuper ? 9 : 0)
        .background(alignment: .leading) {
            if look == .tischsuper { ThemeParts.teak.frame(width: 9) }
        }
        .background { mailboxShortcuts }
        .alert("Naam van de tab", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(renaming.map(GmailSession.shortName) ?? "", text: $renameText)
            Button("Bewaar") { if let renaming { gmail.rename(renaming, to: renameText) } }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text(renaming ?? "")
        }
        // Een Gmail-mail loslaten op het paneel zelf doet niets (zo kun je een sleepactie afbreken).
        .onDrop(of: [.gmailMessage], isTargeted: nil) { _ in true }
        .overlay(alignment: .top) {
            if dragState.isDragging, gmail.accounts.count > 1 {
                MailMoveZone(triggerHeight: topBarHeight, isOpen: $moveZoneOpen) { email, providers in
                    moveDrop(to: email, providers: providers)
                }
            }
        }
        .onChange(of: dragState.isDragging) { _, dragging in if !dragging { moveZoneOpen = false } }
        .overlay(alignment: .bottom) {
            if dragState.isDragging {
                HStack(spacing: 28) {
                    ClaudeDropTarget()
                    ContactDropTarget()
                }
                .padding(.bottom, 64)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: dragState.isDragging)
        .task {
            if gmail.state == .signedIn {
                await gmail.migrateLegacyIfNeeded()
                await gmail.reload()
            }
            // Gmail kent geen push naar deze app: ververs af en toe zolang het paneel open staat.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(120))
                await gmail.reload()
            }
        }
        // Terug in Werkbank of na de slaapstand: meteen kijken of er nieuwe mail is.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await gmail.reloadIfStale(after: 20) }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            Task { await gmail.reloadIfStale(after: 0) }
        }
    }

    // MARK: Acties

    /// Boven de lijst zolang er meer mails gekozen zijn: hoeveel, en wat je ermee kunt.
    private func selectionBar(_ chosen: [GmailMessageSummary]) -> some View {
        let anyUnread = chosen.contains(where: \.isUnread)
        return HStack(spacing: 10) {
            Text("\(chosen.count) gekozen")
                .font(.werk(size: 12, weight: .semibold))
                .foregroundStyle(ThingsColor.textPrimary)
            Spacer(minLength: 4)
            Button {
                MailCommands.setUnread(!anyUnread, chosen, appState: appState)
            } label: {
                Label(anyUnread ? "Gelezen" : "Ongelezen", systemImage: anyUnread ? "envelope.open" : "envelope.badge")
            }
            .help(anyUnread ? "Alle gekozen mails op gelezen" : "Alle gekozen mails op ongelezen")
            Button {
                MailCommands.archive(chosen, appState: appState)
            } label: {
                Label("Archiveer", systemImage: "archivebox")
            }
            .help("Alle gekozen mails archiveren (⇧⌘A)")
            Button {
                selection.selectedID = nil
            } label: {
                Image(systemName: "xmark")
            }
            .help("Niets meer gekozen")
        }
        .buttonStyle(.borderless)
        .labelStyle(.titleAndIcon)
        .font(.werk(size: 12))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(ThingsColor.separator).frame(height: 1) }
    }

    private func archive(_ message: GmailMessageSummary) {
        if selection.selectedID == message.id { selection.selectedID = nil }
        Task { await gmail.archiveMessage(message, appState: appState) }
    }

    /// Veeg naar rechts: een taak met het onderwerp als titel in de Inbox, zonder de mail te openen.
    /// Daarna wordt de mail gearchiveerd, net als bij slepen en bij "Maak taak".
    private func quickTask(_ message: GmailMessageSummary) {
        if selection.selectedID == message.id { selection.selectedID = nil }
        Task {
            await gmail.createTask(from: message, title: message.subject, minutes: 0, column: .inbox,
                                   context: context, appState: appState)
        }
    }

    // MARK: Kop

    private var look: ThemeLook { ThemeStore.shared.look }
    private var unreadCount: Int { gmail.messages.filter(\.isUnread).count }

    private var headerHeight: CGFloat {
        switch look {
        case .standaard: 38
        case .tischsuper: 78
        case .principes: 66
        case .drukproef: 112
        case .wandklok: 62
        case .karmijn: 72
        case .telemetrie: 62
        case .viertakt: 74
        case .puls: 54
        case .diskette: 58
        case .etiket: 74
        default: 46
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            // Dubbelklik op de kop: de mailmodus (het hele venster als mailclient).
            HStack(spacing: 8) {
                if look == .standaard {
                    Image(systemName: "envelope.fill")
                        .foregroundStyle(ThingsColor.accent)
                    Text(headerTitle)
                        .lineLimit(1)
                        .thingsFont(.heading)
                        .foregroundStyle(ThingsColor.textPrimary)
                } else {
                    MailHeaderTitle(title: headerTitle, unread: unreadCount, total: gmail.messages.count, mailbox: mailboxName)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { MailModeStore.shared.open() }
            .help("Dubbelklik voor de mailmodus")
            headerControls
        }
        .padding(.horizontal, look == .standaard || look == .glas ? 12 : 14)
        .frame(height: headerHeight)
    }

    /// Verversen, nieuwe mail en de mailbox.
    @ViewBuilder private var headerControls: some View {
            if gmail.state == .signedIn {
                // Vaste maat: het draaiwiel en de knop nemen evenveel plek in, de kop verspringt niet bij verversen. Het
                // wiel staat in de knop, zodat je ook kunt verversen als een laadbeurt blijft hangen.
                Button {
                    Task { await gmail.reload(force: true) }
                } label: {
                    Group {
                        if gmail.isLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
                }
                .iconHover()
                .buttonStyle(.plain)
                .foregroundStyle(ThingsColor.textSecondary)
                .help("Inbox verversen")
                Button {
                    PanelStore.shared.open(.compose(ComposeRef(mode: .new, source: nil)))
                } label: {
                    Image(systemName: "square.and.pencil")
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .iconHover()
                .buttonStyle(.plain)
                .foregroundStyle(ThingsColor.textSecondary)
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .help("Nieuwe mail (⌘N)")
                accountMenu
            }
    }

    /// De getoonde mailbox in woorden ("Support", "alle mailboxen").
    private var mailboxName: String {
        if gmail.isAllCombined { return "alle mailboxen" }
        if gmail.isCombined { return gmail.combinedAccounts.map(gmail.displayName).joined(separator: " + ") }
        return gmail.activeAccount.map(gmail.displayName) ?? "Gmail"
    }

    private var headerTitle: String {
        if gmail.isAllCombined { return "Alle mailboxen" }
        if gmail.isCombined { return gmail.combinedAccounts.map(gmail.displayName).joined(separator: " + ") }
        return gmail.accounts.count > 1 ? "Mail" : "Gmail"
    }

    // MARK: Tabs

    /// Een eigen selectie (niet alles): die mailboxen staan samen in één blauwe pil vooraan.
    private var hasPartialCombination: Bool { gmail.isCombined && !gmail.isAllCombined }

    @ViewBuilder private var tabs: some View {
        let accounts = gmail.accounts.filter { !hasPartialCombination || !gmail.combinedAccounts.contains($0) }
        if look == .spark {
            // Spark: de mailboxen onder elkaar in de donkerblauwe kop, elk met een kleurstreepje.
            VStack(spacing: 2) {
                if hasPartialCombination { combinedPill.frame(maxWidth: .infinity, alignment: .leading) }
                ForEach(accounts, id: \.self) { email in
                    let isOn = !gmail.isCombined && gmail.activeAccount == email
                    MailboxTab(title: gmail.displayName(email), isOn: isOn, color: mailboxColor(email),
                               count: isOn ? unreadCount : nil) { select(email) }
                        .help("\(email) · ⌘-klik om te combineren")
                }
                MailboxTab(title: "Alles", isOn: gmail.isAllCombined, color: ThingsColor.textSecondary,
                           count: gmail.isAllCombined ? unreadCount : nil) {
                    selection.selectedID = nil
                    Task { await gmail.showCombined() }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        } else {
            tabLayout {
                if hasPartialCombination {
                    combinedPill
                    if look == .karmijn { tabSlash }
                }
                ForEach(accounts, id: \.self) { email in
                    tab(title: gmail.displayName(email),
                        isOn: !gmail.isCombined && gmail.activeAccount == email) {
                        select(email)
                    }
                    .help("\(email) · ⌘-klik om te combineren")
                    // Karmijn: schuine strepen tussen de mailboxen, zoals de labels van de affiche.
                    if look == .karmijn { tabSlash }
                }
                tab(title: "Alles", isOn: gmail.isAllCombined) {
                    selection.selectedID = nil
                    Task { await gmail.showCombined() }
                }
                if [.standaard, .principes, .drukproef, .karmijn, .telemetrie, .viertakt, .diskette, .etiket].contains(look) { Spacer(minLength: 0) }
            }
            .padding(look == .puls ? 2 : 3)
            .background {
                if look == .wandklok || look == .sneeuwwitje {
                    Capsule().fill(ThingsColor.separator.opacity(0.6))
                } else if look == .puls {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Puls.track)
                }
            }
            .padding(.horizontal, look == .standaard ? 5 : 9)
            .padding(.vertical, look == .standaard ? 3 : 6)
            .overlay(alignment: .bottom) {
                if look == .standaard { Rectangle().fill(ThingsColor.separator).frame(height: 1) }
            }
        }
    }

    /// De mailboxen naast elkaar. Waar ze samen de breedte vullen: elk zo breed als de naam, de rest gelijk verdeeld
    /// (geen gelijke vakjes waarin een lange naam tegen de rand komt en een korte verdwaalt).
    private var tabLayout: AnyLayout {
        let spacing: CGFloat = look == .drukproef ? 14 : (look == .wandklok || look == .sneeuwwitje || look == .puls ? 0
            : (look == .standaard ? 4 : (look == .karmijn ? 9 : (look == .tischsuper ? 2 : 6))))
        // Thema's waar de mailboxen samen de breedte vullen.
        if [.puls, .wandklok, .sneeuwwitje, .rekenmachine].contains(look) { return AnyLayout(SegmentRow(spacing: spacing)) }
        // Glas: de knoppen zijn breed; wat niet past gaat naar een tweede regel, links uitgelijnd met de titel.
        if look == .glas { return AnyLayout(WrapStack(spacing: 6)) }
        return AnyLayout(HStackLayout(spacing: spacing))
    }

    private var tabSlash: some View {
        KarmijnLabel(text: "/", size: 11).padding(.bottom, 3)
    }

    /// Kleur van een mailbox (Spark): op volgorde van de mailboxen.
    private func mailboxColor(_ email: String) -> Color {
        let index = gmail.accounts.firstIndex(of: email) ?? 0
        return ThemeParts.mailboxColors[index % ThemeParts.mailboxColors.count]
    }

    /// Klik: alleen deze mailbox. ⌘-klik: erbij zetten of eruit halen.
    private func select(_ email: String) {
        selection.selectedID = nil
        if NSEvent.modifierFlags.contains(.command) {
            Task { await gmail.toggleInCombination(email) }
        } else {
            Task { await gmail.switchAccount(to: email) }
        }
    }

    private var combinedPill: some View {
        HStack(spacing: 0) {
            ForEach(Array(gmail.combinedAccounts.enumerated()), id: \.element) { index, email in
                if index > 0 {
                    Text("+").foregroundStyle(Color.white.opacity(0.7))
                }
                Button { select(email) } label: {
                    Text(gmail.displayName(email))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(email) · ⌘-klik om uit de combinatie te halen")
            }
        }
        .font(.werk(size: 11.5, weight: .semibold))
        .foregroundStyle(ThingsColor.onAccent)
        .padding(.horizontal, 3)
        .padding(.vertical, 4)
        .background {
            // Glas: getint glas, zoals een gekozen mailbox.
            if look == .glas { GlasSheen(shape: Capsule(), tint: ThingsColor.accent) } else { Capsule().fill(ThingsColor.accent) }
        }
    }

    private func tab(title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        MailboxTab(title: title, isOn: isOn, action: action)
    }

    /// Een mail op een mailbox in "Verplaatsen naar" laten vallen: het gesprek verhuist naar die mailbox.
    private func moveDrop(to email: String, providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.gmailMessage.identifier) }) else {
            return false
        }
        MailDragState.shared.noteDropped()
        provider.loadDataRepresentation(forTypeIdentifier: UTType.gmailMessage.identifier) { data, _ in
            guard let data, let payload = try? JSONDecoder().decode(GmailDragPayload.self, from: data) else { return }
            Task { @MainActor in
                let source = gmail.account(for: payload.messageID)
                guard source != email else { return }
                PanelStore.shared.closeMail(messageID: payload.messageID, snapshot: false)
                await gmail.moveThread(threadID: payload.threadID, messageID: payload.messageID, from: source, to: email,
                                       appState: appState)
            }
        }
        return true
    }

    /// ⌥⌘1…⌥⌘9 schakelt tussen de mailboxen, ⌥⌘0 toont ze samen (alleen als het Gmail-paneel open staat). Zonder ⌥
    /// zijn ⌘1 en ⌘2 van de werkbank en de mailmodus (menu Weergave).
    @ViewBuilder private var mailboxShortcuts: some View {
        if gmail.accounts.count > 1 {
            ZStack {
                ForEach(Array(gmail.accounts.prefix(9).enumerated()), id: \.element) { index, email in
                    Button("") {
                        selection.selectedID = nil
                        Task { await gmail.switchAccount(to: email) }
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [.command, .option])
                }
                Button("") {
                    selection.selectedID = nil
                    Task { await gmail.showCombined() }
                }
                .keyboardShortcut("0", modifiers: [.command, .option])
            }
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    /// Schakelen tussen gekoppelde mailboxen en ze een eigen naam geven. Toevoegen en loskoppelen: Voorkeuren › Mail.
    private var accountMenu: some View {
        Menu {
            ForEach(gmail.accounts, id: \.self) { email in
                Button {
                    selection.selectedID = nil
                    Task { await gmail.switchAccount(to: email) }
                } label: {
                    if email == gmail.activeAccount, !gmail.isCombined {
                        Label("\(gmail.displayName(email)) — \(email)", systemImage: "checkmark")
                    } else {
                        Text("\(gmail.displayName(email)) — \(email)")
                    }
                }
            }
            Divider()
            Menu("Naam wijzigen") {
                ForEach(gmail.accounts, id: \.self) { email in
                    Button("\(email)…") {
                        renameText = gmail.displayNames[email] ?? ""
                        renaming = email
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "person.crop.circle")
                if gmail.accounts.count > 1, let email = gmail.activeAccount {
                    Text(gmail.isAllCombined ? "Alles" : (gmail.isCombined ? "\(gmail.combinedAccounts.count) mailboxen" : gmail.displayName(email)))
                        .thingsFont(.metadata)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(ThingsColor.textPrimary)
            .contentShape(Rectangle())
        }
        .themedMenu()
        .fixedSize()
        .help(gmail.emailAddress ?? "Account")
    }

    // MARK: Inhoud

    @ViewBuilder
    private var content: some View {
        if !gmail.isConfigured {
            notice(symbol: "wrench.and.screwdriver",
                   title: "Gmail is nog niet gekoppeld",
                   text: "Zet GOOGLE_CLIENT_ID in Config/Local.xcconfig, draai xcodegen generate en bouw opnieuw. Zie de README, \"Gmail koppelen\".")
        } else if gmail.state == .signedIn {
            inbox
        } else {
            signInPrompt
        }
    }

    private var signInPrompt: some View {
        VStack(spacing: 12) {
            Image(systemName: "envelope.badge.shield.half.filled")
                .font(.werk(size: 30))
                .foregroundStyle(ThingsColor.textTertiary)
            Text("Log in om je inbox hier te zien")
                .thingsFont(.todoTitle)
                .foregroundStyle(ThingsColor.textPrimary)
                .multilineTextAlignment(.center)
            Button {
                Task { await gmail.signIn() }
            } label: {
                if gmail.state == .signingIn {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Inloggen met Google")
                }
            }
            .werkProminent()
            .disabled(gmail.state == .signingIn)
            if let error = gmail.lastError {
                Text(error)
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.deadline)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func notice(symbol: String, title: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.werk(size: 28))
                .foregroundStyle(ThingsColor.textTertiary)
            Text(title)
                .thingsFont(.todoTitle)
                .foregroundStyle(ThingsColor.textPrimary)
            Text(text)
                .thingsFont(.metadata)
                .foregroundStyle(ThingsColor.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var inbox: some View {
        VStack(spacing: 0) {
            if let error = gmail.lastError {
                Text(error)
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.deadline)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if gmail.messages.isEmpty {
                if look == .spark && !gmail.isLoading {
                    // De grote lichtgrijze envelop van het leesvlak in Spark, zonder tekst.
                    Image(systemName: "envelope")
                        .font(.werk(size: 64, weight: .ultraLight))
                        .foregroundStyle(ThingsColor.separator)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("Geen mail")
                } else {
                    Text(gmail.isLoading ? "Inbox ophalen…" : "Geen mail in je Gmail-inbox.")
                        .thingsFont(.metadata)
                        .foregroundStyle(ThingsColor.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                if look == .spark {
                    // Kopregel boven de lijst zoals All Accounts in Spark.
                    HStack(spacing: 9) {
                        Image(systemName: "envelope")
                            .font(.werk(size: 12))
                            .foregroundStyle(ThingsColor.accent)
                        Text(mailboxName)
                            .font(.werk(size: 11.5, weight: .semibold))
                            .foregroundStyle(ThingsColor.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) { Rectangle().fill(ThingsColor.separator).frame(height: 1) }
                }
                let chosen = selection.selected(in: gmail.messages)
                if chosen.count > 1 { selectionBar(chosen) }
                // ScrollView, geen List: een List nam het slepen van de rij over. De veegacties (twee vingers op het
                // trackpad: links archiveert, rechts maakt een taak) staan los in `TrackpadSwipe`.
                ScrollView {
                    LazyVStack(spacing: MailLook.cardRows ? 2 : 0) {
                        PoofForEach(gmail.messages) { message in
                            GmailRow(message: message,
                                     isBusy: gmail.busyMessageIDs.contains(message.id),
                                     isSelected: selection.selectedIDs.contains(message.id),
                                     accountLabel: gmail.isCombined ? gmail.account(for: message.id).map(gmail.displayName) : nil,
                                accountColor: gmail.account(for: message.id).map(mailboxColor),
                                     showsActionsWhenSelected: selection.selectedIDs.count <= 1,
                                     onSelect: { selection.click(message.id, in: gmail.messages.map(\.id)) },
                                     onArchive: { archive(message) },
                                     onDragStarted: { dragState.begin(account: gmail.account(for: message.id)) })
                                .trackpadSwipe(
                                    leading: SwipeAction(systemImage: "checkmark.circle", title: "Taak maken",
                                                         color: ThingsColor.accent) { quickTask(message) },
                                    trailing: SwipeAction(systemImage: "archivebox", title: "Archiveren",
                                                          color: ThingsColor.textSecondary) { archive(message) }
                                )
                            if !MailLook.cardRows {
                                // Principes: een regel van 2 pt tussen de rijen, zoals de lijst met principes.
                                Rectangle().fill(look == .principes ? ThemeParts.rowRule : ThingsColor.separator)
                                    .frame(height: look == .principes ? 2 : 1)
                                    .padding(.horizontal, look == .standaard ? 0 : 12)
                            }
                        }
                    }
                    .padding(.horizontal, MailLook.cardRows ? 8 : (look == .karmijn ? 6 : 0))
                    .padding(.top, MailLook.cardRows ? 4 : 0)
                }
            }
        }
    }
}

/// Eén mail in de lijst, in de vorm van het thema (Mail-paneel en mailmodus).
struct GmailRow: View {
    let message: GmailMessageSummary
    let isBusy: Bool
    let isSelected: Bool
    var accountLabel: String? = nil
    /// Kleurstreepje van de mailbox voor de afzender (Spark).
    var accountColor: Color? = nil
    /// Labels onder de tekst (mailmodus: klant, taak, bijlage).
    var tags: [MailRowTag] = []
    /// Dubbelklik; zonder: het gesprek als paneel openen.
    var onOpen: (() -> Void)? = nil
    /// De knoppen rechtsonder ook zonder muis erboven als de rij gekozen is (niet bij meer gekozen rijen).
    var showsActionsWhenSelected = true
    /// Kolommen: een knop om een ster te zetten (de mail komt dan bovenin de kolom).
    var onStar: (() -> Void)? = nil
    /// Gesprekken openklikken (mailmodus, kolommen): het aantal mails onder het logo; klik klapt open of dicht.
    var threadCount: Int? = nil
    var threadIsOpen = false
    var onToggleThread: (() -> Void)? = nil
    let onSelect: () -> Void
    let onArchive: () -> Void
    let onDragStarted: () -> Void

    @State private var isHovering = false
    /// De regel voor een nieuwe aantekening staat open.
    @State private var addingNote = false
    /// Voorkeuren › Weergave › Logo's bij afzenders.
    @AppStorage(SettingsKey.mailLogos) private var showLogos = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            notesSection
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { rowBackground }
        .opacity(isBusy ? 0.5 : 1)
        .onHover { isHovering = $0 }
    }

    /// Aantekeningen bij het gesprek, onder een haarlijntje en ingesprongen als het onderwerp.
    @ViewBuilder private var notesSection: some View {
        let notes = MailNotes.shared.notes(for: message.threadID)
        if !notes.isEmpty || addingNote {
            VStack(alignment: .leading, spacing: 6) {
                if !notes.isEmpty {
                    Rectangle().fill(ThingsColor.separator).frame(height: 0.5)
                    MailNoteLines(notes: notes)
                }
                if addingNote {
                    MailNoteField(threadID: message.threadID) { addingNote = false }
                }
            }
            .padding(.leading, 12 + (showLogos ? 30 + 10 : 4) + 13)
            .padding(.trailing, 12)
            .padding(.top, 1)
            .padding(.bottom, 9)
        }
    }

    /// Gekozen of aangewezen rij, zoals het thema hem tekent.
    @ViewBuilder private var rowBackground: some View {
        let look = ThemeStore.shared.look
        let radius: CGFloat = look == .principes || look == .sneeuwwitje || look == .rekenmachine ? 14 : (look == .drukproef ? 10 : 12)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        switch look {
        case .glas:
            // Afgerond en 6 pt binnen de rand: zo past een open gesprek (de witte kaart) er precies omheen.
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected ? ThingsColor.selection : (isHovering ? ThingsColor.selection.opacity(0.5) : Color.clear))
                .padding(.horizontal, 6)
        case .standaard, .spark:
            isSelected ? ThingsColor.selection : (isHovering ? ThingsColor.selection.opacity(0.5) : Color.clear)
        case .wandklok, .sneeuwwitje, .rekenmachine:
            if isSelected {
                shape.fill(ThingsColor.cardBackground).shadow(color: ThingsColor.cardShadow, radius: 8, y: 3)
            } else if isHovering {
                shape.fill(Color.primary.opacity(0.04))
            }
        case .tischsuper, .drukproef:
            if isSelected {
                shape.fill(ThingsColor.cardBackground)
            } else if isHovering {
                shape.fill(Color.primary.opacity(0.05))
            }
        case .principes:
            // Geen vlak: de gekozen mail krijgt een kort blauw streepje onder de tekst.
            if isHovering {
                Rectangle().fill(Color.primary.opacity(0.04))
            }
        case .karmijn:
            // Een rood kader om de gekozen rij, recht zoals de rest van het thema.
            if isSelected {
                Rectangle().strokeBorder(ThemeParts.karmijn, lineWidth: 1)
            } else if isHovering {
                Rectangle().fill(Color.primary.opacity(0.05))
            }
        case .telemetrie:
            // De gekozen rij getint, met links een oranje streep.
            if isSelected {
                Rectangle().fill(ThingsColor.selection)
                    .overlay(alignment: .leading) { Rectangle().fill(ThingsColor.running).frame(width: 2) }
            } else if isHovering {
                Rectangle().fill(Color.primary.opacity(0.04))
            }
        case .puls:
            // De gekozen rij als grijze kaart op de tegel.
            if isSelected {
                shape.fill(ThingsColor.cardBackground)
            } else if isHovering {
                shape.fill(Color.primary.opacity(0.04))
            }
        case .etiket:
            // De gekozen rij lichter (donker) of donkerder (licht): een tik meer dan de selectiekleur van het thema. Geen
            // groene streep of lijnen (25 nov: te opvallend).
            if isSelected {
                Rectangle().fill(ThingsColor.selection)
                    .overlay(Color.primary.opacity(0.06))
            } else if isHovering {
                Rectangle().fill(ThingsColor.selection.opacity(0.5))
            }
        case .diskette:
            // De gekozen rij in platina-beige, strak afgerond.
            let row = RoundedRectangle(cornerRadius: 5, style: .continuous)
            if isSelected {
                row.fill(ThingsColor.selection)
            } else if isHovering {
                row.fill(ThingsColor.selection.opacity(0.5))
            }
        case .viertakt:
            // De gekozen rij als wit kaartje met een zachte schaduw.
            let card = RoundedRectangle(cornerRadius: 3, style: .continuous)
            if isSelected {
                card.fill(ThingsColor.cardBackground)
                    .shadow(color: ThingsColor.cardShadow, radius: 1, y: 1)
                    .shadow(color: ThingsColor.cardShadow, radius: 8, y: 3)
            } else if isHovering {
                card.fill(Color.primary.opacity(0.04))
            }
        }
    }

    private func open() {
        PanelStore.shared.open(.mail(MailRef(message: message)))
    }

    // MARK: Rij (één klik markeert, dubbelklik opent de mail, slepen naar een kolom)

    private var header: some View {
        let look = ThemeStore.shared.look
        return HStack(alignment: .top, spacing: showLogos ? 10 : 4) {
            if showLogos {
                VStack(spacing: 6) {
                    MailSenderIcon(name: message.senderDisplay, address: message.fromAddress ?? "")
                    threadButton
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if look == .karmijn {
                        KarmijnStar()
                            .fill(message.isUnread ? ThingsColor.running : Color.clear)
                            .frame(width: 8, height: 8)
                    } else if look == .telemetrie {
                        HUDDiamond(size: 7, color: message.isUnread ? ThingsColor.running : Color.clear)
                    } else {
                        Circle()
                            .fill(message.isUnread ? MailLook.unreadDot : Color.clear)
                            .frame(width: 7, height: 7)
                    }
                    if look == .spark {
                        // Persoon of melding, zoals Spark de afzender aanduidt.
                        Image(systemName: MailLook.isNotification(message.fromAddress) ? "bell" : "person")
                            .font(.werk(size: 10))
                            .foregroundStyle(ThingsColor.textSecondary)
                    }
                    if look == .spark, let accountColor {
                        RoundedRectangle(cornerRadius: 1.5).fill(accountColor).frame(width: 3, height: 14)
                    }
                    Text(message.senderDisplay)
                        .font(.werk(size: 13, weight: look == .spark ? .bold : (message.isUnread ? .semibold : .regular)))
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let accountLabel {
                        Text(accountLabel)
                            .font(.werk(size: 10, weight: .medium))
                            .foregroundStyle(ThingsColor.textSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(ThingsColor.separator.opacity(0.6)))
                    }
                    if !showLogos { threadButton }
                    if isBusy {
                        ProgressView().controlSize(.mini)
                    } else if let date = message.date {
                        Text(Self.dateText(date))
                            .thingsFont(.metadata)
                            .foregroundStyle(ThingsColor.textSecondary)
                    }
                }
                Text(message.subject)
                    .thingsFont(.todoTitle)
                    .foregroundStyle(ThingsColor.textPrimary)
                    .lineLimit(1)
                    .padding(.leading, 13)
                if !message.snippet.isEmpty {
                    Text(message.snippet)
                        .thingsFont(.metadata)
                        .foregroundStyle(ThingsColor.textSecondary)
                        .lineLimit(2)
                        .padding(.leading, 13)
                }
                if !tags.isEmpty {
                    // Op meer regels als ze niet naast elkaar passen (smalle kolom, veel labels).
                    WrapStack(spacing: 4) {
                        ForEach(tags) { tag in
                            HStack(spacing: 3) {
                                if let symbol = tag.systemImage {
                                    Image(systemName: symbol).font(.werk(size: 9, weight: .semibold))
                                }
                                Text(tag.text).lineLimit(1)
                            }
                            .font(.werk(size: 10.5, weight: .medium))
                            .foregroundStyle(tag.highlighted ? ThingsColor.accent : ThingsColor.tagText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: min(5, ThingsMetrics.cardRadius), style: .continuous)
                                .fill(ThingsColor.tagBackground))
                        }
                    }
                    .padding(.leading, 13)
                    .padding(.top, 3)
                }
                if look == .principes && isSelected {
                    Capsule().fill(ThingsColor.accent).frame(width: 34, height: 3)
                        .padding(.leading, 13)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            // Eerst dubbelklik, dan enkele klik: anders wint de enkele klik altijd.
            .onTapGesture(count: 2) { if let onOpen { onOpen() } else { open() } }
            .onTapGesture(perform: onSelect)
            .onDrag {
                onDragStarted()
                return GmailSession.shared.dragProvider(for: message)
            }
            .contextMenu {
                Button("Openen") { open() }
                Button("Openen in mailmodus") { MailModeStore.shared.open(selecting: message) }
                Button("Afdrukken…") { MailPrint.start(MailRef(message: message)) }
                if !Klantversie.aan {
                    Button("Analyseer met Claude") { analyze() }
                    Button("Losse analyse (eigen venster)") {
                        ClaudeAnalyzer.shared.analyze(messageID: message.id, subject: message.subject)
                        PanelStore.shared.open(.claude)
                    }
                }
                let source = GmailSession.shared.account(for: message.id)
                let targets = GmailSession.shared.accounts.filter { $0 != source }
                if !targets.isEmpty {
                    Menu("Verplaats naar") {
                        ForEach(targets, id: \.self) { email in
                            Button(GmailSession.shared.displayName(email)) {
                                Task {
                                    await GmailSession.shared.moveThread(threadID: message.threadID, messageID: message.id,
                                                                         from: source, to: email, appState: AppState.shared)
                                }
                            }
                        }
                    }
                }
                Divider()
                Button(message.isUnread ? "Markeer als gelezen" : "Markeer als ongelezen") {
                    Task { await GmailSession.shared.toggleUnread(message, appState: AppState.shared) }
                }
                Button("Archiveren", action: onArchive)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Dubbelklik om de mail te openen, of sleep hem naar een kolom")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        // De knoppen zweven over de rij (rechtsonder) in plaats van altijd ruimte in te nemen.
        .overlay(alignment: .bottomTrailing) {
            if isHovering || (isSelected && showsActionsWhenSelected) { hoverActions }
        }
    }

    @ViewBuilder private var threadButton: some View {
        if let threadCount, let onToggleThread {
            MailThreadCountButton(count: threadCount, isOpen: threadIsOpen, action: onToggleThread)
        }
    }

    private var hoverActions: some View {
        let glass = ThemeStore.shared.look == .glas
        return HStack(spacing: glass ? 4 : 0) {
            if let onStar {
                hoverButton(onStar) {
                    Image(systemName: "star")
                        .font(.werk(size: 14.5))
                        .foregroundStyle(ThingsColor.textSecondary)
                }
                .disabled(isBusy)
                .help("Ster: bovenin de kolom")
                .accessibilityLabel("Ster op mail van \(message.senderDisplay)")
            }
            hoverButton({ addingNote = true }) {
                Image(systemName: "note.text")
                    .font(.werk(size: 14.5))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            .help("Aantekening toevoegen")
            .accessibilityLabel("Aantekening bij mail van \(message.senderDisplay)")
            if !Klantversie.aan {
                hoverButton(analyze) {
                    ClaudeSpark()
                        .frame(width: 17, height: 17)
                }
                .disabled(isBusy)
                .help("Laat Claude deze mail analyseren")
                .accessibilityLabel("Analyseer mail van \(message.senderDisplay) met Claude")
            }
            hoverButton({ ContactCapture.run(MailRef(message: message)) }) {
                Image(systemName: "person.crop.circle.badge.plus")
                    .font(.werk(size: 14.5))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            .disabled(isBusy)
            .help("Afzender in Contacten")
            .accessibilityLabel("Zet \(message.senderDisplay) in Contacten")

            hoverButton(onArchive) {
                Image(systemName: "archivebox")
                    .font(.werk(size: 14.5))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
            .disabled(isBusy)
            .help("Archiveren in Gmail")
            .accessibilityLabel("Archiveer mail van \(message.senderDisplay)")
        }
        .padding(.horizontal, glass ? 3 : 2)
        .padding(.vertical, glass ? 3 : 0)
        .background {
            if glass {
                // Matglas achter de knopjes: de samenvatting eronder liep er anders doorheen.
                Capsule().fill(.regularMaterial)
            } else {
                Capsule().fill(ThingsColor.backgroundContent).shadow(color: ThingsColor.cardShadow, radius: 3, y: 1)
            }
        }
        .padding(.trailing, 8)
        .padding(.bottom, 6)
    }

    /// Een knop in het rijtje bij hover: in Glas een rond glazen knopje, anders een icoon op het pilletje.
    @ViewBuilder
    private func hoverButton<L: View>(_ action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        if ThemeStore.shared.look == .glas {
            MailGlassButton(surface: ThemeStore.shared.rgb(.mail), height: 29, width: 29, action: action, label: label)
        } else {
            Button(action: action) {
                label()
                    .frame(width: 31, height: 29)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// Opent het gesprek en zet er een analyse van deze mail in.
    private func analyze() {
        var ref = MailRef(message: message)
        ref.analyze = true
        PanelStore.shared.open(.mail(ref))
    }

    static func dateText(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return DutchDate.time(date)
        }
        return DutchDate.short(date)
    }
}

/// Een label onder een mail in de lijst (mailmodus): de klant, "Taak", "Bijlage".
struct MailRowTag: Identifiable {
    let text: String
    var systemImage: String? = nil
    var highlighted = false
    var id: String { text }
}
