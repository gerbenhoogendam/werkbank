import AppKit
import KeyboardShortcuts
import SwiftUI
import WerkbankCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Volledig scherm staat als eigen item in het menu Venster (⌃⌘F); niet nog eens automatisch van macOS.
        UserDefaults.standard.set(false, forKey: "NSFullScreenMenuItemEverywhere")
        // mailto-links (Werkbank als standaard mailprogramma). Vóór het opstarten, zodat ook de link die de app
        // start binnenkomt.
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleGetURL(_:withReplyEvent:)),
                                                     forEventClass: AEEventClass(kInternetEventClass),
                                                     andEventID: AEEventID(kAEGetURL))
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let link = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let prefill = MailtoLink.parse(link) else { return }
        MainActor.assumeIsolated { DefaultMailApp.compose(prefill) }
    }

    /// Een bestand op het Dock-icoon (of "Open met" › Werkbank): een nieuwe mail met dat bestand als bijlage. Dat
    /// kan omdat Werkbank in Info.plist alle bestanden opent, met de laagste rang, zodat het nooit het standaardprogramma
    /// voor een bestand wordt. mailto-links komen apart binnen (`handleGetURL`).
    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        MainActor.assumeIsolated { DefaultMailApp.compose(attaching: files) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        FrameMeter.shared.startIfAsked()
        AppearanceSetting.applyStored()
        AppearanceSetting.follow()
        DockIcon.applyStored()
        ScrollBarHider.start()
        BoardService.ensureColumns(in: Persistence.container.mainContext)
        // Ook in de klantversie: het zwevende paneel toont de meldingen van `AppState.announce`.
        MiniTimerController.shared.start()
        WaitingWatcher.shared.start()
        FollowUpStore.shared.start()
        // Klantversie: geen tijd schrijven, TeamViewer, iCloud Drive of inspreken.
        if !Klantversie.aan {
            IdleWatcher.shared.start()
            TeamViewerWatcher.shared.start()
            TimelineStore.shared.start()
            WerkbankSync.start()
            Dictation.shared.start()
        }
        MailNotifier.shared.start()
        ScheduledSend.shared.start()
        MailCommands.start()
        // Wat de mailmodus nodig heeft alvast buiten de hoofdthread inlezen, zodat hij meteen opent.
        MailActivityStore.shared.preload()
        MailListCache.shared.preload()
        // Geopende mails op schijf: ruim na het starten opruimen wat te oud of te veel is.
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(45))
            MailDiskCache.prune()
        }
        // WebKit alvast opstarten, zodat de eerste mail niet hoeft te wachten (niet tijdens het starten zelf).
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            WebKitWarmup.start()
        }

        // Globale sneltoets: werkt ook als Werkbank niet op de voorgrond staat.
        KeyboardShortcuts.onKeyUp(for: .quickEntry) {
            Task { @MainActor in QuickEntryController.shared.toggle() }
        }
        if !Klantversie.aan {
            KeyboardShortcuts.onKeyUp(for: .quickEntryAlt) {
                Task { @MainActor in QuickEntryController.shared.toggle() }
            }
        }
    }

    /// De app draait door als het hoofdvenster gesloten is (de menubalkknop blijft actief).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Klik op het Dock-icoon: altijd het hoofdvenster. Zonder open venster toont macOS het gesloten hoofdvenster
    /// weer (dat vouwt dan open). Staat er een los venster open (mail, opstelvenster, timer), dan doet macOS niets:
    /// dan zelf het hoofdvenster openen, uit het Dock halen of naar voren halen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard flag else {
            DuoWindowFold.shared.prepareReopen()
            return true
        }
        WindowRouter.focusMain()
        return false
    }

    /// Stoppen: eerst vouwt het hoofdvenster dicht.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let folding = DuoWindowFold.shared.foldForQuit {
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return folding ? .terminateLater : .terminateNow
    }
}

