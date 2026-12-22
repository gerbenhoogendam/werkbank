import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import WerkbankCore

/// Mail in kolommen: het hele venster toont de inboxen van een paar mailboxen naast elkaar. Klik op een mailbox bovenin
/// toont alleen die, ⌘-klik zet er een bij of haalt hem weg (wordt onthouden). Een klik kiest een mail, dubbelklik
/// opent hem als paneel; een mail naar een andere kolom slepen verhuist het gesprek naar die mailbox. Met het plusje
/// naast de mailboxen kies je een map (label) van een mailbox: die blijft als knop staan en is een kolom zoals een inbox
/// (alleen om te bekijken: er valt geen mail op te laten vallen).
@MainActor
@Observable
final class MailColumnsStore {
    static let shared = MailColumnsStore()
    static let accountsKey = "mailColumns.accounts"
    /// Gesprekken met een ster: alleen in Werkbank (Gmail krijgt geen ster), gaat mee naar je andere Macs.
    nonisolated static let starredKey = "mailColumns.starred"

    /// De vaste mappen: per map "mailbox␟label-id␟naam"; gaat mee naar je andere Macs.
    static let foldersKey = "mailColumns.folders"

    /// Een map van een mailbox als kolom.
    struct Folder: Hashable {
        var account: String
        var id: String
        var name: String

        private static let separator = "\u{1F}"
        /// De sleutel van de kolom (in `chosen`, `lists`, `loading` en `errors`); een mailbox heeft zijn adres.
        var key: String { ["map", account, id].joined(separator: Self.separator) }
        var stored: String { [account, id, name].joined(separator: Self.separator) }
        var title: String { name.split(separator: "/").last.map(String.init) ?? name }

        init(account: String, id: String, name: String) {
            self.account = account
            self.id = id
            self.name = name
        }

        init?(stored: String) {
            let parts = stored.components(separatedBy: Self.separator)
            guard parts.count == 3 else { return nil }
            self.init(account: parts[0], id: parts[1], name: parts[2])
        }
    }

    private(set) var isActive = false
    private(set) var folders: [Folder] = (UserDefaults.standard.stringArray(forKey: MailColumnsStore.foldersKey) ?? [])
        .compactMap(Folder.init(stored:))
    /// De gekozen kolommen: mailboxen en mappen (leeg: de eerste drie mailboxen).
    private(set) var chosen: [String] = UserDefaults.standard.stringArray(forKey: MailColumnsStore.accountsKey) ?? []
    private(set) var lists: [String: [GmailMailItem]] = [:]
    /// Per kolom waar Gmail verder gaat (onderaan verder laden); geen sleutel: alles staat er.
    private(set) var nextPages: [String: String] = [:]
    /// Kolommen die al verder geladen zijn: verversen laat dat staan.
    @ObservationIgnored private var pagedFurther: Set<String> = []
    private(set) var loadingMore: Set<String> = []
    private(set) var loading: Set<String> = []
    private(set) var errors: [String: String] = [:]
    /// De gekozen mails, over alle kolommen. Klik: één mail; ⌘-klik: erbij of eraf (ook in een andere kolom);
    /// ⇧-klik: alles in die kolom tussen de vorige klik en deze.
    private(set) var chosenIDs: Set<String> = []
    /// Een mail onder de bovenste regel van een opengeklikt gesprek, aangeklikt (de bovenste is dan de gekozen mail).
    private var earlier: MailThreadRows.Position?
    @ObservationIgnored private var anchor: (id: String, account: String)?
    private(set) var starredThreads: Set<String> = Set(UserDefaults.standard.stringArray(forKey: MailColumnsStore.starredKey) ?? [])

    /// Gesprekken die de app net uit de inbox haalde (archiveren, verplaatsen), met wanneer. Een verversing die al
    /// onderweg was, of een Gmail die nog even achterloopt, zet ze zo niet terug; een nieuwere mail erin wel.
    @ObservationIgnored private var removedAt: [String: Date] = [:]
    @ObservationIgnored private var refreshLoop: Task<Void, Never>?

