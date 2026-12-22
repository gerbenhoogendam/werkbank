import SwiftData
import SwiftUI
import WerkbankCore

/// Mail: bovenaan de mailboxen (Alle of één), daaronder de mails met een ster in een compacte band (hooguit een paar
/// regels; meer scrollt en de donkere balk telt wat er nog is), dan de inbox. Vegen voor de vaste handelingen, kiezen
/// voor meer mails tegelijk over mailboxen heen.
struct MailHome: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    private let gmail = PhoneGmail.shared
    private let stars = PhoneStars.shared

    /// De gekozen mailboxen, met komma's; leeg is Alle. Tikken kiest er één, lang drukken voegt er een toe.
    @AppStorage("phone.mail.box") private var box = ""
    @AppStorage(PhoneMailSettings.starRowsKey) private var starRows = 3
    @AppStorage(PhoneMailSettings.lateDaysKey) private var lateDays = 4
    @AppStorage(PhoneMailSettings.urgentDaysKey) private var urgentDays = 6
    @AppStorage(PhoneMailSettings.densityKey) private var density = "ruim"
    @AppStorage(PhoneMailSettings.swipeLeftKey) private var swipeLeft = "archief"
    @AppStorage(PhoneMailSettings.swipeRightKey) private var swipeRight = "gelezen"
    @AppStorage(PhoneMailSettings.hiddenInAllKey) private var hiddenRaw = ""

    @State private var filterUnread = false
    @State private var filterAttachment = false
    @State private var filterToday = false
    /// Het welkomstscherm blijft staan tot Verder, ook als er intussen een account bij is gekomen.
    @State private var welcomeActive = false
    @State private var path: [PhoneMailRoute] = []
    @State private var selecting = false
    @State private var chosen: Set<String> = []
    /// Mails die net uit de lijst gaan: hun letters zakken weg (`archive`, `ListRemoval`).
    @State private var sinking: Set<String> = []
    /// De mail boven de verdwenen mail, even ingedeukt.
    @State private var dented: String?
    @State private var compose: PhoneComposeRequest?
    @State private var showSearch = false
    @State private var showSettings = false
    @State private var starsOpen = false
    /// Glas: in de lijst omlaag gescrold. De kop wordt dan één rij knoppen en de sterren tonen alleen het onderwerp.
    @State private var compact = false
    @State private var showBoxes = false
    @State private var showFilters = false
    /// Waar de lijst staat, ook als de kop even niet mee mag bewegen.
    @State private var scrolledDown = false
    @State private var action: PhoneMailAction?
    /// De rij die openstaat na vegen (er staat er één tegelijk open).
    @State private var swipedOpen: String?

    private var hiddenBoxes: Set<String> { PhoneMailSettings.hiddenInAll(hiddenRaw) }

    /// Eén keer per keer dat de app start: Mail opent in GH.
    private static var startedInGH = false

    /// Bij het openen van de app begint Mail in GH (niet gecombineerd); ook als de mailboxen pas later binnen zijn.
    private func startInGH() {
        guard !Self.startedInGH, let gh = ghAccount else { return }
        Self.startedInGH = true
        box = gh
    }

    /// De mailbox GH: op korte naam, anders het deel voor de @.
    private var ghAccount: String? {
        gmail.accounts.first { gmail.displayName($0).lowercased() == "gh" }
            ?? gmail.accounts.first { $0.split(separator: "@").first?.lowercased() == "gh" }
    }

    /// Eén mailbox, of bij Alle de mailboxen die in Alle getoond worden.
    private var shownAccounts: [String] {
        let picked = gmail.accounts.filter(chosenBoxes.contains)
        if !picked.isEmpty { return picked }
        let visible = gmail.accounts.filter { !hiddenBoxes.contains($0) }
        return visible.isEmpty ? gmail.accounts : visible
    }

    private var chosenBoxes: Set<String> {
        Set(box.split(separator: ",").map(String.init))
    }

    /// Lang drukken: de mailbox erbij of eraf. Vanuit Alle begint de combinatie met alleen die mailbox.
    private func toggleBox(_ account: String) {
        guard !account.isEmpty else { box = ""; return }
        var set = chosenBoxes.intersection(gmail.accounts)
        if set.contains(account) { set.remove(account) } else { set.insert(account) }
        box = gmail.accounts.filter(set.contains).joined(separator: ",")
    }

    private var filtersOn: Bool { filterUnread || filterAttachment || filterToday }

    /// De mails zoals ze nu getoond worden, één keer uitgerekend per keer dat het scherm tekent (eerder werd de hele
    /// inbox van alle mailboxen per tekening tientallen keren opnieuw samengevoegd en gesorteerd).
    private struct MailLists {
        /// Alle mails van de getoonde mailboxen, nieuwste eerst.
        let all: [PhoneMail]
        /// Met ster, oudste eerst (de band).
        let starred: [PhoneMail]
        /// Zonder ster.
        let others: [PhoneMail]
        /// In de lijst: zonder filter alles zonder ster, met filter alles wat past.
        let visible: [PhoneMail]
        let unreadCount: Int
    }

    private var lists: MailLists {
        let all = shownAccounts
            .flatMap { account in (gmail.inbox[account] ?? []).map { PhoneMail(item: $0, account: account) } }
            .sorted { ($0.item.date ?? .distantPast) > ($1.item.date ?? .distantPast) }
        let starredIDs = stars.threads
        var starred: [PhoneMail] = []
        var others: [PhoneMail] = []
        for mail in all {
            if starredIDs.contains(mail.item.threadID) { starred.append(mail) } else { others.append(mail) }
        }
        starred.reverse()
        let visible: [PhoneMail]
        if filtersOn {
            let calendar = Calendar.current
            visible = all.filter { mail in
                if filterUnread && !mail.item.isUnread { return false }
                if filterAttachment && !mail.item.mayHaveAttachment { return false }
                if filterToday && !(mail.item.date.map { calendar.isDateInToday($0) } ?? false) { return false }
                return true
            }
        } else {
            visible = others
        }
        return MailLists(all: all, starred: starred, others: others, visible: visible,
                         unreadCount: all.reduce(0) { $0 + ($1.item.isUnread ? 1 : 0) })
    }

    var body: some View {
        let current = lists
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if gmail.accounts.isEmpty || welcomeActive {
                    PhoneWelcomeView { welcomeActive = false }
                } else {
                    header(unread: current.unreadCount)
                    if !filtersOn && !current.starred.isEmpty { starBand(current.starred) }
                    list(current)
                }
            }
            // Een rustige zwiep: de titel gaat naar links weg, de knoppen schuiven tot één rij.
            .animation(.timingCurve(0.3, 0, 0.15, 1, duration: 0.38), value: compact)
            .phScreen()
            .toolbar(.hidden, for: .navigationBar)
            .background(PhSwipeBack())
            .navigationDestination(for: PhoneMailRoute.self) { route in
                switch route {
                // Met id: anders houdt de volgende mail (na archiveren) de inhoud van de vorige, en zou een antwoord
                // naar de verkeerde gaan.
                case .thread(let mail):
                    PhoneThreadView(mail: mail, onArchived: { openNext(after: $0) }).id(mail.id)
                case .folders(let account): PhoneFoldersView(account: account)
                case .folder(let ref): PhoneFolderView(ref: ref)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !selecting && !gmail.accounts.isEmpty && !welcomeActive {
                    Button { compose = PhoneComposeRequest(mode: .new) } label: {
                        Image(systemName: "square.and.pencil").font(.system(size: 21, weight: .medium))
                    }
                    .buttonStyle(PhFabStyle())
                    .accessibilityLabel("Nieuwe mail")
                    // Even ver van de zijrand als van de onderrand van de kaart.
                    .padding(.trailing, Ph.isGlas ? PhSize.pad + 14 : 22)
                    .padding(.bottom, Ph.isGlas ? 14 : 18)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if selecting { selectionBar(current.all) }
            }
        }
        .task {
            startInGH()
            if gmail.accounts.isEmpty { welcomeActive = true }
            if gmail.lastRefresh == nil { await gmail.reloadAll() }  // de bewaarde inbox staat er al
        }
        .onChange(of: path, initial: true) { _, path in
            if case .thread = path.last { PhoneUndo.shared.mailOpen = true } else { PhoneUndo.shared.mailOpen = false }
        }
        .onChange(of: gmail.accounts.count) { _, _ in startInGH() }
        .onChange(of: PhoneNavigation.shared.inboxRequest) { _, _ in
            path = []
            selecting = false
            chosen = []
        }
        .onChange(of: gmail.accounts.isEmpty) { _, empty in
            if empty { welcomeActive = true }
        }
        .phFlipCover(item: $compose) { request in
            PhoneComposeView(request: request)
        }
        .sheet(isPresented: $showSearch) {
            PhoneSearchView()
                .presentationBackground { PhPaper() }
        }
        .sheet(isPresented: $showSettings) {
            PhonePreferencesView()
                .presentationBackground { PhPaper() }
        }
        .sheet(item: $action) { action in
            PhoneMailActionSheet(action: action)
                .presentationBackground { if Ph.isGlas { Ph.sheet } else { PhPaper() } }
                .phDetents([.medium, .large])
                .presentationDragIndicator(Ph.isGlas ? .visible : .automatic)
        }
    }

    // MARK: Kop

    @ViewBuilder private func header(unread: Int) -> some View {
        if Ph.isGlas && compact && !selecting {
            compactHeader
                .transition(.move(edge: .trailing).combined(with: .opacity))
        } else {
            fullHeader(unread: unread)
                .transition(.move(edge: .leading).combined(with: .opacity))
        }
    }

    /// Glas, omlaag gescrold: de gekozen mailbox als oranje glazen knop (met de andere mailboxen erachter), daarnaast
    /// de knoppen van de kop en het filter, alles in één rij van 40 hoog.
    private var compactHeader: some View {
        HStack(spacing: PhSize.gap) {
            Button { showBoxes = true } label: {
                let picked = boxItems.filter { chosenBoxes.contains($0.value) }
                let current = picked.count == 1 ? picked.first : nil
                HStack(spacing: 6) {
                    Text(picked.isEmpty ? "Alle" : picked.map(\.title).joined(separator: " + "))
                        .font(.geist(PhSize.label, .semibold)).lineLimit(1)
                    if let count = current?.count, count > 0 {
                        Text("\(count)").font(.geist(PhSize.caption, .semibold)).opacity(0.85)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(height: PhSize.rowSmall)
                .background(Capsule().fill(Ph.lime)
                    .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .shadow(color: Ph.lime.opacity(0.35), radius: 6, y: 3))
                .contentShape(Capsule())
            }
            .buttonStyle(PhSwellStyle())
            .accessibilityLabel("Mailboxen")
            .popover(isPresented: $showBoxes, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                boxPicker.presentationCompactAdaptation(.popover)
            }
            Spacer(minLength: 4)
            Button { showSearch = true } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                .accessibilityLabel("Zoeken")
            Button { path.append(.folders(folderAccount)) } label: { Image(systemName: "folder") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                .accessibilityLabel("Mappen")
            Button { selecting = true } label: { Image(systemName: "checkmark.square") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                .accessibilityLabel("Kiezen")
            Button { showSettings = true } label: { Image(systemName: "gearshape") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                .accessibilityLabel("Voorkeuren")
            filterMenu
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    /// De mailboxen met achter elke naam een glazen vinkje; de hele regel is de knop. Meer aanvinken voegt ze samen,
    /// niets aangevinkt is alle mailboxen.
    private var boxPicker: some View {
        let set = chosenBoxes.intersection(gmail.accounts)
        return VStack(spacing: 0) {
            ForEach(boxItems, id: \.value) { item in
                let on = item.value.isEmpty ? set.isEmpty : set.contains(item.value)
                Button {
                    withAnimation(PhMotion.press) { toggleBox(item.value) }
                } label: {
                    HStack(spacing: 10) {
                        Text(item.value.isEmpty ? "Alle mailboxen" : item.title)
                            .font(.geist(PhSize.title, on ? .semibold : .regular))
                            .foregroundStyle(Ph.ink)
                        if let count = item.count, count > 0, !item.value.isEmpty {
                            Text("\(count)").font(.geist(PhSize.label, .medium)).foregroundStyle(Ph.ink3)
                        }
                        Spacer(minLength: 24)
                        PhCheck(isOn: on, size: 28)
                    }
                    .padding(.horizontal, 20)
                    .frame(height: PhSize.row + 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 8)
        .frame(minWidth: 250)
    }

    private func fullHeader(unread: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PhHeader(eyebrow: selecting ? "\(chosen.count) gekozen" : eyebrow(unread: unread),
                     title: selecting ? "Kiezen" : "Mail") {
                HStack(spacing: 6) {
                    if selecting, Ph.isGlas {
                        // Klaar is een rond vinkje.
                        Button {
                            selecting = false
                            chosen = []
                        } label: { Image(systemName: "checkmark") }
                        .buttonStyle(PhIconButtonStyle())
                        .accessibilityLabel("Klaar")
                    } else if selecting {
                        Button(Ph.caps("KLAAR")) {
                            selecting = false
                            chosen = []
                        }
                        .buttonStyle(PhSecondaryStyle(height: 44))
                        .frame(width: 84)
                    } else {
                        Button { showSearch = true } label: { Image(systemName: "magnifyingglass") }
                            .buttonStyle(PhIconButtonStyle())
                            .accessibilityLabel("Zoeken")
                        Button { path.append(.folders(folderAccount)) } label: { Image(systemName: "folder") }
                            .buttonStyle(PhIconButtonStyle())
                            .accessibilityLabel("Mappen")
                        Button { selecting = true } label: { Image(systemName: "checkmark.square") }
                            .buttonStyle(PhIconButtonStyle())
                            .accessibilityLabel("Kiezen")
                        Button { showSettings = true } label: { Image(systemName: "gearshape") }
                            .buttonStyle(PhIconButtonStyle())
                            .accessibilityLabel("Voorkeuren")
                    }
                }
            }
            HStack(spacing: 6) {
                if gmail.accounts.count > 1 {
                    PhSegmented(items: boxItems, selection: $box,
                                isOn: { value in
                                    let set = chosenBoxes.intersection(gmail.accounts)
                                    return value.isEmpty ? set.isEmpty : set.contains(value)
                                },
                                onLongPress: toggleBox)
                } else {
                    Spacer(minLength: 0)
                }
                filterMenu
            }
            .padding(.horizontal, 16)
            // Alleen als er een filter aan staat: per filter een knopje om hem weer uit te zetten. In Glas niet: daar
            // is de filterknop oranje en staat de stand in het paneel.
            if filtersOn && !Ph.isGlas {
                HStack(spacing: 6) {
                    if filterUnread { activeFilter("Ongelezen") { filterUnread = false } }
                    if filterAttachment { activeFilter("Bijlage") { filterAttachment = false } }
                    if filterToday { activeFilter("Vandaag") { filterToday = false } }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    /// Ongelezen, Bijlage en Vandaag achter één klein knopje (trechter) naast de mailboxen; oranje/limoen als er een
    /// filter aan staat.
    @ViewBuilder private var filterMenu: some View {
        if Ph.isGlas {
            Button { showFilters = true } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(filtersOn ? .white : Ph.ink)
                    .frame(width: compact ? PhSize.rowSmall : 44, height: compact ? PhSize.rowSmall : 44)
                    // Oranje: het filter staat aan (blauw is alleen voor de ene handeling van een scherm).
                    .background { if filtersOn { Circle().fill(Ph.lime) } else { PhGlass() } }
                    .contentShape(Circle())
            }
            .buttonStyle(PhSwellStyle())
            .accessibilityLabel(filtersOn ? "Filter, aan" : "Filter")
            .phChoices(isPresented: $showFilters, keepsOpen: true) {
                [PhChoice(title: "Ongelezen", isOn: filterUnread) { filterUnread.toggle() },
                 PhChoice(title: "Met bijlage", isOn: filterAttachment) { filterAttachment.toggle() },
                 PhChoice(title: "Vandaag", isOn: filterToday) { filterToday.toggle() }]
            }
        } else {
            etiketFilterMenu
        }
    }

    private var etiketFilterMenu: some View {
        Menu {
            Toggle("Ongelezen", isOn: $filterUnread.animation(.easeOut(duration: 0.15)))
            Toggle("Met bijlage", isOn: $filterAttachment.animation(.easeOut(duration: 0.15)))
            Toggle("Vandaag", isOn: $filterToday.animation(.easeOut(duration: 0.15)))
        } label: {
            if Ph.isGlas {
                // Glas: rond en van glas, zoals de knoppen in de kop; diepblauw als er een filter aan staat.
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(filtersOn ? .white : Ph.ink)
                    .frame(width: compact ? PhSize.rowSmall : 44, height: compact ? PhSize.rowSmall : 44)
                    .background { if filtersOn { PhDeepBlue() } else { PhGlass() } }
                    .contentShape(Circle())
            } else {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(filtersOn ? Ph.onAccent : Ph.ink2)
                    .frame(width: 38, height: 38)
                    .background {
                        if filtersOn {
                            PhRect().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                                .shadow(color: Ph.shade.opacity(0.18), radius: 0, y: 1)
                        }
                    }
                    .padding(3)
                    .phWell()
                    .contentShape(PhRect())
            }
        }
        .accessibilityLabel(filtersOn ? "Filter, aan" : "Filter")
    }

    private func activeFilter(_ title: String, off: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { off() }
        } label: {
            HStack(spacing: 7) {
                Text(title.phCaps)
                    .font(Ph.text(10.5, .semibold))
                    .phTracking(1.3)
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Ph.onAccent)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(PhRect().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1))))
            .contentShape(PhRect())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) uitzetten")
    }

    private func eyebrow(unread: Int) -> String {
        var parts = ["\(unread) ongelezen"]
        if shownAccounts.count > 1 && (filterUnread || !chosenBoxes.isEmpty) { parts.append("\(shownAccounts.count) mailboxen") }
        if density == "compact" { parts.append("compact") }
        return parts.joined(separator: " · ")
    }

    /// De mailbox voor Mappen: de gekozen, bij Alle de eerste.
    private var folderAccount: String {
        if let first = gmail.accounts.first(where: chosenBoxes.contains) { return first }
        return gmail.accounts.first ?? ""
    }

    private var boxItems: [PhSegmented<String>.Item] {
        let alle = PhSegmented<String>.Item(value: "", title: "Alle mailboxen", count: nil, icon: "tray.2")
        // GH vooraan, dan de rest; Alle (gecombineerd) helemaal rechts als icoon: twee gestapelde bakjes.
        let ordered = ghAccount.map { gh in [gh] + gmail.accounts.filter { $0 != gh } } ?? gmail.accounts
        return ordered.map { account in
            PhSegmented<String>.Item(value: account, title: gmail.displayName(account),
                                     count: gmail.inbox[account]?.filter(\.isUnread).count ?? 0)
        } + [alle]
    }

    // MARK: Ster

    private func starBand(_ starred: [PhoneMail]) -> some View {
        // Omlaag gescrold (Glas): alleen het onderwerp, zodat de lijst meer ruimte krijgt.
        let rowHeight: CGFloat = Ph.isGlas && compact ? 32 : 46
        let visible = max(1, starRows)
        let hidden = max(0, starred.count - visible)
        let urgent = starred.filter { mail in
            guard let date = mail.item.date else { return false }
            return PhoneMailSettings.days(since: date) > urgentDays
        }.count
        let shownRows = starsOpen ? min(starred.count, visible * 2) : min(starred.count, visible)
        return VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(starred) { mail in
                        starRow(mail)
                            .frame(minHeight: rowHeight)
                        // Glas: een lijn alleen tússen de regels, ingesprongen tot de tekst.
                        if !Ph.isGlas {
                            PhRect().fill(Ph.line.opacity(0.6)).frame(height: 1)
                        } else {
                            PhRect().fill(Ph.line.opacity(mail.id == starred.last?.id ? 0 : 0.6))
                                .frame(height: 1).padding(.leading, 38)
                        }
                    }
                }
            }
            .frame(height: rowHeight * CGFloat(shownRows) + 2)
            if hidden > 0 {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { starsOpen.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: starsOpen ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold))
                        Text("+\(hidden)")
                        if urgent > 0 { Text("\(urgent) URGENT").foregroundStyle(Ph.urgent) }
                        Spacer()
                    }
                    .font(Ph.text(10.5, .semibold))
                    .phTracking(1.4)
                    .foregroundStyle(Ph.onBar)
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(Ph.bar)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Nog \(hidden) met ster, waarvan \(urgent) urgent")
            } else if !Ph.isGlas {
                PhRect().fill(Ph.rule).frame(height: 2)
            }
        }
        // Glas: lucht boven en onder, en niets steekt buiten de ronde vorm.
        .padding(.vertical, Ph.isGlas ? 5 : 0)
        .clipShape(PhRect(radius: 22))
        .phWell(Ph.band)
        .padding(.horizontal, 16)
        // Even breed als de lijst eronder (liggend staat de knop ernaast).
        .phFabClearance()
    }

    private func starRow(_ mail: PhoneMail) -> some View {
        let date = mail.item.date ?? Date()
        let days = PhoneMailSettings.days(since: date)
        let color = days > urgentDays ? Ph.urgent : (days > lateDays ? Ph.late : Ph.ink2)
        return HStack(alignment: .top, spacing: 9) {
            Button { stars.toggle([mail.item.threadID]) } label: { PhStar(size: 15) }
                .buttonStyle(.plain)
                .accessibilityLabel("Ster eraf")
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(StarredMail.dayMonth(date))
                        .font(Ph.text(12.5, days > lateDays ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(color)
                    Text(StarredMail.firstName(mail.item.fromName, address: mail.item.fromAddress))
                        .font(Ph.text(14, mail.item.isUnread ? .semibold : .medium))
                        .lineLimit(1)
                        .layoutPriority(1)
                    Text(mail.item.subject).font(Ph.text(14)).lineLimit(1)
                }
                if !(Ph.isGlas && compact) {
                    Text(StarredMail.oneLine(mail.item.snippet))
                        .font(Ph.text(12))
                        .foregroundStyle(Ph.ink3)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Ph.ink)
        .padding(.horizontal, Ph.isGlas ? 14 : 10)
        .padding(.vertical, 7)
        .contentShape(PhRect())
        .onTapGesture { open(mail) }
    }

    // MARK: Lijst

    private func list(_ current: MailLists) -> some View {
        let visible = current.visible
        return List {
            if filterUnread && shownAccounts.count > 1 {
                ForEach(shownAccounts, id: \.self) { account in
                    let mails = visible.filter { $0.account == account }
                    if !mails.isEmpty {
                        Section {
                            rows(mails)
                        } header: {
                            groupHeader(account, count: mails.count)
                        }
                    }
                }
            } else {
                rows(visible)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // De schaduw hoort bij het vlak erachter, niet bij de lijst zelf: een schaduw op een lijst laat iOS de hele
        // lijst bij elk beeld apart (buiten beeld) tekenen.
        // Glas: de rijen op de ronde hoeken van het vlak afknippen (anders steekt er een wit puntje uit de hoek).
        .clipShape(PhRect(radius: PhSize.card))
        .background(PhRect(radius: PhSize.card).fill(Ph.card).shadow(color: Ph.shade.opacity(0.06), radius: 6, y: 4))
        .overlay(PhRect(radius: PhSize.card).strokeBorder(Ph.isGlas ? Ph.shade.opacity(0.06) : Ph.line, lineWidth: Ph.isGlas ? 0.5 : 1)
            .allowsHitTesting(false))
        .padding(.horizontal, 16)
        .phFabClearance()
        .padding(.top, 10)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            // Met wat speling, zodat de kop niet heen en weer springt rond de grens.
            geometry.contentOffset.y + geometry.contentInsets.top > (scrolledDown ? 8 : 40)
        } action: { _, down in
            scrolledDown = down
            // Met het mailboxpaneel open blijft de kop staan: kiezen maakt de lijst korter en zou het paneel sluiten.
            if Ph.isGlas, !showBoxes, down != compact { compact = down }
        }
        .onChange(of: showBoxes) { _, open in
            if !open, compact != scrolledDown { compact = scrolledDown }
        }
        .refreshable { await gmail.reloadAll() }
        .overlay {
            if current.all.isEmpty && !gmail.loading.isEmpty {
                ProgressView().tint(Ph.ink)
            } else if filtersOn ? visible.isEmpty : (current.others.isEmpty && current.starred.isEmpty) {
                emptyState
            }
        }
    }

    private func rows(_ mails: [PhoneMail]) -> some View {
        let left = PhoneMailSettings.order(swipeLeft, in: PhoneMailSettings.swipeLeftOptions)
        let right = PhoneMailSettings.order(swipeRight, in: PhoneMailSettings.swipeRightOptions)
        return ForEach(mails) { mail in
            let background = chosen.contains(mail.id) ? Ph.chosen : Ph.card
            PhSwipeRow(id: mail.id, openID: $swipedOpen, background: background,
                       leading: right.prefix(3).enumerated().map { swipeAction($1, mail, primary: $0 == 0) },
                       trailing: left.prefix(3).enumerated().map { swipeAction($1, mail, primary: $0 == 0) },
                       onTap: { open(mail) }) {
                row(mail)
                    .modifier(SinkAwayEffect(active: sinking.contains(mail.id)))
                    .modifier(DentEffect(active: dented == mail.id))
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(background)
        }
    }

    @ViewBuilder
    private func row(_ mail: PhoneMail) -> some View {
        if density == "compact" {
            PhoneMailCompactRow(mail: mail, showsBox: shownAccounts.count > 1, selecting: selecting,
                                isChosen: chosen.contains(mail.id))
        } else {
            PhoneMailRow(mail: mail, showsBox: shownAccounts.count > 1, selecting: selecting,
                         isChosen: chosen.contains(mail.id))
        }
    }

    /// Een handeling onder het vegen (Voorkeuren: vegen naar links en naar rechts; de gekozen staat vooraan, limoen,
    /// en gebeurt bij helemaal doorvegen).
    private func swipeAction(_ kind: String, _ mail: PhoneMail, primary: Bool) -> PhSwipeAction {
        switch kind {
        case "archief":
            return PhSwipeAction(id: kind, symbol: "archivebox", label: "Archiveer", primary: primary) { archive([mail]) }
        case "taak":
            return PhSwipeAction(id: kind, symbol: "checkmark.square", label: "Taak", primary: primary) {
                action = PhoneMailAction(kind: .task, mail: mail)
            }
        case "ster":
            let starred = stars.contains(mail.item.threadID)
            return PhSwipeAction(id: kind, symbol: starred ? "star.slash" : "star", label: starred ? "Ster eraf" : "Ster",
                                 primary: primary) { stars.toggle([mail.item.threadID]) }
        case "tijd":
            return PhSwipeAction(id: kind, symbol: "clock", label: "Tijd", primary: primary) {
                action = PhoneMailAction(kind: .time, mail: mail)
            }
        default:
            let unread = mail.item.isUnread
            return PhSwipeAction(id: kind, symbol: unread ? "envelope.open" : "envelope.badge",
                                 label: unread ? "Gelezen" : "Ongelezen", primary: primary) {
                Task { await gmail.setUnread(!unread, [(threadID: mail.item.threadID, account: mail.account)]) }
            }
        }
    }

    /// De kop van een mailbox in de lijst met ongelezen (Alle): blijft staan tijdens het scrollen.
    private func groupHeader(_ account: String, count: Int) -> some View {
        HStack(spacing: 10) {
            PhRect().fill(Ph.ink).frame(width: 6, height: 16)
            Text(gmail.displayName(account)).font(Ph.text(11.5, .semibold)).phTracking(1.6).foregroundStyle(Ph.ink)
            Text(account).font(Ph.text(11.5)).foregroundStyle(Ph.ink3).lineLimit(1)
            Spacer(minLength: 4)
            Text("\(count)")
                .font(Ph.text(11, .semibold))
                .foregroundStyle(Ph.tag)
                .padding(.horizontal, 6)
                .frame(minWidth: 22, minHeight: 20)
                .background(Ph.card)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 32)
        .background(Ph.band)
        .overlay(alignment: .bottom) { PhRect().fill(Ph.line).frame(height: 1) }
        .listRowInsets(EdgeInsets())
    }

    /// Inbox leeg: een grote 0, de mailbox en wanneer er voor het laatst is opgehaald.
    private var emptyState: some View {
        VStack(spacing: 14) {
            Text("0")
                .font(Ph.poster(200))
                .foregroundStyle(Ph.ink)
                .shadow(color: Ph.isDark ? .clear : .white.opacity(0.9), radius: 0, y: 1)
                .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.5 : 0.10), radius: 4, y: 4)
            HStack(spacing: 10) {
                PhRect().fill(Ph.olive).frame(width: 24, height: 1)
                Text(Ph.caps(filtersOn ? "GEEN MAILS" : "INBOX LEEG"))
                PhRect().fill(Ph.olive).frame(width: 24, height: 1)
            }
            .font(Ph.text(12, .semibold))
            .phTracking(2.4)
            .foregroundStyle(Ph.tag)
            if shownAccounts.count == 1, let account = shownAccounts.first {
                Text(account).font(Ph.text(12)).foregroundStyle(Ph.ink2)
            }
            if let date = gmail.lastRefresh {
                Button {
                    Task { await gmail.reloadAll() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold))
                        Text(Ph.caps("BIJGEWERKT ") + DutchDate.time(date))
                    }
                    .font(Ph.text(10.5, .semibold))
                    .phTracking(1.4)
                    .foregroundStyle(Ph.ink2)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .phCard()
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func selectionBar(_ all: [PhoneMail]) -> some View {
        let picked = all.filter { chosen.contains($0.id) }
        let anyUnread = picked.contains(where: \.item.isUnread)
        if Ph.isGlas {
            // Glas: ronde iconen; archiveren is de blauwe handeling.
            return AnyView(HStack(spacing: PhSize.gap) {
                Button {
                    let threads = picked.map { (threadID: $0.item.threadID, account: $0.account) }
                    endSelection()
                    Task {
                        let done = await gmail.trash(threads)
                        appState.showToast(done == 1 ? "Mail in de prullenbak" : "\(done) mails in de prullenbak")
                    }
                } label: { Image(systemName: "trash").foregroundStyle(Ph.danger) }
                .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                .accessibilityLabel("Naar de prullenbak")
                Button {
                    stars.toggle(picked.map(\.item.threadID))
                    endSelection()
                } label: { Image(systemName: "star") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                .accessibilityLabel("Ster")
                Button {
                    let threads = picked.map { (threadID: $0.item.threadID, account: $0.account) }
                    Task { await gmail.setUnread(!anyUnread, threads) }
                    endSelection()
                } label: { Image(systemName: anyUnread ? "envelope.open" : "envelope.badge") }
                .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                .accessibilityLabel(anyUnread ? "Gelezen" : "Ongelezen")
                Spacer(minLength: 0)
                Button { archive(picked) } label: { Image(systemName: "archivebox") }
                    .buttonStyle(PhActionCircleStyle(enabled: !picked.isEmpty))
                    .accessibilityLabel("Archiveer")
            }
            .disabled(picked.isEmpty)
            .padding(.horizontal, PhSize.pad)
            .padding(.vertical, 10))
        }
        return AnyView(HStack(spacing: 6) {
            Button(Ph.caps("ARCHIVEER")) { archive(picked) }
                .buttonStyle(PhPrimaryStyle(height: 50))
            Button(Ph.caps(anyUnread ? "GELEZEN" : "ONGELEZEN")) {
                let threads = picked.map { (threadID: $0.item.threadID, account: $0.account) }
                Task { await gmail.setUnread(!anyUnread, threads) }
                endSelection()
            }
            .buttonStyle(PhSecondaryStyle(height: 50))
            Button(Ph.caps("STER")) {
                stars.toggle(picked.map(\.item.threadID))
                endSelection()
            }
            .buttonStyle(PhSecondaryStyle(height: 50))
            Button(Ph.caps("WEG")) {
                let threads = picked.map { (threadID: $0.item.threadID, account: $0.account) }
                endSelection()
                Task {
                    let done = await gmail.trash(threads)
                    appState.showToast(done == 1 ? "Mail in de prullenbak" : "\(done) mails in de prullenbak")
                }
            }
            .buttonStyle(PhSecondaryStyle(height: 50, tint: Ph.danger))
        }
        .disabled(picked.isEmpty)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Ph.paper)
        .overlay(alignment: .top) { PhRect().fill(Ph.rule).frame(height: 2) })
    }

    // MARK: Handelingen

    private func open(_ mail: PhoneMail) {
        if selecting {
            if chosen.contains(mail.id) { chosen.remove(mail.id) } else { chosen.insert(mail.id) }
            return
        }
        path.append(.thread(mail))
    }

    /// Na archiveren in een mail: de volgende in de lijst openen (of de vorige als het de laatste was); is die er niet,
    /// terug naar de lijst.
    private func openNext(after mail: PhoneMail) {
        guard !path.isEmpty else { return }
        let list = lists.visible
        // Op id: door het openen is hij gelezen, dus zijn labels zijn veranderd (`==` telt die mee).
        guard let index = list.firstIndex(where: { $0.id == mail.id }) else {
            path.removeLast()
            return
        }
        let next = index + 1 < list.count ? list[index + 1] : (index > 0 ? list[index - 1] : nil)
        if let next {
            path[path.count - 1] = .thread(next)
        } else {
            path.removeLast()
        }
    }

    private func archive(_ mails: [PhoneMail]) {
        let threads = mails.map { (threadID: $0.item.threadID, account: $0.account) }
        let starred = Set(threads.map(\.threadID).filter { stars.contains($0) })
        let detail = mails.count == 1 ? (mails[0].item.subject.isEmpty ? mails[0].item.senderDisplay : mails[0].item.subject)
                                      : "\(mails.count) mails"
        endSelection()
        Task {
            // Glas: de letters zakken weg, plopje, de rest schiet omhoog en de regel erboven deukt in.
            if PhoneWaterDrop.isOn, mails.count <= 3 {
                let ids = Set(mails.map(\.id))
                let list = lists.visible
                let above = list.firstIndex { ids.contains($0.id) }.flatMap { $0 > 0 ? list[$0 - 1].id : nil }
                await ListRemoval.run(plop: { PhSounds.play(PhSounds.poof) },
                                      start: { sinking.formUnion(ids) },
                                      remove: { threads.forEach { gmail.dropFromInbox($0.threadID) } },
                                      dent: { dented = $0 ? above : nil })
                sinking.subtract(ids)
            }
            let done = await gmail.archive(threads)
            guard done > 0 else { return appState.showToast("Archiveren mislukt") }
            PhoneUndo.shared.show("Gearchiveerd", detail: detail) {
                await PhoneGmail.shared.unarchive(threads, starred: starred)
            }
        }
    }

    private func endSelection() {
        chosen = []
        selecting = false
    }
}

// MARK: - Onderdelen

/// Een mail met de mailbox erbij (de lijst toont meer mailboxen tegelijk).
struct PhoneMail: Identifiable, Hashable {
    let item: GmailMailItem
    let account: String
    var id: String { item.id }

    /// Ook de labels tellen mee: anders ziet SwiftUI een gelezen mail als "hetzelfde" en blijft de rij oud.
    static func == (a: PhoneMail, b: PhoneMail) -> Bool {
        a.item.id == b.item.id && a.account == b.account && a.item.labels == b.item.labels
    }
    func hash(into hasher: inout Hasher) { hasher.combine(item.id) }
}

enum PhoneMailRoute: Hashable {
    case thread(PhoneMail)
    /// Mappen van een mailbox.
    case folders(String)
    case folder(PhoneFolderRef)
}

/// Eén mail in de lijst: afzender, mailbox, tijd, onderwerp en twee regels tekst.
struct PhoneMailRow: View {
    let mail: PhoneMail
    var showsBox = true
    var selecting = false
    var isChosen = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if selecting {
                // Glas: even breed als de avatar, zodat de tekst niet verspringt als je gaat kiezen.
                if Ph.isGlas { PhCheck(isOn: isChosen, size: 28).frame(width: 34, height: 34) }
                else { PhCheck(isOn: isChosen, size: 22).padding(.top, 6) }
            } else {
                PhAvatar(name: mail.item.senderDisplay, address: mail.item.fromAddress ?? "")
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    // Alleen bij ongelezen: een gelezen naam staat recht boven het onderwerp.
                    if mail.item.isUnread { Circle().fill(Ph.olive).frame(width: 7, height: 7) }
                    Text(mail.item.senderDisplay)
                        .font(Ph.text(15, mail.item.isUnread ? .semibold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if showsBox { PhBoxTag(text: PhoneGmail.shared.displayName(mail.account)) }
                    Text(PhoneMailSettings.timeText(mail.item.date))
                        .font(Ph.text(12.5))
                        .foregroundStyle(Ph.ink2)
                }
                Text(mail.item.subject.isEmpty ? "(geen onderwerp)" : mail.item.subject)
                    .font(Ph.text(14.5))
                    .lineLimit(1)
                Text(mail.item.snippet)
                    .font(Ph.text(13))
                    .foregroundStyle(Ph.ink2)
                    .lineLimit(2)
            }
            .foregroundStyle(Ph.ink)
        }
        // Glas: de avatar staat even ver van de bovenrand als van de zijrand, zodat hij in de ronde hoek past.
        .padding(.horizontal, Ph.isGlas ? 14 : 12)
        .padding(.vertical, Ph.isGlas ? 14 : 11)
        .overlay(alignment: .bottom) {
            PhRect().fill(Ph.hair).frame(height: 1).padding(.leading, Ph.isGlas ? 58 : 56)
        }
    }
}

/// De knop rechtsonder: limoen met inktrand en een harde schaduw.
struct PhFabStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        if Ph.isGlas {
            configuration.label
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(PhDeepBlue())
                .scaleEffect(configuration.isPressed ? 1.08 : 1)
                .animation(PhMotion.press, value: configuration.isPressed)
        } else {
            etiket(configuration)
        }
    }

    private func etiket(_ configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .foregroundStyle(Ph.onAccent)
            .frame(width: 58, height: 58)
            .background(
                PhRect().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                    .background(PhRect().fill(Ph.rule).offset(y: pressed ? 0 : 3))
                    .shadow(color: Ph.shade.opacity(0.18), radius: 8, y: 6)
            )
            .overlay(PhRect().strokeBorder(Ph.rule, lineWidth: 2))
            .offset(y: pressed ? 2 : 0)
    }
}

/// Eén mail op één regel (weergave compact): stip, afzender, onderwerp, mailbox, tijd.
struct PhoneMailCompactRow: View {
    let mail: PhoneMail
    var showsBox = true
    var selecting = false
    var isChosen = false

    var body: some View {
        let unread = mail.item.isUnread
        HStack(spacing: 8) {
            if selecting {
                PhCheck(isOn: isChosen, size: 18)
            } else {
                Circle().fill(unread ? Ph.olive : .clear).frame(width: 6, height: 6)
            }
            Text(mail.item.senderDisplay)
                .font(Ph.text(13.5, unread ? .semibold : .regular))
                .lineLimit(1)
                .frame(width: 98, alignment: .leading)
            Text(mail.item.subject.isEmpty ? "(geen onderwerp)" : mail.item.subject)
                .font(Ph.text(13.5))
                .foregroundStyle(unread ? Ph.ink : Ph.ink2)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsBox { PhBoxTag(text: PhoneGmail.shared.displayName(mail.account)) }
            Text(PhoneMailSettings.timeText(mail.item.date))
                .font(Ph.text(12))
                .monospacedDigit()
                .foregroundStyle(Ph.ink2)
                .frame(minWidth: 38, alignment: .trailing)
        }
        .foregroundStyle(Ph.ink)
        .padding(.leading, 9)
        .padding(.trailing, 10)
        .frame(height: 36)
        .overlay(alignment: .bottom) { PhRect().fill(Ph.hair).frame(height: 1) }
    }
}

/// Instellingen van de mail op de iPhone.
enum PhoneMailSettings {
    static let starRowsKey = "phone.stars.rows"
    static let lateDaysKey = "phone.stars.lateDays"
    static let urgentDaysKey = "phone.stars.urgentDays"
    /// Weergave van de inbox: "ruim" of "compact".
    static let densityKey = "phone.mail.density"
    /// Vegen naar links: "archief", "taak" of "ster"; naar rechts: "gelezen", "tijd" of "ster".
    static let swipeLeftKey = "phone.mail.swipeLeft"
    static let swipeRightKey = "phone.mail.swipeRight"
    static let swipeLeftOptions = ["archief", "taak", "ster"]
    static let swipeRightOptions = ["gelezen", "tijd", "ster"]
    /// Na archiveren in een mail: "volgende" of "lijst".
    static let afterArchiveKey = "phone.mail.afterArchive"
    /// Afbeeldingen laden: "altijd", "bekend" (klanten en eigen mailboxen) of "nooit".
    static let imagesKey = "phone.mail.images"
    /// Mailboxen die niet in Alle staan, één adres per regel.
    static let hiddenInAllKey = "phone.mail.hiddenInAll"
    /// Een timer starten bij het openen van mail van een bekende klant.
    static let clientTimerKey = "phone.mail.clientTimer"

    static func hiddenInAll(_ raw: String) -> Set<String> {
        Set(raw.split(separator: "\n").map(String.init))
    }

    /// De gekozen handeling vooraan, de rest erachter.
    static func order(_ first: String, in options: [String]) -> [String] {
        let chosen = options.contains(first) ? first : options[0]
        return [chosen] + options.filter { $0 != chosen }
    }

    static func days(since date: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date())).day ?? 0
    }

    /// Vandaag de tijd, anders dag/maand.
    static func timeText(_ date: Date?) -> String {
        guard let date else { return "" }
        if Calendar.current.isDateInToday(date) { return DutchDate.time(date) }
        return StarredMail.dayMonth(date)
    }
}
