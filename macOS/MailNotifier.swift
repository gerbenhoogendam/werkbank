import AppKit
import UserNotifications
import WerkbankCore

/// Meldingen van nieuwe mail: een melding van macOS per nieuwe mail en het aantal ongelezen mails op het Dock-icoon.
/// Op de melding van één mail staat één knop: Archiveer (op de achtergrond, Werkbank komt niet naar voren), zodat die
/// met één klik werkt (bij twee knoppen zet macOS ze onder "Opties"). Beantwoorden: op de melding klikken opent de mail.
/// Alleen voor de mailboxen die in Voorkeuren › Mail zijn aangezet, en niet voor nieuwsbrieven en meldingen (wat de
/// mailmodus in de bundel zet); een gesprek met ster meldt altijd, met een eigen geluid (`MailNotices.notifies`). Kijkt elke minuut, ook als het hoofdvenster dicht is of de mailmodus niet open staat:
/// Gmail stuurt deze app zelf niets.
@MainActor
final class MailNotifier {
    static let shared = MailNotifier()

    /// De mailboxen met meldingen (Voorkeuren › Mail); gaat mee naar je andere Macs.
    static let accountsKey = "mail.notifyAccounts"
    /// Het geluid bij nieuwe mail en bij een gesprek met ster (Voorkeuren › Mail); gaat mee naar je andere Macs.
    static let soundKey = "mail.notifySound"
    static let starSoundKey = "mail.notifyStarSound"
    /// Keuzes naast de geluiden van macOS: het meldingsgeluid van macOS, of stil.
    static let defaultSound = ""
    static let noSound = "-"
    /// De geluiden van macOS (`/System/Library/Sounds`).
    static let sounds = ["Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse", "Ping", "Pop", "Purr",
                         "Sosumi", "Submarine", "Tink"]
    private static let interval: Duration = .seconds(60)
    /// Komen er meer nieuwe mails tegelijk binnen dan dit (na de slaapstand), dan één melding met het aantal.
    private static let burstLimit = 4
    /// De melding van één mail, met de knoppen. De melding van veel mails tegelijk heeft ze niet.
    private static let category = "mail"
    fileprivate static let archiveAction = "mail.archive"

    private let delegate = NotificationDelegate()
    private var loop: Task<Void, Never>?
    private var soon: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private var isChecking = false
    private var askedPermission = false
    /// Per mailbox: ongelezen in de inbox, zonder nieuwsbrieven en meldingen. Dit telt het Dock-icoon.
    private var unread: [String: [GmailMailItem]] = [:]
    /// Per mailbox: de koppen van alle ongelezen mail van de vorige keer, zodat die niet opnieuw opgehaald worden.
    private var known: [String: [String: GmailMailItem]] = [:]
    /// Per mailbox: wanneer er voor het laatst is gekeken. Nog niet gekeken: dan is alles wat er staat de beginstand
    /// en komt er geen melding.
    private var lastCheck: [String: Date] = [:]
    private var notified: Set<String> = []
    /// Gesprekken die net in de app zijn gelezen of weggehaald: een controle die al onderweg was telt ze niet meer mee.
    private var handled: [String: Date] = [:]

    // MARK: Instelling

    /// De mailboxen waarvoor meldingen aan staan. Zolang je niets kiest: de werkmailboxen (gh@, support@ en info@,
    /// `MailClientSettings.preferred`).
    static var accounts: [String] {
        let all = GmailSession.shared.accounts
        if let stored = UserDefaults.standard.stringArray(forKey: accountsKey) { return all.filter(stored.contains) }
        return MailClientSettings.preferred
    }

    /// Het gekozen geluid; voor de ster standaard Glass, zodat die anders klinkt dan gewone mail.
    static func sound(star: Bool) -> String {
        UserDefaults.standard.string(forKey: star ? starSoundKey : soundKey) ?? (star ? "Glass" : defaultSound)
    }

    /// Kiezen laat het geluid meteen horen.
    static func setSound(_ name: String, star: Bool) {
        UserDefaults.standard.set(name, forKey: star ? starSoundKey : soundKey)
        if sounds.contains(name) { NSSound(named: name)?.play() }
    }