@main
struct WerkbankApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState.shared
    @State private var drag = DragCoordinator()
    @AppStorage(SettingsKey.appearance) private var appearanceRaw = AppearanceSetting.system.rawValue
    @AppStorage("addressBook.column") private var contactsColumn = true

    /// Klantversie: een hoofdvenster opent pas met een Google-account van de domeinen in de build (`LicentiePoort`).
    @ViewBuilder private func hoofdvenster(@ViewBuilder _ inhoud: @escaping () -> some View) -> some View {
        #if KLANT
        LicentiePoort(inhoud: inhoud)
        #else
        inhoud()
        #endif
    }

    var body: some Scene {
        Window("Zwoegbank", id: "main") {
            hoofdvenster { MainView() }
                .glasButtons()
                .environment(appState)
                .environment(drag)
                .modelContainer(Persistence.container)
                .frame(minWidth: 1100, minHeight: 720)
        }
        .defaultSize(width: 1440, height: 900)
        .commands {
            // ⌥⌘N (Nieuw venster) staat in `MailFileCommands`: twee groepen op `.newItem` gaven er maar één in het menu.
            // Over Zwoegbank: de versie is het commit en de bouwtijd.
            CommandGroup(replacing: .appInfo) {
                Button("Over Zwoegbank") {
                    NSApp.orderFrontStandardAboutPanel(options: [.applicationVersion: BuildStamp.text, .version: ""])
                }
            }
            CommandGroup(after: .windowSize) {
                Button("Volledig scherm") { FullScreenSupport.shared.toggle() }
                    .keyboardShortcut("f", modifiers: [.control, .command])
                #if !KLANT
                GlassConceptMenuItem()
                #endif
            }
            // Weergave: wisselen tussen de werkbank en de mailmodus.
            CommandGroup(after: .toolbar) {
                // Licht of donker voor de hele app; overal te bereiken, ook in de mailmodus en losse vensters.
                Button("Licht of donker") { AppearanceSetting.toggle() }
                    .keyboardShortcut("l", modifiers: [.control, .command])
                Picker("Weergave", selection: Binding(get: { AppearanceSetting(stored: appearanceRaw) },
                                                      set: { AppearanceSetting.set($0) })) {
                    ForEach(AppearanceSetting.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                Divider()
            }
            CommandGroup(before: .toolbar) {
                Button("Zwoegbank") { WindowRouter.show(mail: false) }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Mail") { WindowRouter.show(mail: true) }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Mail in kolommen") { WindowRouter.showColumns() }
                    .keyboardShortcut("3", modifiers: .command)
                Button("Adresboek") { WindowRouter.showAddressBook() }
                    .keyboardShortcut("5", modifiers: .command)
                if !Klantversie.aan {
                    Button("Tijdlijn") { WindowRouter.showTimeline() }
                        .keyboardShortcut("6", modifiers: .command)
                }
                Toggle("Contacten onder de mail", isOn: $contactsColumn)
                Button("Zoeken") { WindowRouter.showMain(); SearchStore.shared.openMode() }
                    .keyboardShortcut("k", modifiers: .command)
                // Op verzoek van de eigenaar ook ⇧⌘F: overal in de app, meteen schermvullend.
                Button("Overal zoeken") { WindowRouter.showMain(); SearchStore.shared.openMode() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Divider()
            }
        }

        WindowGroup("Zwoegbank", id: "venster", for: UUID.self) { $id in
            hoofdvenster { MainView(windowID: id.uuidString) }
                .glasButtons()
                .environment(appState)
                .environment(drag)
                .modelContainer(Persistence.container)
                .frame(minWidth: 1100, minHeight: 720)
        } defaultValue: {
            UUID()
        }
        .defaultSize(width: 1440, height: 900)

        // Klantversie: geen timer in de menubalk; de vensters krijgen hun opener dan van `LicentiePoort`.
        #if !KLANT
        MenuBarExtra {
            MenuBarPanel()
                .glasButtons()
                .scrollIndicators(.never)
                .environment(appState)
                .modelContainer(Persistence.container)
        } label: {
            MenuBarLabel()
                .modelContainer(Persistence.container)
        }
        .menuBarExtraStyle(.window)
        #endif

        // Losgehaalde mails (⌘O in een mailpaneel of de mailmodus).
        WindowGroup("Mail", id: "mail", for: MailRef.self) { $ref in
            if let ref {
                MailWindowView(ref: ref, detached: true)
                    .focusedSceneValue(\.looseMail, ref)
                    .background(LooseMailHook().frame(width: 0, height: 0))
                    .glasButtons()
                    .environment(appState)
                    .modelContainer(Persistence.container)
            }
        }
        .defaultSize(width: 760, height: 860)

        // Losgehaalde opstelvensters (bijvoorbeeld op een ander scherm).
        WindowGroup("Mail", id: "compose", for: DetachedCompose.self) { $value in
            if let value {
                DetachedComposeWindow(value: value)
                    .glasButtons()
                    .environment(appState)
                    .modelContainer(Persistence.container)
            }
        }
        .defaultSize(width: 760, height: 680)
        .commands {
            // ⌘N: overal in de app een nieuwe mail (geen nieuw venster); ⌘O: de geopende mail los.
            MailFileCommands()
        }

        // De handtekening-editor (per mailbox, "" voor alle), te openen vanuit Voorkeuren › Mail.
        WindowGroup("Handtekening", id: "signature", for: String.self) { $key in
            SignatureEditorWindow(key: key ?? MailSignatures.defaultKey)
                .glasButtons()
                .environment(appState)
        }
        .defaultSize(width: 1280, height: 800)

        // Snippets bewerken, te openen vanuit Voorkeuren › Mail.
        Window("Snippets", id: "snippets") {
            SnippetsEditor()
                .glasButtons()
                .frame(minWidth: 1040, minHeight: 480)
                .environment(appState)
        }
        .defaultSize(width: 1120, height: 640)

        // Concept: de componenten van Liquid Glass UI in SwiftUI (verzonnen gegevens).
        #if !KLANT
        Window("Glasconcept", id: "glas") {
            GlassConceptView()
                .frame(minWidth: 1100, minHeight: 760)
        }
        .defaultSize(width: 1440, height: 900)
        #endif

        Settings {
            PreferencesView()
                .glasButtons()
                .scrollIndicators(.never)
                .environment(appState)
                .modelContainer(Persistence.container)
        }
    }
}