    private init() {
        // Terug in Zwoegbank (of na een handeling in een ander venster of de mailmodus): de kolommen verversen.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let store = MailColumnsStore.shared
                if store.isActive { Task { await store.reloadAll() } }
            }
        }
        // Van een andere Mac binnengekomen (PreferencesSync): de sterren bijwerken.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let stored = Set(UserDefaults.standard.stringArray(forKey: MailColumnsStore.starredKey) ?? [])
                if stored != MailColumnsStore.shared.starredThreads { MailColumnsStore.shared.starredThreads = stored }
            }
        }
    }
    /// De kolom waar een mail boven hangt tijdens het slepen.
    var dropTarget: String?

    private let gmail = GmailSession.shared

    /// De kolommen in de gekozen volgorde (⌘3 zet GH, Support, Info, Notify); klikken in de balk sorteert ze weer zoals
    /// de mailboxen.
    var shown: [String] {
        let all = allKeys
        let picked = chosen.filter { all.contains($0) }
        return picked.isEmpty ? Array(gmail.accounts.prefix(3)) : picked
    }

    /// Alles wat een kolom kan zijn, in de volgorde van de knoppen: de mailboxen, dan de vaste mappen.
    private var allKeys: [String] { gmail.accounts + shownFolders.map(\.key) }

    /// De vaste mappen van de mailboxen die er nu zijn.
    var shownFolders: [Folder] { folders.filter { gmail.accounts.contains($0.account) } }

    func folder(_ key: String) -> Folder? { folders.first { $0.key == key } }

    /// Een map vastzetten en als kolom erbij zetten.
    func addFolder(_ folder: Folder) {
        if !folders.contains(where: { $0.key == folder.key }) {
            folders.append(folder)
            UserDefaults.standard.set(folders.map(\.stored), forKey: Self.foldersKey)
        }
        let current = shown
        if !current.contains(folder.key) { show(current + [folder.key]) }
        Task { await reload(folder.key) }
    }

    func removeFolder(_ key: String) {
        let current = shown.filter { $0 != key }
        folders.removeAll { $0.key == key }
        UserDefaults.standard.set(folders.map(\.stored), forKey: Self.foldersKey)
        lists[key] = nil
        nextPages[key] = nil
        pagedFurther.remove(key)
        show(current)
    }

    private func show(_ keys: [String]) {
        chosen = allKeys.filter { keys.contains($0) }
        UserDefaults.standard.set(chosen, forKey: Self.accountsKey)
    }

    /// De vaste vier van ⌘3, op de korte naam van de mailbox (of het deel voor de @).
    static let defaultColumns = Klantversie.aan ? [] : ["gh", "support", "info", "notify"]

    /// ⌘3: de kolommen GH, Support, Info en Notify openen; een naam die niet bestaat valt weg. Vindt hij er geen, dan
    /// blijven de kolommen zoals ze waren.
    func showDefaultColumns() {
        let all = gmail.accounts
        let matched = Self.defaultColumns.compactMap { name in
            all.first { gmail.displayName($0).lowercased() == name }
                ?? all.first { GmailSession.shortName($0).lowercased() == name }
        }
        if !matched.isEmpty {
            chosen = matched
            UserDefaults.standard.set(chosen, forKey: Self.accountsKey)
        }
        if isActive {
            Task { await reloadAll() }
        } else {
            open()
        }
    }

    var unreadCount: Int { shown.reduce(0) { $0 + (lists[$1]?.filter(\.isUnread).count ?? 0) } }

    func toggle() { isActive ? close() : open() }

    func open() {
        let mailMode = MailModeStore.store(for: WindowViews.shared.here)
        if mailMode.isActive { mailMode.close(animated: false) }
        WindowViews.shared.mail = WindowViews.shared.here
        withAnimation(.easeOut(duration: 0.2)) { isActive = true }   // de weergave laadt de lijsten (`.task`)
        // Zolang de kolommen open staan elke minuut verversen: wat elders (telefoon, Gmail) gebeurde komt zo vanzelf mee.
        refreshLoop?.cancel()
        refreshLoop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self, self.isActive, !Task.isCancelled else { return }
                await self.reloadAll()
            }
        }
    }

    func close() {
        withAnimation(.easeOut(duration: 0.2)) { isActive = false }
        chosenIDs = []
        refreshLoop?.cancel()
        refreshLoop = nil
    }

    /// Klik op een mailbox: alleen die. ⌘-klik: erbij of eraf (de laatste blijft staan).
    func tap(_ account: String) {
        var current = shown
        if NSEvent.modifierFlags.contains(.command) {
            if let index = current.firstIndex(of: account) {
                guard current.count > 1 else { return }
                current.remove(at: index)
            } else {
                current.append(account)
            }
        } else {
            current = [account]
        }
        show(current)
        if lists[account] == nil, shown.contains(account) { Task { await reload(account) } }
    }

    // MARK: Lijsten

    func reloadAll() async {
        await withTaskGroup(of: Void.self) { group in
            for account in shown { group.addTask { await self.reload(account) } }
        }
    }

    func reload(_ account: String) async {
        loading.insert(account)
        defer { loading.remove(account) }
        do {
            let (mailbox, request) = source(account)
            let page = try await gmail.mailPage(request, account: mailbox, maxResults: 50)
            note(page.items, in: mailbox)
            var fresh = Self.newestFirst(page.items)
            if pagedFurther.contains(account), let oldest = fresh.last?.date {
                // Al verder geladen: wat ouder is dan de eerste bladzijde blijft staan, en ook waar het verder gaat.
                let threads = Set(fresh.map(\.threadID))
                fresh += (lists[account] ?? []).filter { ($0.date ?? .distantPast) < oldest && !threads.contains($0.threadID) }
            } else if nextPages[account] != page.next {
                nextPages[account] = page.next
            }
            if folder(account) == nil { fresh = withoutRemoved(fresh) }
            // Alleen als er iets veranderde: alle kolommen kijken naar `lists` en tekenden anders elke minuut opnieuw.
            if lists[account] != fresh { lists[account] = fresh }
            if errors[account] != nil { errors[account] = nil }
        } catch {
            errors[account] = error.localizedDescription
        }
    }

    /// Onderaan een kolom: de volgende bladzijde van Gmail. Mislukt het, dan opnieuw als het laadpunt weer in beeld komt.
    func loadMore(_ account: String) async {
        guard let token = nextPages[account], loadingMore.insert(account).inserted else { return }
        defer { loadingMore.remove(account) }
        let (mailbox, request) = source(account)
        guard let page = try? await gmail.mailPage(request, account: mailbox, maxResults: 50, pageToken: token),
              nextPages[account] == token else { return }   // mislukt, of intussen een andere kolom
        note(page.items, in: mailbox)
        let threads = Set((lists[account] ?? []).map(\.threadID))
        let more = Self.newestFirst(page.items).filter { !threads.contains($0.threadID) }
        lists[account] = (lists[account] ?? []) + (folder(account) == nil ? withoutRemoved(more) : more)
        nextPages[account] = page.next
        pagedFurther.insert(account)
    }

    /// Mailbox en vraag van een kolom: Postvak IN van een mailbox, of een map.
    private func source(_ account: String) -> (mailbox: String, request: MailListRequest) {
        let folder = folder(account)
        let mailFolder = folder.map { MailFolder.label(account: $0.account, id: $0.id, name: $0.name) } ?? .inbox
        return (folder?.account ?? account, MailSearch.request(text: "", folder: mailFolder))
    }

    private func note(_ items: [GmailMailItem], in mailbox: String) {
        for item in items {
            gmail.note(account: mailbox, forMessageID: item.id)
            gmail.note(account: mailbox, forMessageID: item.threadID)
        }
    }

    private static func newestFirst(_ items: [GmailMailItem]) -> [GmailMailItem] {
        items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// Gearchiveerd of verplaatst (waar dan ook in de app): uit de kolommen. Een ster gaat mee weg: gearchiveerd is klaar.
    func removeThread(_ threadID: String) {
        removedAt[threadID] = .now
        for key in Array(lists.keys) where folder(key) == nil { lists[key]?.removeAll { $0.threadID == threadID } }
        // Een map toont wat er echt in zit (gearchiveerd blijft er staan, weggegooid niet): opnieuw ophalen.
        // shortcut: vaste wachttijd tot Gmail de handeling verwerkt heeft, vervangen als een map achterloopt.
        for key in shown where folder(key) != nil && lists[key]?.contains(where: { $0.threadID == threadID }) == true {
            Task {
                try? await Task.sleep(for: .seconds(2))
                await reload(key)
            }
        }
        if starredThreads.contains(threadID) { setStarred(false, threadIDs: [threadID]) }
    }

    /// Terug in de inbox (⌘Z na archiveren, opvolgen): mag weer in de kolommen staan.
    func restored(_ threadID: String) {
        removedAt[threadID] = nil
        if isActive { Task { await reloadAll() } }
    }

    /// Een inboxlijst zonder wat de app er net uit haalde (zie `removedAt`); na twee minuten vervalt dat.
    private func withoutRemoved(_ items: [GmailMailItem]) -> [GmailMailItem] {
        removedAt = removedAt.filter { $0.value > .now.addingTimeInterval(-120) }
        guard !removedAt.isEmpty else { return items }
        return items.filter { item in removedAt[item.threadID].map { (item.date ?? .distantPast) > $0 } ?? true }
    }

    /// Gelezen of ongelezen gezet (waar dan ook in de app).
    func noteUnread(_ unread: Bool, threadID: String) {
        for key in Array(lists.keys) {
            guard let index = lists[key]?.firstIndex(where: { $0.threadID == threadID }) else { continue }
            var labels = lists[key]?[index].labels.filter { $0 != "UNREAD" } ?? []
            if unread { labels.append("UNREAD") }
            lists[key]?[index].labels = labels
        }
    }

    func account(of threadID: String) -> String? {
        // Eerst de inboxen; staat het gesprek alleen in een map, dan de mailbox van die map.
        let keys = lists.filter { $0.value.contains { $0.threadID == threadID } }.keys
        return keys.first { folder($0) == nil } ?? keys.first.flatMap { folder($0)?.account }
    }

    // MARK: Kiezen

    /// De mails van een kolom zoals ze onder elkaar staan: eerst die met een ster.
    func order(_ account: String) -> [GmailMailItem] {
        let items = lists[account] ?? []
        return items.filter { isStarred($0) } + items.filter { !isStarred($0) }
    }

    func click(_ item: GmailMailItem, in account: String) {
        earlier = nil
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if chosenIDs.contains(item.id) { chosenIDs.remove(item.id) } else { chosenIDs.insert(item.id) }
            anchor = (item.id, account)
        } else if flags.contains(.shift), let anchor, anchor.account == account {
            let ids = order(account).map(\.id)
            if let from = ids.firstIndex(of: anchor.id), let to = ids.firstIndex(of: item.id) {
                chosenIDs.formUnion(ids[min(from, to)...max(from, to)])
            }
        } else {
            chosenIDs = [item.id]
            anchor = (item.id, account)
        }
    }

    /// De gekozen mails die nog in de kolommen staan.
    var chosenMails: [GmailMailItem] {
        shown.flatMap { order($0) }.filter { chosenIDs.contains($0.id) }
    }

    func clearChoice() { chosenIDs = [] }

    // MARK: Gesprek openklikken

    /// De aangeklikte mail onder de bovenste regel van `item` (nil: geen, of de bovenste zelf).
    func chosenEarlier(of item: GmailMailItem) -> String? {
        guard chosenIDs == [item.id], let earlier, earlier.head == item.id,
              MailThreadRowsStore.shared.isOpen(item.threadID) else { return nil }
        return earlier.earlier
    }

    /// Klik op een regel van een opengeklapt gesprek (de bovenste of een mail eronder): het gesprek als paneel, met
    /// alleen die mail open en in beeld; de andere mails staan dicht.
    func open(_ id: String, of item: GmailMailItem, in account: String) {
        chosenIDs = [item.id]
        anchor = (item.id, account)
        earlier = id == item.id ? nil : MailThreadRows.Position(head: item.id, earlier: id)
        var ref = MailRef(message: item.summary)
        ref.focus = id
        PanelStore.shared.open(.mail(ref))
    }

    /// Het getal onder het logo: open of dicht. Dicht met een mail eronder gekozen: terug naar de bovenste.
    func toggleThread(_ item: GmailMailItem) {
        let rows = MailThreadRowsStore.shared
        rows.toggle(item.threadID)
        if !rows.isOpen(item.threadID), earlier?.head == item.id { earlier = nil }
    }

    /// De ene gekozen mail en zijn kolom (de toetsen werken alleen met één gekozen mail).
    private var single: (item: GmailMailItem, account: String)? {
        guard chosenIDs.count == 1, let id = chosenIDs.first else { return nil }
        for account in shown {
            if let item = order(account).first(where: { $0.id == id }) { return (item, account) }
        }
        return nil
    }

    /// → en ←: het gekozen gesprek open- of dichtklappen.
    func setThreadOpen(_ open: Bool) -> Bool {
        let rows = MailThreadRowsStore.shared
        guard let item = single?.item, rows.count(item.threadID) != nil, rows.isOpen(item.threadID) != open else { return false }
        toggleThread(item)
        return true
    }

    /// j/k: de volgende of vorige regel in de kolom van de gekozen mail, ook langs de mails van een open gesprek.
    func step(_ delta: Int) -> Bool {
        guard let (item, account) = single else { return false }
        let items = order(account)
        let rows = MailThreadRowsStore.shared
        let threads = Dictionary(items.map { ($0.id, $0.threadID) }, uniquingKeysWith: { first, _ in first })
        let positions = MailThreadRows.positions(heads: items.map(\.id)) { head in
            threads[head].map { rows.earlier($0, head: head).map(\.id) } ?? []
        }
        let current = MailThreadRows.Position(head: item.id, earlier: chosenEarlier(of: item))
        guard let next = MailThreadRows.step(current, by: delta, in: positions) else { return false }
        chosenIDs = [next.head]
        anchor = (next.head, account)
        earlier = next.earlier.map { MailThreadRows.Position(head: next.head, earlier: $0) }
        return true
    }

    /// E: het gesprek van de gekozen mail archiveren (alles, ook de mails eronder) en de volgende in de kolom kiezen.
    func archiveSingle() -> Bool {
        guard let (item, account) = single else { return false }
        let items = order(account).filter { $0.threadID != item.threadID }
        let index = order(account).firstIndex { $0.id == item.id } ?? 0
        archive(item)
        if !items.isEmpty {
            chosenIDs = [items[min(index, items.count - 1)].id]
            anchor = (items[min(index, items.count - 1)].id, account)
        }
        earlier = nil
        return true
    }

    // MARK: Handelingen

    func archive(_ item: GmailMailItem) {
        chosenIDs.remove(item.id)
        Task { await gmail.archiveMessage(item.summary, appState: AppState.shared) }
    }

    // MARK: Ster (alleen in Werkbank)

    func isStarred(_ item: GmailMailItem) -> Bool { starredThreads.contains(item.threadID) }

    func setStarred(_ starred: Bool, threadIDs: [String]) {
        withAnimation(.easeOut(duration: 0.2)) {
            if starred { starredThreads.formUnion(threadIDs) } else { starredThreads.subtract(threadIDs) }
        }
        UserDefaults.standard.set(starredThreads.sorted(), forKey: Self.starredKey)
    }

    func toggleStar(_ item: GmailMailItem) {
        setStarred(!isStarred(item), threadIDs: [item.threadID])
    }

    /// De gekozen gesprekken (elk één keer).
    private func chosenThreads() -> [(threadID: String, account: String?)] {
        var seen: Set<String> = []
        return chosenMails.compactMap { item in
            guard seen.insert(item.threadID).inserted else { return nil }
            return (threadID: item.threadID, account: account(of: item.threadID))
        }
    }

    func archiveChosen() {
        let threads = chosenThreads()
        chosenIDs = []
        Task {
            let done = await gmail.archiveBulk(threadIDs: threads.map(\.threadID))
            AppState.shared.showToast(done.count == 1 ? "Mail gearchiveerd in Gmail" : "\(done.count) mails gearchiveerd in Gmail")
        }
    }

    func trashChosen() {
        let threads = chosenThreads()
        chosenIDs = []
        Task {
            let done = await gmail.trashBulk(threadIDs: threads.map(\.threadID))
            AppState.shared.showToast(done.count == 1 ? "Mail in de prullenbak" : "\(done.count) mails in de prullenbak")
        }
    }

    /// Staat er één ongelezen tussen, dan alles gelezen; anders alles ongelezen.
    func toggleUnreadChosen() {
        let unread = !chosenMails.contains(where: \.isUnread)
        let threads = chosenThreads()
        Task {
            let done = await gmail.setUnread(unread, threads: threads)
            AppState.shared.showToast("\(done) \(done == 1 ? "mail" : "mails") \(unread ? "ongelezen" : "gelezen")")
        }
    }

    /// Hebben ze allemaal een ster, dan gaan die eraf; anders krijgen ze er allemaal een.
    func toggleStarChosen() {
        setStarred(!chosenMails.allSatisfy { isStarred($0) }, threadIDs: chosenThreads().map(\.threadID))
    }

    /// Een mail op een andere kolom laten vallen: het gesprek verhuist naar die mailbox.
    func move(threadID: String, messageID: String, to target: String) {
        guard let source = account(of: threadID), source != target else { return }
        PanelStore.shared.closeMail(messageID: messageID, snapshot: false)
        lists[source]?.removeAll { $0.threadID == threadID }
        Task {
            await gmail.moveThread(threadID: threadID, messageID: messageID, from: source, to: target,
                                   appState: AppState.shared)
            await reload(target)
            await reload(source)
        }
    }
}