    /// Een melding speelt alleen een geluid uit de app of uit Library/Sounds van de app; daarom komt het gekozen geluid
    /// van macOS daar als kopie te staan.
    private static func notificationSound(star: Bool) -> UNNotificationSound? {
        let name = sound(star: star)
        if name == noSound { return nil }
        guard sounds.contains(name) else { return .default }
        let file = "Werkbank-\(name).aiff"
        let fm = FileManager.default
        guard let folder = fm.urls(for: .libraryDirectory, in: .userDomainMask).first?.appending(path: "Sounds")
        else { return .default }
        let target = folder.appending(path: file)
        if !fm.fileExists(atPath: target.path) {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            guard (try? fm.copyItem(at: URL(filePath: "/System/Library/Sounds/\(name).aiff"), to: target)) != nil
            else { return .default }
        }
        return UNNotificationSound(named: UNNotificationSoundName(file))
    }

    static func set(_ account: String, notifies: Bool) {
        var list = accounts.filter { $0 != account }
        if notifies { list.append(account) }
        UserDefaults.standard.set(list, forKey: accountsKey)
        shared.checkSoon()
    }

    /// Staan meldingen voor Werkbank uit in Systeeminstellingen?
    static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Kijken

    func start() {
        guard loop == nil else { return }
        UNUserNotificationCenter.current().delegate = delegate
        registerActions()
        loop = Task { [weak self] in
            // Even na het starten: inloggen en de eerste lijsten gaan voor.
            try? await Task.sleep(for: .seconds(6))
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: Self.interval)
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { MailNotifier.shared.checkSoon() }
        }
    }

    /// Na een handeling in de app (weer op ongelezen gezet, een andere keuze in Voorkeuren) of na de slaapstand:
    /// binnen een paar seconden opnieuw kijken in plaats van pas bij de volgende minuut.
    func checkSoon() {
        soon?.cancel()
        soon = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await self?.check()
        }
    }

    private func check() async {
        let gmail = GmailSession.shared
        guard gmail.state == .signedIn, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        let notifying = Self.accounts
        // Een gesprek met ster meldt in elke mailbox: dan alle mailboxen bekijken.
        let accounts = MailColumnsStore.shared.starredThreads.isEmpty ? notifying : gmail.accounts
        for account in Array(unread.keys) where !accounts.contains(account) { forget(account) }
        guard !accounts.isEmpty else {
            updateBadge()
            return
        }
        await askPermission()
        let startedAt = Date()
        var arrived = false
        await withTaskGroup(of: (String, [GmailMailItem]?).self) { group in
            for account in accounts {
                let cached = known[account] ?? [:]
                group.addTask { (account, try? await gmail.unreadInbox(account: account, known: cached)) }
            }
            for await (account, items) in group {
                // Niet bereikbaar: laten staan wat er stond.
                guard let items else { continue }
                if apply(items, account: account, notifies: notifying.contains(account), startedAt: startedAt,
                         mailboxes: accounts.count) { arrived = true }
            }
        }
        updateBadge()
        if arrived {
            // De lijsten meteen bij: wie op de melding klikt, vindt de mail.
            MailModeStore.shared.refreshIfStale(after: 0)
            await gmail.reloadIfStale(after: 0)
        }
    }

    /// Verwerkt wat er nu ongelezen in de inbox van een mailbox staat. `true`: er is nieuwe mail gemeld.
    private func apply(_ items: [GmailMailItem], account: String, notifies: Bool, startedAt: Date,
                       mailboxes: Int) -> Bool {
        known[account] = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recently = Date().addingTimeInterval(-20)
        handled = handled.filter { $0.value > recently }
        let wanted = items.filter {
            handled[$0.threadID] == nil
                && MailNotices.notifies(starred: MailColumnsStore.shared.isStarred($0), mailboxOn: notifies,
                                        bundled: MailModeStore.shared.isNewsletter($0))
        }
        // Elders gelezen of gearchiveerd (telefoon, Gmail): de melding kan uit Berichtencentrum.
        let gone = Set((unread[account] ?? []).map(\.id)).subtracting(wanted.map(\.id))
        if !gone.isEmpty {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: gone.map(Self.identifier))
        }
        var fresh: [GmailMailItem] = []
        if let since = lastCheck[account] {
            fresh = MailNotices.fresh(wanted, notified: notified, since: since)
            announce(fresh, account: account, mailboxes: mailboxes)
        }
        notified.formUnion(wanted.map(\.id))
        lastCheck[account] = startedAt
        unread[account] = wanted
        return !fresh.isEmpty
    }

    private func forget(_ account: String) {
        let ids = (unread[account] ?? []).map(\.id)
        if !ids.isEmpty {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids.map(Self.identifier))
        }
        unread[account] = nil
        known[account] = nil
        lastCheck[account] = nil
    }

    /// Een gesprek is in de app gelezen, gearchiveerd of weggehaald: meteen van het Dock-icoon af en de melding uit
    /// Berichtencentrum.
    func noteHandled(threadID: String) {
        var ids: [String] = []
        for account in Array(unread.keys) {
            ids += (unread[account] ?? []).filter { $0.threadID == threadID }.map(\.id)
            unread[account]?.removeAll { $0.threadID == threadID }
        }
        handled[threadID] = Date()
        guard !ids.isEmpty else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids.map(Self.identifier))
        updateBadge()
    }

    // MARK: Melden

    private func askPermission() async {
        guard !askedPermission else { return }
        askedPermission = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    private static func identifier(_ messageID: String) -> String { "mail:" + messageID }

    private func registerActions() {
        let archive = UNNotificationAction(identifier: Self.archiveAction, title: "Archiveer", options: [],
                                           icon: UNNotificationActionIcon(systemImageName: "archivebox"))
        let category = UNNotificationCategory(identifier: Self.category, actions: [archive],
                                              intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    private func announce(_ fresh: [GmailMailItem], account: String, mailboxes: Int) {
        guard !fresh.isEmpty else { return }
        let mailbox = GmailSession.shared.displayName(account)
        let center = UNUserNotificationCenter.current()
        if fresh.count > Self.burstLimit, let newest = fresh.last {
            let summary = MailNotices.summary(fresh, mailbox: mailboxes > 1 ? mailbox : "")
            let content = UNMutableNotificationContent()
            content.title = summary.title
            content.body = summary.body
            content.sound = Self.notificationSound(star: fresh.contains(where: MailColumnsStore.shared.isStarred))
            content.threadIdentifier = account
            content.userInfo = ["account": account, "messageID": newest.id, "threadID": newest.threadID]
            center.add(UNNotificationRequest(identifier: "mail-samen:" + newest.id, content: content, trigger: nil))
            return
        }
        for item in fresh {
            let text = MailNotices.text(for: item, mailbox: mailboxes > 1 ? mailbox : nil)
            let content = UNMutableNotificationContent()
            content.title = text.title
            content.subtitle = text.subtitle
            content.body = text.body
            content.sound = Self.notificationSound(star: MailColumnsStore.shared.isStarred(item))
            content.threadIdentifier = account
            content.categoryIdentifier = Self.category
            content.userInfo = ["account": account, "messageID": item.id, "threadID": item.threadID,
                                "subject": text.subtitle]
            center.add(UNNotificationRequest(identifier: Self.identifier(item.id), content: content, trigger: nil))
        }
    }

    private func updateBadge() {
        let accounts = Self.accounts
        let count = accounts.reduce(0) { $0 + (unread[$1]?.count ?? 0) }
        NSApp.dockTile.badgeLabel = MailNotices.badge(count)
    }

    /// Je kijkt naar de mail: Werkbank staat op de voorgrond met de mailmodus in beeld. Dan komt er geen banner, alleen
    /// het geluid; de nieuwe mail verschijnt in de lijst.
    fileprivate var isWatchingMail: Bool {
        let store = MailModeStore.shared
        guard NSApp.isActive, store.isActive, !store.isReceded,
              let window = DuoWindowFold.shared.mainWindow else { return false }
        return window.isVisible && !window.isMiniaturized
    }

    /// Op een melding geklikt: het hoofdvenster naar voren, de mailmodus op die mailbox en die mail gekozen.
    fileprivate func opened(messageID: String?, threadID: String?, account: String) {
        WindowRouter.focusMain()
        NSApp.activate(ignoringOtherApps: true)
        MailModeStore.shared.show(messageID: messageID, threadID: threadID, account: account)
    }

    // MARK: Knoppen op de melding


    /// Archiveer: het gesprek uit de inbox, zonder Werkbank naar voren te halen. Lukt het niet, dan komt de melding
    /// terug met de reden, zodat de mail niet ongemerkt blijft staan.
    fileprivate func archive(messageID: String, threadID: String, account: String, subject: String) async {
        let store = MailModeStore.shared
        guard !store.hasOpenReply(threadID) else {
            notArchived("Je antwoord staat nog open", messageID: messageID, threadID: threadID, account: account,
                        subject: subject)
            return
        }
        // macOS kan Werkbank voor deze knop net gestart hebben: even wachten tot Gmail is aangemeld.
        let gmail = GmailSession.shared
        var tries = 0
        while gmail.state != .signedIn, tries < 40 {
            try? await Task.sleep(for: .milliseconds(500))
            tries += 1
        }
        guard gmail.state == .signedIn else {
            notArchived("Niet aangemeld bij Gmail", messageID: messageID, threadID: threadID, account: account,
                        subject: subject)
            return
        }
        do {
            try await gmail.archiveThread(threadID: threadID, account: account)
            store.archivedOutside(threadID: threadID)
            if NSApp.isActive { AppState.shared.announce("Mail gearchiveerd", seconds: 3) }
        } catch {
            notArchived(error.localizedDescription, messageID: messageID, threadID: threadID, account: account,
                        subject: subject)
        }
    }

    private func notArchived(_ reason: String, messageID: String, threadID: String, account: String, subject: String) {
        let content = UNMutableNotificationContent()
        content.title = "Archiveren mislukt"
        content.subtitle = subject
        content.body = reason
        content.sound = .default
        content.threadIdentifier = account
        content.categoryIdentifier = Self.category
        // `failed`: deze melding komt ook in beeld als je naar de mail kijkt.
        content.userInfo = ["account": account, "messageID": messageID, "threadID": threadID, "subject": subject,
                            "failed": true]
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: Self.identifier(messageID), content: content, trigger: nil))
    }
}

/// Wat macOS over de meldingen vraagt. Los van de hoofdthread: macOS roept dit op een eigen moment aan.
private final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    /// Werkbank staat op de voorgrond. Kijk je naar de mail (de mailmodus in beeld), dan alleen het geluid: de mail
    /// verschijnt in de lijst. Anders gewoon de melding (op de werkbank kijk je niet naar de mail). Dat archiveren
    /// vanaf een melding mislukte, komt altijd in beeld.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let failed = notification.request.content.userInfo["failed"] as? Bool == true
        DispatchQueue.main.async {
            let watching = MainActor.assumeIsolated { MailNotifier.shared.isWatchingMail }
            completionHandler(watching && !failed ? [.sound] : [.banner, .list, .sound])
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let account = info["account"] as? String
        let messageID = info["messageID"] as? String
        let threadID = info["threadID"] as? String
        let subject = info["subject"] as? String ?? ""
        let action = response.actionIdentifier
        if let account {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let notifier = MailNotifier.shared
                    switch (action, messageID, threadID) {
                    case (MailNotifier.archiveAction, let messageID?, let threadID?):
                        Task {
                            await notifier.archive(messageID: messageID, threadID: threadID, account: account,
                                                   subject: subject)
                        }
                    case (UNNotificationDefaultActionIdentifier, _, _):
                        notifier.opened(messageID: messageID, threadID: threadID, account: account)
                    default:
                        break
                    }
                }
            }
        }
        completionHandler()
    }
}