// MARK: - Weergave

struct MailColumnsView: View {
    private let store = MailColumnsStore.shared
    private let gmail = GmailSession.shared
    private let mailMode = MailModeStore.shared
    @State private var keyMonitor: Any?
    @State private var pickingFolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            HStack(alignment: .top, spacing: 10) {
                ForEach(store.shown, id: \.self) { account in
                    MailColumn(account: account)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .background(ThingsColor.mailBackground)
        // ⌘F: het uitgebreide zoeken van de mailmodus, over de kolommen.
        .overlay {
            if mailMode.sheet == .search {
                MailModeSheetHost(sheet: .search, item: nil)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: mailMode.sheet)
        .task { await store.reloadAll() }
        .onAppear(perform: installKeys)
        .onDisappear {
            removeKeys()
            if mailMode.sheet == .search, !mailMode.isActive { mailMode.closeSheet() }
        }
    }

    /// ⌘F opent het zoeken (ook vanuit een veld); Esc sluit het weer, en niet de kolommen.
    private func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event) } ? nil : event
        }
    }

    private func removeKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard store.isActive, !mailMode.isActive, event.window === DuoWindowFold.shared.mainWindow,
              !PanelStore.shared.hasFocusPanels else { return false }
        if mailMode.sheet == .search {
            guard event.keyCode == 53 else { return false }
            mailMode.closeSheet()
            return true
        }
        // Esc met meer gekozen mails: eerst de keuze weg, niet de kolommen.
        if event.keyCode == 53, store.chosenMails.count > 1 {
            store.clearChoice()
            return true
        }
        if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "f" {
            mailMode.openSheet(.search)
            return true
        }
        // Eén gekozen mail: dezelfde toetsen als in de mailmodus voor open- en dichtklappen, j/k en archiveren.
        guard !(event.window?.firstResponder is NSText), let action = MailModeKeys.action(for: event) else { return false }
        switch action {
        case .expand: return store.setThreadOpen(true)
        case .collapse: return store.setThreadOpen(false)
        case .next: return store.step(1)
        case .previous: return store.step(-1)
        case .archive: return store.archiveSingle()
        default: return false
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 20) {
            // Terug naar de werkbank (ook met Esc of ⌘1).
            Button {
                store.close()
            } label: {
                Image(systemName: "rectangle.split.3x1.fill")
                    .font(.werk(size: 14, weight: .medium))
                    .frame(width: 32, height: 32)
                    .foregroundStyle(ThingsColor.onAccent)
                    .background(RoundedRectangle(cornerRadius: min(6, ThingsMetrics.cardRadius), style: .continuous)
                        .fill(ThemeStore.shared.look == .etiket ? Etiket.lime : ThingsColor.accent))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Kolommen sluiten (Esc)")
            .accessibilityLabel("Kolommen sluiten")
            MailHeaderTitle(title: "Mail", unread: store.unreadCount, total: 0, mailbox: "")
                .lineLimit(1)
                .fixedSize()
            if store.chosenMails.count > 1 {
                ColumnsChoiceBar()
            } else {
                HStack(spacing: 4) {
                    ForEach(gmail.accounts, id: \.self) { account in
                        MailboxTab(title: gmail.displayName(account), isOn: store.shown.contains(account), fitsContent: true) {
                            store.tap(account)
                        }
                        .help("\(account) · ⌘-klik om erbij te zetten of weg te halen")
                    }
                    ForEach(store.shownFolders, id: \.key) { folder in
                        MailboxTab(title: folder.title, isOn: store.shown.contains(folder.key), fitsContent: true) {
                            store.tap(folder.key)
                        }
                        .help("\(folder.account) · \(folder.name) · ⌘-klik om erbij te zetten of weg te halen")
                        .contextMenu { Button("Map weghalen") { store.removeFolder(folder.key) } }
                    }
                    addFolderButton
                }
            }
            Spacer(minLength: 0)
            // Dezelfde knoppen als in de kop van de mailmodus.
            Button {
                Task { await store.reloadAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.werk(size: 13, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .iconHover()
            .buttonStyle(.plain)
            .foregroundStyle(ThingsColor.textSecondary)
            // Met een geopende mail is ⌘R allen beantwoorden (`MailWindow`).
            .keyboardShortcut(PanelStore.shared.hasFocusPanels ? nil : KeyboardShortcut("r", modifiers: .command))
            .help("Verversen (⌘R)")
            .accessibilityLabel("Verversen")
            Button {
                DefaultMailApp.composeNew()
            } label: {
                Label("Nieuwe mail", systemImage: "square.and.pencil")
            }
            .buttonStyle(MailModeButtonStyle(prominent: true))
            .help("Nieuwe mail (⌘N)")
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }
}

extension MailColumnsView {
    /// Het plusje achter de mailboxen: een map van een mailbox als vaste kolom erbij.
    @ViewBuilder fileprivate var addFolderButton: some View {
        Group {
            if ThemeStore.shared.look == .glas {
                MailGlassButton(surface: ThemeStore.shared.rgb(.mailHeader), height: 26, width: 26,
                                action: { pickingFolder = true }) {
                    Image(systemName: "plus")
                }
            } else {
                Button { pickingFolder = true } label: {
                    Image(systemName: "plus")
                        .font(.werk(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .help("Map als kolom")
        .accessibilityLabel("Map als kolom")
        .popover(isPresented: $pickingFolder, arrowEdge: .bottom) {
            ColumnFolderPicker { folder in
                pickingFolder = false
                store.addFolder(folder)
            }
        }
    }
}

/// De mappen (labels) van één mailbox; een klik zet de map vast als kolom.
private struct ColumnFolderPicker: View {
    let onPick: (MailColumnsStore.Folder) -> Void
    private let gmail = GmailSession.shared
    private let mailMode = MailModeStore.shared
    private let store = MailColumnsStore.shared
    @State private var account = GmailSession.shared.accounts.first ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(gmail.accounts, id: \.self) { each in
                    MailboxTab(title: gmail.displayName(each), isOn: each == account, fitsContent: true) { account = each }
                }
            }
            .fixedSize()
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(mailMode.labelsByAccount[account] ?? []) { label in
                        let folder = MailColumnsStore.Folder(account: account, id: label.id, name: label.name)
                        let isSaved = store.folder(folder.key) != nil
                        Button { onPick(folder) } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "folder")
                                    .font(.werk(size: 12, weight: .medium))
                                    .foregroundStyle(isSaved ? ThingsColor.accent : ThingsColor.textSecondary)
                                    .frame(width: 16)
                                Text(label.leaf)
                                    .font(.werk(size: 12.5, weight: isSaved ? .semibold : .regular))
                                    .foregroundStyle(ThingsColor.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.leading, 8 + CGFloat(label.depth) * 14)
                            .padding(.trailing, 8)
                            .frame(height: 28)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(height: 320)
        }
        .padding(14)
        .frame(minWidth: 260)
        .task { await mailMode.refreshLabels() }
    }
}

/// Eén kolom: de naam, het aantal ongelezen en de inbox van een mailbox of de mails van een map.
private struct MailColumn: View {
    let account: String
    private let store = MailColumnsStore.shared
    private let gmail = GmailSession.shared

    private let threads = MailThreadRowsStore.shared

    private var items: [GmailMailItem] { store.lists[account] ?? [] }
    private var starred: [GmailMailItem] { items.filter { store.isStarred($0) } }

    /// Een gesprek: de regel van de nieuwste mail en, opengeklikt, de andere mails eronder.
    private func row(_ item: GmailMailItem) -> some View {
        let earlier = store.chosenEarlier(of: item)
        return MailThreadBlock(item: item, chosen: earlier, onPick: { store.open($0.id, of: item, in: account) }) {
            GmailRow(message: item.summary,
                     isBusy: gmail.busyMessageIDs.contains(item.id),
                     isSelected: store.chosenIDs.contains(item.id) && earlier == nil,
                     showsActionsWhenSelected: store.chosenIDs.count <= 1,
                     onStar: { store.toggleStar(item) },
                     threadCount: threads.count(item.threadID),
                     threadIsOpen: threads.isOpen(item.threadID),
                     onToggleThread: { store.toggleThread(item) },
                     onSelect: {
                         // Opengeklapt gesprek: de bovenste mail opent het gesprek (⌘- en ⇧-klik kiezen zoals altijd).
                         if threads.isOpen(item.threadID), NSEvent.modifierFlags.intersection([.command, .shift]).isEmpty {
                             store.open(item.id, of: item, in: account)
                         } else {
                             store.click(item, in: account)
                         }
                     },
                     onArchive: { store.archive(item) },
                     onDragStarted: {})
        }
        .id(item.id)
    }
    private var others: [GmailMailItem] { items.filter { !store.isStarred($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                if let folder = store.folder(account) {
                    ThemedHeading(title: folder.title)
                    Text(gmail.displayName(folder.account))
                        .font(.werk(size: 11, weight: .semibold))
                        .foregroundStyle(ThingsColor.textSecondary)
                } else {
                    ThemedHeading(title: gmail.displayName(account))
                }
                Spacer(minLength: 6)
                let unread = items.filter(\.isUnread).count
                if unread > 0 {
                    Text(unread == 1 ? "1 ongelezen" : "\(unread) ongelezen")
                        .font(.werk(size: 11, weight: .semibold))
                        .foregroundStyle(Color.fieldLabel)
                }
                if store.loading.contains(account) { ProgressView().controlSize(.mini) }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            Rectangle().fill(ThingsColor.separator).frame(height: 1)
            if let error = store.errors[account], items.isEmpty {
                Text(error)
                    .font(.werk(size: 11.5))
                    .foregroundStyle(ThingsColor.deadline)
                    .padding(12)
            }
            if !starred.isEmpty { starredBand }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: MailLook.cardRows ? 2 : 0) {
                        PoofForEach(others) { item in
                            row(item)
                            if !MailLook.cardRows, !threads.isOpen(item.threadID) {
                                Rectangle().fill(ThingsColor.separator).frame(height: 1).padding(.horizontal, 12)
                            }
                        }
                        // Onderaan: de volgende bladzijde van Gmail, zodra dit in beeld komt; na elke bladzijde opnieuw.
                        if let next = store.nextPages[account] {
                            ProgressView().controlSize(.small).opacity(store.loadingMore.contains(account) ? 1 : 0)
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .onAppear { Task { await store.loadMore(account) } }
                                .id(next)
                        }
                    }
                    .padding(.horizontal, MailLook.cardRows ? 6 : 0)
                    .padding(.vertical, MailLook.cardRows ? 4 : 0)
                }
                .scrollIndicators(.never)
                // j/k: de gekozen mail in beeld houden.
                .onChange(of: store.chosenIDs) { _, ids in
                    guard ids.count == 1, let id = ids.first, others.contains(where: { $0.id == id }) else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ThingsColor.mailHeaderBackground)
        .overlay {
            if store.dropTarget == account {
                RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous)
                    .fill(ThingsColor.accent.opacity(0.08))
                    .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous))
        // Verplaatsen, geen kopie: de cursor toont ook verplaatsen (geen groen plusje).
        // Een map is om te bekijken: daar valt niets op te laten vallen.
        .onDrop(of: store.folder(account) == nil ? [.gmailMessage] : [], delegate: ColumnMoveDrop(account: account))
    }
}

/// Een mail op een kolom laten vallen: het gesprek verhuist naar die mailbox (verplaatsen, nooit kopiëren).
struct ColumnMoveDrop: DropDelegate {
    let account: String

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.gmailMessage]) }

    func dropEntered(info: DropInfo) { MailColumnsStore.shared.dropTarget = account }

    func dropExited(info: DropInfo) {
        if MailColumnsStore.shared.dropTarget == account { MailColumnsStore.shared.dropTarget = nil }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        MailColumnsStore.shared.dropTarget = nil
        guard let provider = info.itemProviders(for: [.gmailMessage]).first else { return false }
        MailDragState.shared.noteDropped()
        let target = account
        provider.loadDataRepresentation(forTypeIdentifier: UTType.gmailMessage.identifier) { data, _ in
            guard let data, let payload = try? JSONDecoder().decode(GmailDragPayload.self, from: data) else { return }
            Task { @MainActor in
                MailColumnsStore.shared.move(threadID: payload.threadID, messageID: payload.messageID, to: target)
            }
        }
        return true
    }
}

// MARK: - Ster

extension ThingsColor {
    /// De datum van een mail met een ster die al meer dan 4 dagen ligt: knaloranje.
    static let starLate = Color(red: 1, green: 0x6A / 255, blue: 0)
    /// Meer dan 6 dagen: knalrood/fuchsia.
    static let starOverdue = Color(red: 1, green: 0, blue: 0x55 / 255)
}

extension MailColumn {
    /// De mails met een ster: bovenin, elk op een compacte regel. Meer dan vijf: die scrollen binnen de band.
    @ViewBuilder var starredBand: some View {
        let etiket = ThemeStore.shared.look == .etiket
        let rows = VStack(spacing: 0) {
            ForEach(starred) { item in
                StarredMailRow(item: item, account: account)
                if item.id != starred.last?.id {
                    Rectangle().fill(ThingsColor.separator.opacity(0.6)).frame(height: 1)
                }
            }
        }
        Group {
            if starred.count > 5 {
                ScrollView { rows }
                    .scrollIndicators(.never)
                    .frame(height: 5 * 44)
            } else {
                rows
            }
        }
        .background(Color.primary.opacity(0.03))
        .overlay(alignment: .bottom) {
            Rectangle().fill(etiket ? ThingsColor.textPrimary : ThingsColor.separator).frame(height: etiket ? 2 : 1)
        }
    }
}

/// Eén mail met een ster: ster, datum (dag/maand, oranje of rood als hij blijft liggen), voornaam en onderwerp; daaronder
/// de inhoud op één regel. Klik kiest, dubbelklik opent, slepen verhuist hem naar een andere kolom.
private struct StarredMailRow: View {
    let item: GmailMailItem
    let account: String
    private let store = MailColumnsStore.shared
    @State private var isHovering = false

    var body: some View {
        let selected = store.chosenIDs.contains(item.id)
        HStack(alignment: .top, spacing: 8) {
            StarButton { store.toggleStar(item) }
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    if let date = item.date { dateText(date) }
                    Text(StarredMail.firstName(item.fromName, address: item.fromAddress))
                        .font(.werk(size: 13, weight: item.isUnread ? .semibold : .medium))
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(1)
                        .layoutPriority(1)
                    Text(item.subject)
                        .font(.werk(size: 13))
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(1)
                }
                if !item.snippet.isEmpty {
                    Text(StarredMail.oneLine(item.snippet))
                        .font(.werk(size: 11.5))
                        .foregroundStyle(ThingsColor.textTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            // Eerst dubbelklik, dan enkele klik: anders wint de enkele klik altijd.
            .onTapGesture(count: 2) { PanelStore.shared.open(.mail(MailRef(message: item.summary))) }
            .onTapGesture { store.click(item, in: account) }
            .onDrag { GmailSession.shared.dragProvider(for: item.summary) }
            .contextMenu {
                Button("Openen") { PanelStore.shared.open(.mail(MailRef(message: item.summary))) }
                Button("Afdrukken…") { MailPrint.start(MailRef(message: item.summary)) }
                Button(item.isUnread ? "Markeer als gelezen" : "Markeer als ongelezen") {
                    Task { await GmailSession.shared.toggleUnread(item.summary, appState: AppState.shared) }
                }
                Button("Ster eraf") { store.toggleStar(item) }
                Button("Archiveren") { store.archive(item) }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 6)
        .background {
            if selected {
                Rectangle().fill(ThingsColor.selection).overlay(Color.primary.opacity(0.06))
            } else if isHovering {
                Rectangle().fill(ThingsColor.selection.opacity(0.5))
            }
        }
        .opacity(GmailSession.shared.busyMessageIDs.contains(item.id) ? 0.5 : 1)
        .onHover { isHovering = $0 }
    }

    private func dateText(_ date: Date) -> some View {
        let age = StarredMail.age(of: date, now: .now)
        let color: Color = switch age {
        case .fresh: ThingsColor.textSecondary
        case .late: ThingsColor.starLate
        case .overdue: ThingsColor.starOverdue
        }
        return Text(StarredMail.dayMonth(date))
            .font(.werk(size: 12, weight: age == .fresh ? .regular : .semibold))
            .monospacedDigit()
            .foregroundStyle(color)
    }
}

/// De ster voor een mail met een ster: verzonken (schaduw aan de binnenkant), bij aanwijzen komt hij omhoog met een
/// schaduw eronder. Geen lijn erom: de schaduw houdt hem ook in licht leesbaar.
private struct StarButton: View {
    let action: () -> Void
    @State private var isHovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let fill = ThemeStore.shared.look == .etiket ? Etiket.lime : ThingsColor.accent
        let light = scheme == .light
        let inner = light ? ThingsColor.textSecondary : Color.black.opacity(0.9)
        let drop = light ? ThingsColor.textSecondary.opacity(0.6) : Color.black.opacity(0.8)
        Button(action: action) {
            Image(systemName: "star.fill")
                .font(.werk(size: 14))
                .foregroundStyle(fill.shadow(.inner(color: isHovering ? .clear : inner, radius: 0.6, x: 0.35, y: 0.9)))
            .offset(y: isHovering ? -1.5 : 0)
            .shadow(color: isHovering ? drop : .clear, radius: 0.8, y: 1.5)
            .frame(width: 16, height: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.timingCurve(0.2, 0.8, 0.3, 1, duration: 0.2)) { isHovering = hovering }
        }
        .help("Ster eraf")
        .accessibilityLabel("Ster eraf")
    }
}

// MARK: - Keuze over de kolommen

/// Zolang er meer mails gekozen zijn (⌘-klik, ook in verschillende kolommen): in plaats van de mailboxknoppen.
private struct ColumnsChoiceBar: View {
    private let store = MailColumnsStore.shared

    var body: some View {
        let chosen = store.chosenMails
        let etiket = ThemeStore.shared.look == .etiket
        let anyUnread = chosen.contains(where: \.isUnread)
        let allStarred = chosen.allSatisfy { store.isStarred($0) }
        HStack(spacing: 6) {
            Text(caption("\(chosen.count) gekozen"))
                .font(.werk(size: 12, weight: .semibold))
                .tracking(etiket ? 1.8 : 0)
                .foregroundStyle(ThingsColor.backgroundContent)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: etiket ? 0 : min(6, ThingsMetrics.cardRadius), style: .continuous)
                    .fill(ThingsColor.textPrimary))
            Button { store.archiveChosen() } label: {
                Label(caption("Archiveer"), systemImage: "archivebox")
            }
            .buttonStyle(ChoiceButtonStyle(kind: .primary))
            Button { store.toggleUnreadChosen() } label: {
                Label(caption(anyUnread ? "Gelezen" : "Ongelezen"), systemImage: anyUnread ? "envelope.open" : "envelope.badge")
            }
            .buttonStyle(ChoiceButtonStyle(kind: .plain))
            Button { store.toggleStarChosen() } label: {
                Label(caption(allStarred ? "Ster eraf" : "Ster"), systemImage: allStarred ? "star.slash" : "star")
            }
            .buttonStyle(ChoiceButtonStyle(kind: .plain))
            Button { store.trashChosen() } label: {
                Label(caption("Verwijder"), systemImage: "trash")
            }
            .buttonStyle(ChoiceButtonStyle(kind: .danger))
            .help("Naar de prullenbak in Gmail (⌘Z zet ze terug)")
            Button { store.clearChoice() } label: {
                Image(systemName: "xmark")
                    .font(.werk(size: 11, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Niets meer gekozen (Esc)")
        }
    }

    private func caption(_ text: String) -> String {
        ThemeStore.shared.look == .etiket ? text.uppercased() : text
    }
}

private struct ChoiceButtonStyle: ButtonStyle {
    enum Kind { case primary, plain, danger }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        let etiket = ThemeStore.shared.look == .etiket
        let shape = RoundedRectangle(cornerRadius: etiket ? 0 : min(6, ThingsMetrics.cardRadius), style: .continuous)
        let tint: Color = kind == .danger ? ThingsColor.deadline : ThingsColor.textPrimary
        return configuration.label
            .labelStyle(.titleAndIcon)
            .font(.werk(size: 12, weight: .semibold))
            .tracking(etiket ? 1.8 : 0)
            .foregroundStyle(kind == .primary ? (etiket ? Etiket.ink : ThingsColor.onAccent) : tint)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(shape.fill(kind == .primary ? (etiket ? Etiket.lime : ThingsColor.accent) : Color.clear))
            .overlay {
                if kind != .primary { shape.strokeBorder(tint, lineWidth: 1) }
            }
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
