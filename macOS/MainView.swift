import AppKit
import SwiftData
import SwiftUI

/// Hoofdvenster: board boven (±45%), agenda onder links (¾), Tijd schrijven onder rechts (¼).
struct MainView: View {
    /// "main" voor het hoofdvenster, anders een venster van ⌥⌘N.
    var windowID = "main"
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @Environment(DragCoordinator.self) private var drag
    @Environment(\.undoManager) private var undoManager
    @Environment(\.colorScheme) private var colorScheme

    // Verdeling van het venster; bewaard tussen sessies. Dubbelklik op een scheidingslijn zet hem terug.
    @AppStorage("layout.boardFraction") private var boardFraction = Self.defaultBoardFraction
    /// Glas: een ander verloop bouwt de panelen opnieuw op, zodat ze hun doorzichtigheid aanpassen.
    @AppStorage(SettingsKey.windowGradient) private var windowGradient = WindowGradient.geen.rawValue
    @AppStorage(SettingsKey.wallpaperVersion) private var wallpaperVersion = 0.0
    @AppStorage("layout.agendaFraction") private var agendaFraction = Self.defaultAgendaFraction
    // Gmail-paneel links (standaard verborgen); breedte schuifbaar en bewaard.
    /// Bij het starten dicht (op verzoek van de eigenaar); het knopje links van Mail in de werkbalk opent het.
    @State private var gmailVisible = false
    @AppStorage("addressBook.column") private var contactsColumn = true
    @Environment(\.openWindow) private var openWindow
    @AppStorage("gmail.panelWidth") private var gmailWidth = Self.defaultGmailWidth
    @State private var boardDragStart: Double?
    @State private var agendaDragStart: Double?
    @State private var gmailDragStart: Double?
    // Maandagenda: `monthShown` houdt de weergave in beeld, `monthOpen` stuurt het open- en dichtvouwen.
    @State private var monthShown = false
    @State private var monthOpen = false
    @State private var newMenuOpen = false

    private static let defaultGmailWidth = 300.0
    private static let gmailRange = 240.0...720.0

    private static let defaultBoardFraction = 0.45
    private static let defaultAgendaFraction = 0.75
    private static let boardRange = 0.18...0.72
    private static let agendaRange = 0.35...0.85

    private var mailMode: MailModeStore { MailModeStore.store(for: windowID) }
    private var columns: MailColumnsStore { MailColumnsStore.shared }
    private var views: WindowViews { WindowViews.shared }
    private var isMain: Bool { windowID == "main" }
    private var slidIn: Bool { mailMode.isSlidIn }
    /// Mail in kolommen staat in dit venster.
    private var columnsOn: Bool { views.mail == windowID && columns.isActive }
    private var addressBookOn: Bool { views.addressBook == windowID }
    private var timelineOn: Bool { views.timeline == windowID }
    /// Panelen, zoeken en meldingen staan alleen in het venster dat het laatst voor stond.
    // shortcut: een open mailpaneel springt mee naar het venster dat je aanklikt; eigen panelen per venster als dat stoort.
    private var isFront: Bool { views.front == windowID }

    /// Het board, de agenda en Tijd schrijven, met links het Mail-paneel.
    @ViewBuilder private var workbench: some View {
        HStack(spacing: 0) {
            if gmailVisible {
                // Glas: dezelfde lucht langs de rand als de agenda en Tijd schrijven (de titel zat tegen de ronde hoek).
                // Met de contacten eronder: elk de helft van de kolom.
                VStack(spacing: 0) {
                    GmailPanel()
                        .themePanel(inset: ThingsColor.mailBackground)
                    if contactsColumn {
                        Rectangle().fill(dividerFill(ThingsColor.mailBackground))
                            .frame(height: SplitDivider.thickness)
                        ContactsColumn()
                            .frame(maxHeight: .infinity)
                            .themePanel(inset: ThingsColor.mailBackground)
                    }
                }
                    .frame(width: clamp(gmailWidth, Self.gmailRange))
                    .swapSlide(.bank, index: 0, of: 3)
                SplitDivider(isHorizontalLine: false,
                             label: "Schuif de breedte van het Gmail-paneel",
                             fill: dividerFill(ThingsColor.mailBackground),
                             onChanged: { translation in
                                 let start = gmailDragStart ?? gmailWidth
                                 gmailDragStart = start
                                 gmailWidth = clamp(start + Double(translation), Self.gmailRange)
                             },
                             onEnded: { gmailDragStart = nil },
                             onReset: { gmailWidth = Self.defaultGmailWidth })
                    .swapSlide(.bank, index: 0, of: 3)
                    .zIndex(1)
            }
            GeometryReader { geo in
                let boardHeight = geo.size.height * clamp(boardFraction, Self.boardRange)
                // Tijd schrijven houdt in een smal venster minstens 300 pt (anders breken de woorden per letter af).
                let agendaWidth = min(geo.size.width * clamp(agendaFraction, Self.agendaRange),
                                      max(geo.size.width * Self.agendaRange.lowerBound, geo.size.width - 300))
                VStack(spacing: 0) {
                    BoardView()
                        .themePanel()
                        .frame(height: boardHeight)
                        .swapSlide(.bank, index: 1, of: 3)
                    SplitDivider(isHorizontalLine: true,
                                 fill: dividerFill(ThingsColor.agendaBackground),
                                 onChanged: { translation in
                                     let start = boardDragStart ?? boardFraction
                                     boardDragStart = start
                                     boardFraction = clamp(start + Double(translation / geo.size.height), Self.boardRange)
                                 },
                                 onEnded: { boardDragStart = nil },
                                 onReset: { boardFraction = Self.defaultBoardFraction })
                        .swapSlide(.bank, index: 1, of: 3)
                        .zIndex(1)
                    HStack(spacing: 0) {
                        // Plek van de agenda; de agenda zelf ligt erboven (hieronder), zodat hij kan opengroeien.
                        Color.clear
                            .frame(width: agendaWidth)
                        SplitDivider(isHorizontalLine: false,
                                     fill: dividerFill(ThingsColor.agendaBackground),
                                     onChanged: { translation in
                                         let start = agendaDragStart ?? agendaFraction
                                         agendaDragStart = start
                                         agendaFraction = clamp(start + Double(translation / geo.size.width), Self.agendaRange)
                                     },
                                     onEnded: { agendaDragStart = nil },
                                     onReset: { agendaFraction = Self.defaultAgendaFraction })
                            .swapSlide(.bank, index: 1, of: 3)
                            .zIndex(1)
                        // Klantversie: geen Tijd schrijven; daar staan de agenda's.
                        Group {
                            if Klantversie.aan { AgendaLijst() } else { TimeListView() }
                        }
                        .themePanel(inset: ThingsColor.timeListBackground)
                        .swapSlide(.bank, index: 2, of: 3)
                    }
                }
                // Vergroot (de knop in de agendakop) groeit de agenda over het board en Tijd schrijven heen: linksonder
                // blijft staan, rechtsboven schiet snel naar de hoek van het venster en veert een klein beetje na. Zonder
                // afspraken; die schieten er daarna in (`AgendaResize`).
                .overlay(alignment: .bottomLeading) {
                    AgendaPanel(small: CGSize(width: agendaWidth,
                                              height: max(0, geo.size.height - boardHeight - SplitDivider.thickness)),
                                large: geo.size)
                }
            }
        }
        // Over het hele venster, ook over het Gmail-paneel.
        .overlay {
            if monthShown {
                MonthAgendaView(isOpen: $monthOpen, onClose: closeMonthAgenda)
                    .transition(.identity)
            }
        }
        // De weergave zet zelf `monthOpen` aan zodra ze in beeld is.
        .onChange(of: monthOn) { _, on in if on { monthShown = true } else if monthShown { closeMonthAgenda() } }
    }

    var body: some View {
        @Bindable var state = appState

        ZStack {
            // De mailmodus neemt het hele venster over (dubbelklik op Mail); terug met Werkbank of Esc. Tijdens het slepen
            // van een mail zwiept hij naar beneden weg en staat de werkbank erachter; Esc haalt hem terug. De werkbank
            // blijft daarvoor achter de mail bestaan (onbereikbaar), zodat er bij het wegzwiepen niets opgebouwd hoeft
            // te worden: alleen verschuiven, en dat neemt ook de mail zelf (een webweergave) mee.
            GeometryReader { proxy in
                ZStack {
                    // Niet `disabled`: dat tekent alles gedimd, en dat zie je tijdens het schuiven.
                    workbench
                        .id("\(windowGradient)-\(wallpaperVersion)")
                        .allowsHitTesting(workbenchLive)
                        .accessibilityHidden(!workbenchLive)
                    if mailMode.isPresented {
                        MailModeView()
                            .mailModePanel(edge: mailMode.isSlidIn)
                            // In de ronde hoeken de vensterkleur, niet de rechte hoeken van de werkbank erachter
                            // (weggezwiept juist niet: dan schuift hij als vlak over de werkbank). Tijdens het wisselen
                            // geen vlak: de onderdelen schuiven los (`ScreenSwap`).
                            .background(ThingsColor.window.opacity(mailMode.isReceded || ThemeStore.shared.look == .glas ? 0 : 1).swapBackdrop())
                            // Glas: hetzelfde verloop (of eigen afbeelding) als de werkbank, de tegels erop.
                            .background {
                                if ThemeStore.shared.look == .glas && !mailMode.isReceded {
                                    WindowGradientView(gradient: WindowGradient.current).swapBackdrop()
                                }
                            }
                            .background(alignment: .top) { swoopShadow }
                            .offset(y: mailMode.isReceded ? proxy.size.height + 48 : 0)
                            .animation(Self.swoop(receded: mailMode.isReceded), value: mailMode.isReceded)
                            .allowsHitTesting(mailMode.isActive && !mailMode.isReceded)
                    }
                    // Mail in kolommen: de inboxen van een paar mailboxen naast elkaar over het hele venster.
                    if columnsOn && !mailMode.isActive {
                        MailColumnsView()
                            .mailModePanel()
                            .background(ThingsColor.window)
                            .transition(.opacity)
                    }
                    // Adresboek (⌘5): over het hele venster, ook over de mail.
                    if addressBookOn {
                        AddressBookWindow()
                            .mailModePanel()
                            .transition(.opacity)
                    }
                    // Tijdlijn (⌘6): net als het adresboek over het hele venster.
                    if timelineOn {
                        TimelineWindow()
                            .mailModePanel()
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: addressBookOn)
                .animation(.easeOut(duration: 0.2), value: timelineOn)
                .clipped()
                .environment(\.swapDistance, proxy.size.width + 40)
            }
            .overlay(alignment: .top) {
                ZStack {
                    if mailMode.isActive && mailMode.isReceded {
                        Button { mailMode.restore() } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "envelope.fill")
                                Text("Mail")
                            }
                        }
                        .buttonStyle(MailModeButtonStyle(prominent: true))
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(.easeOut(duration: 0.22), value: mailMode.isReceded)
            }
            // Drukproef: losse vlakken met de vensterkleur eromheen.
            .padding(ThemeStore.shared.look.panelGap)
            // Mail en Claude in beeld: de rest van de app vervaagt, zodat je je op de inhoud richt. Een klik in het
            // vervaagde deel sluit wat je alleen las (niet waar je een antwoord, analyse of invoer in bent begonnen).
            .blur(radius: focusMode ? 7 : 0)
            .overlay {
                if focusMode {
                    Color.black.opacity(0.06)
                        .contentShape(Rectangle())
                        .onTapGesture { PanelStore.shared.closeUnengaged() }
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: focusMode)

            // Boven het board en de agenda (rechts van het Gmail-paneel), niet in de blur.
            if isFront {
                PanelOverlay()
                    .padding(.leading, gmailVisible && !columnsOn && !PanelStore.shared.isBesideSearch
                             ? clamp(gmailWidth, Self.gmailRange) + 7 : 0)
            }

            if appState.isDropTargeted && isFront { dropOverlay }

            DragOverlay()
            WaterDropOverlay()
                .onAppear { WaterDrop.installRowSnapshot() }
            if isFront {
                ToastOverlay(message: appState.toast)
                ContactCardOverlay()
                SearchOverlay()
                if newMenuOpen {
                    NewMenu(isOpen: $newMenuOpen)
                        .transition(.scale(scale: 0.4, anchor: .topTrailing).combined(with: .opacity))
                }
            }
            // Testmodus: `-quickEntryPreview YES` toont de snelle invoer in het venster (het echte paneel pakt de focus).
            if TestMode.isOn, UserDefaults.standard.bool(forKey: "quickEntryPreview") {
                QuickEntryView(dictation: nil, onClose: {}, onResize: { _ in })
                    .padding(.top, 80)
            }

            // ⇧⌘A: open gesprek of geselecteerde mail archiveren.
            Button("") { MailCommands.archiveFocused(appState: appState) }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)

            // Esc: haalt de weggezwiepte mail terug, annuleert een lopend concept op de agenda, of sluit de geopende mail
            // (weer ongelezen als hij dat bij openen was).
            Button("") {
                if addressBookOn {
                    views.addressBook = nil
                } else if timelineOn {
                    views.timeline = nil
                } else if mailMode.isReceded {
                    mailMode.restore()
                } else if drag.draft != nil {
                    drag.draft = nil
                } else if !PanelStore.shared.closeMailAsUnread(), columnsOn {
                    columns.close()
                }
            }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        // De mail komt terug: een half ingepland concept op de agenda verdwijnt, alsof er niets is gebeurd.
        .onChange(of: mailMode.isReceded) { _, receded in if !receded { drag.draft = nil } }
        // De mailmodus neemt het venster over: de kolommen gaan dicht.
        .onChange(of: mailMode.isActive) { _, active in if active && columnsOn { columns.close() } }
        .providingSubtasks()
        // Glas heeft een eigen Dock-icoon voor licht en donker: wisselen met het thema en de weergave.
        .onChange(of: ThemeStore.shared.look, initial: true) { DockIcon.applyStored(dark: colorScheme == .dark) }
        .onChange(of: colorScheme) { DockIcon.applyStored(dark: colorScheme == .dark) }
        .onAppear {
            SearchStore.shared.context = context
            // Testmodus: `-gmailVisible YES` toont het Mail-paneel.
            if TestMode.isOn, UserDefaults.standard.bool(forKey: "gmailVisible") { gmailVisible = true }
            // Testmodus: `-mailMode YES` opent na het starten de mailmodus (met verzonnen mail), in elk venster.
            if TestMode.isOn, UserDefaults.standard.bool(forKey: "mailMode") {
                let store = mailMode
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    store.open()
                    // `-archiefDemo YES`: na een paar tellen de open mail archiveren (waterlanding en poef bekijken).
                    guard UserDefaults.standard.bool(forKey: "archiefDemo") else { return }
                    try? await Task.sleep(for: .seconds(4))
                    if store.selected == nil, let first = store.listed.first { store.select(first) }
                    try? await Task.sleep(for: .seconds(1))
                    store.archiveSelected(appState: appState)
                }
            }
            guard isMain else { return }
            AddressBookStore.shared.startDailySync()
            // De bedrijfsnamen uit het adresboek horen bij de suggesties (Tijd schrijven, agenda), ook als het
            // adresboek nog niet open was.
            AddressBookStore.shared.loadIfNeeded()
            // Testmodus: `-adresboek` opent het adresboek (⌘5), `-venster` nog een venster (⌥⌘N).
            if TestMode.isOn, CommandLine.arguments.contains("-adresboek") { views.addressBook = "main" }
            // Testmodus: `-tijdlijn` opent de tijdlijn (⌘6).
            if TestMode.isOn, CommandLine.arguments.contains("-tijdlijn") { views.timeline = "main" }
            if TestMode.isOn, CommandLine.arguments.contains("-venster") { openWindow(id: "venster", value: UUID()) }
            // Testmodus: `-vensterMaat 1760x1000` zet het hoofdvenster op die maat. Niet bewaard: het testexemplaar
            // deelt zijn voorkeuren met de echte app, en die houdt zo zijn eigen vensterplek.
            if TestMode.isOn, let size = UserDefaults.standard.string(forKey: "vensterMaat") {
                let parts = size.split(separator: "x").compactMap { Double($0) }
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard parts.count == 2, let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
                    window.setFrameAutosaveName("")
                    window.setContentSize(NSSize(width: parts[0], height: parts[1]))
                }
            }
            // Testmodus: `-contactWater` toont een verzonnen contactkaartje en bewaart het (de waterlanding).
            if TestMode.isOn, CommandLine.arguments.contains("-contactWater") {
                Task { try? await Task.sleep(for: .seconds(3)); ContactCapture.shared.preview() }
            }
            // Testmodus: `-searchText Esmee` vult het zoekveld, met `-searchMode YES` in de zoekmodus.
            if TestMode.isOn, let text = UserDefaults.standard.string(forKey: "searchText") {
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    if UserDefaults.standard.bool(forKey: "searchMode") { SearchStore.shared.openMode() }
                    SearchStore.shared.text = text
                }
            }
        }
        .coordinateSpace(.named("main"))
        // Openen en sluiten met de Duo-vouw.
        .background(DuoWindowHook(isMain: isMain).frame(width: 0, height: 0))
        .environment(\.mailMode, mailMode)
        .background(WindowKeyWatcher(windowID: windowID).frame(width: 0, height: 0))
        .onDisappear { if !isMain { views.closed(windowID) } }
        // ⌘Z voor handelingen in de app loopt via de UndoManager van dit venster.
        .onChange(of: undoManager, initial: true) { _, manager in if isMain { UndoCenter.shared.manager = manager } }
        // Nergens scrollbalken: ze nemen alleen maar ruimte in.
        .scrollIndicators(.never)
        // Letter en grootte van het thema voor tekst zonder eigen stijl.
        .font(.werk(size: 13))
        .background { WindowGradientView(gradient: WindowGradient.current) }
        // Etiket donker: lichte korrel over het hele venster.
        .overlay { if ThemeStore.shared.theme.forcesDark { EtiketGrain().ignoresSafeArea() } }
        .onDrop(of: [.emailMessage, .fileURL, .gmailMessage], isTargeted: $state.isDropTargeted) { providers in
            if GmailDrop.accepts(providers) {
                return GmailDrop.handle(providers: providers, column: .inbox, archive: false, context: context, appState: appState)
            }
            return MailImporter.handle(providers: providers, context: context, appState: appState)
        }
        .sheet(item: $state.stopContext) { stop in
            if let entry = TimerService.entry(withID: stop.entryID, in: context) {
                StopSheet(entry: entry, defaultEnd: stop.defaultEnd)
            }
        }
        .toolbar {
            // Etiket: zonder het glas van macOS eromheen (het thema tekent zijn eigen rand).
            if #available(macOS 26.0, *) {
                navigationItems.sharedBackgroundVisibility(ThemeStore.shared.look == .etiket || ThemeStore.shared.look == .glas
                                                           ? .hidden : .automatic)
            } else {
                navigationItems
            }
            // Zoeken midden in de balk (eigen glas, zonder het vlak van macOS eromheen).
            if #available(macOS 26.0, *) {
                ToolbarItem(placement: .principal) { ToolbarSearchField() }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .principal) { ToolbarSearchField() }
            }
            // De naam van het venster staat niet in de balk (`DuoWindowFold.attach`), en daarmee verviel de ruimte die
            // de knoppen hierna rechts hield: deze rekbare ruimte doet dat nu.
            if #available(macOS 26.0, *) {
                ToolbarSpacer(.flexible, placement: .primaryAction)
            } else {
                ToolbarItem(placement: .primaryAction) { Spacer() }
            }
            // Glas: zonder het gedeelde vlak van macOS achter de knoppen (dat werd grijs in een venster dat niet voor
            // staat); elke knop heeft zijn eigen glas.
            if #available(macOS 26.0, *) {
                actionItems.sharedBackgroundVisibility(ThemeStore.shared.look == .glas ? .hidden : .automatic)
            } else {
                actionItems
            }
        }
    }

    /// Rechts in de werkbalk.
    @ToolbarContentBuilder private var actionItems: some ToolbarContent {
            // Alleen als er mails gepland staan.
            if !ScheduledSend.shared.items.isEmpty {
                ToolbarItem(placement: .primaryAction) { ScheduledSendButton().toolbarGap() }
            }
            // Klantversie: geen feedbackfunctie.
            if !Klantversie.aan {
                ToolbarItem(placement: .primaryAction) {
                    // Verbetering inspreken en aanwijzen; regelt zo nodig spraakmodel, microfoon en schermopname.
                    Button {
                        Dictation.shared.toggleFeedbackMode()
                    } label: {
                        Label("Verbetering", systemImage: Dictation.shared.isFeedbackActive ? "lightbulb.fill" : "lightbulb")
                    }
                    .help("Verbetering inspreken en aanwijzen (F18)")
                    .toolbarGap()
                }
            }
            ToolbarItem(placement: .primaryAction) {
                // Licht of donker voor de hele app (ook in het menu Weergave).
                Button {
                    AppearanceSetting.toggle()
                } label: {
                    Label("Licht of donker", systemImage: colorScheme == .dark ? "sun.max" : "moon")
                }
                .help("Licht of donker (⌃⌘L)")
                .toolbarGap()
            }
            ToolbarItem(placement: .primaryAction) {
                SettingsLink {
                    Label("Voorkeuren", systemImage: "gearshape")
                }
                .help("Voorkeuren (⌘,)")
                .toolbarGap()
            }
            ToolbarItem(placement: .primaryAction) {
                // Kiezen wat er nieuw komt (`NewMenu`); ⌥⌘T maakt overal nog direct een kaart.
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) { newMenuOpen.toggle() }
                } label: {
                    Label("Nieuw", systemImage: "plus.circle.fill")
                }
                .help("Nieuw")
                .toolbarGap()
            }
    }

    /// Links in de werkbalk: naast de verkeerslichten het Mail-paneel tonen of verbergen (alleen op de zwoegbank;
    /// elders uitgeschakeld, zodat de modi niet verspringen), daarna de modi op volgorde van hun toets: zwoegbank,
    /// mail, kolommen (⌘1–⌘3), de maandagenda (⌘4) en het adresboek (⌘5).
    @ToolbarContentBuilder private var navigationItems: some ToolbarContent {
            ToolbarItem(placement: .navigation) {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { gmailVisible.toggle() }
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .accessibilityLabel("Mailpaneel")
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .help("Mailpaneel tonen of verbergen (⇧⌘L)")
                .disabled(slidIn || columnsOn || addressBookOn || timelineOn)
                .toolbarGap()
            }
            modeItem(0)
            modeItem(1)
            modeItem(2)
            ToolbarItem(placement: .navigation) {
                let month = Button { toggleMonthAgenda() } label: { Image(systemName: "calendar") }
                    .accessibilityLabel("Maandagenda")
                    .keyboardShortcut("4", modifiers: .command)
                    .help("Maandagenda (⌘4)")
                Group {
                    if monthShown, #available(macOS 26.0, *) {
                        month.buttonStyle(.glassProminent).tint(ThingsColor.accent)
                    } else {
                        month
                    }
                }
                .toolbarGap()
            }
            modeItem(3)
            if !Klantversie.aan { modeItem(4) }
    }

    /// Eén van de vier modi als losse ronde knop, zoals de knoppen rechts; de gekozen oranje.
    private func modeItem(_ index: Int) -> some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            ModeButton(index: index, current: monthOn ? -1 : timelineOn ? 4 : addressBookOn ? 3 : columnsOn ? 2 : slidIn ? 1 : 0)
        }
    }

    /// De werkbank is te gebruiken: geen mailmodus of kolommen, of de mail is weg (of komt nog terug).
    private var workbenchLive: Bool {
        (!slidIn || mailMode.isReceded || mailMode.isReturning) && !columnsOn && !addressBookOn && !timelineOn
    }

    /// Wegzwiepen: na een klein optillen versnellend naar beneden. Terug: veerkrachtig omhoog, licht doorschietend.
    private static func swoop(receded: Bool) -> Animation {
        receded ? .timingCurve(0.4, -0.12, 0.75, 0.3, duration: 0.32) : .spring(duration: 0.42, bounce: 0.12)
    }

    /// Schaduw boven de bovenrand van de mail terwijl hij wegzwiept; in rust valt hij buiten beeld.
    private var swoopShadow: some View {
        LinearGradient(colors: [.clear, .black.opacity(0.28)], startPoint: .top, endPoint: .bottom)
            .frame(height: 36)
            .offset(y: -36)
            .allowsHitTesting(false)
    }

    /// Blur en "klik ernaast om te sluiten" zolang er een mail- of Claude-paneel open is (niet tijdens slepen).
    /// Een mail naast het zoeken laat het zoeken bruikbaar: dan geen vervaging.
    private var focusMode: Bool {
        // Eerst de stand naast het zoeken lezen (ook als er nog geen paneel is), zodat de afhankelijkheid altijd bestaat.
        let beside = PanelStore.shared.isBesideSearch
        return PanelStore.shared.hasFocusPanels && !beside && !MailDragState.shared.isDragging && isFront
    }

    /// ⌘4: de maand is een onderdeel zoals de andere (`WindowViews.month`); een ander onderdeel kiezen sluit hem.
    private func toggleMonthAgenda() {
        if monthOn, !(columnsOn || addressBookOn || timelineOn || slidIn) {
            closeMonthAgenda()
        } else {
            // De maand staat over Zwoegbank: vanuit mail, kolommen of adresboek eerst daarheen.
            WindowRouter.show(mail: false)
            views.month = windowID
        }
    }

    private var monthOn: Bool { views.month == windowID }

    private func closeMonthAgenda() {
        if views.month == windowID { views.month = nil }
        monthOpen = false
        // Pas weghalen als het dichtvouwen klaar is (langste vertraging 0,25 s + 0,2 s).
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !monthOpen, !monthOn { monthShown = false }
        }
    }

    private var dropOverlay: some View {
        ZStack {
            Rectangle().fill(ThingsColor.accent.opacity(0.10))
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(ThingsColor.accent, style: StrokeStyle(lineWidth: 2.5, dash: [10, 7]))
                .padding(10)
            VStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.werk(size: 34))
                Text("Laat los op een kolom om de mail daar toe te voegen")
                    .thingsFont(.listTitle)
            }
            .foregroundStyle(ThingsColor.accent)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

private func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double {
    min(max(value, range.lowerBound), range.upperBound)
}

extension MainView {
    /// Kleur van de strook tussen twee panelen: in Standaard wit, in een thema die van het paneel ernaast, en bij
    /// losse vlakken (Drukproef) en een afwijkende agenda (Karmijn) de vensterkleur.
    fileprivate func dividerFill(_ neighbour: Color) -> Color {
        switch ThemeStore.shared.look {
        case .standaard: ThingsColor.backgroundContent
        case .glas: WindowGradient.current == .geen ? ThingsColor.window : .clear
        case .drukproef, .karmijn, .telemetrie, .puls, .diskette, .etiket: ThingsColor.window
        default: neighbour
        }
    }
}

extension View {
    /// Een menu waarvan het label het lettertype en de kleur van het thema houdt. De randloze menustijl tekent macOS
    /// zelf, in de systeemletter en zijn eigen kleur: `.font` en `.foregroundStyle` op het label doen daar niets.
    /// Het pijltje van het systeem gaat hiermee weg; een menu dat er een hoort te tonen zet het zelf in zijn label.
    func themedMenu() -> some View {
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }

    /// Een paneel van het hoofdvenster; bij losse vlakken (Drukproef) met afgeronde hoeken, in Telemetrie met een
    /// afgesneden hoek en een haarlijn erom.
    /// Mailmodus en mailkolommen (één vlak binnen de vensterrand): afgeronde hoeken, ook in Etiket (op verzoek van de
    /// eigenaar), zodat ze bij de ronde vensterhoeken passen. Telemetrie houdt zijn schuine hoeken.
    /// `edge`: de rand tonen (tijdens het wisselen van de mailmodus niet, zie `ScreenSwap`).
    @ViewBuilder func mailModePanel(edge: Bool = true) -> some View {
        if ThemeStore.shared.look == .telemetrie {
            themePanel()
        } else {
            // Glas: zonder rand, de tegels erin dragen zichzelf.
            let shape = RoundedRectangle(cornerRadius: max(ThemeStore.shared.look.panelRadius, 12), style: .continuous)
            panelClip(shape)
                .overlay(shape.strokeBorder(ThemeStore.shared.look == .glas ? Color.clear : ThingsColor.separator, lineWidth: 1)
                    .swapBackdrop().allowsHitTesting(false))
        }
    }

    /// Een heel paneel afknippen op zijn vorm. Eerst samenvoegen: anders knipt SwiftUI elk onderdeel van het paneel apart
    /// af (de agenda dertien keer, over het hele vlak), en dat rekent macOS bij elk beeld van een beweging opnieuw uit.
    func panelClip(_ shape: some Shape) -> some View { compositingGroup().clipShape(shape) }

    /// `inset`: Glas geeft het paneel extra lucht langs de rand, in de kleur van het paneel (agenda, Tijd schrijven).
    @ViewBuilder func themePanel(inset: Color? = nil) -> some View {
        let radius = ThemeStore.shared.look.panelRadius
        if ThemeStore.shared.look == .glas, let inset {
            padding(10).background(WindowGradient.paneBackground(inset))
                .panelClip(RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else if ThemeStore.shared.look == .telemetrie {
            clipShape(ChamferedRect(cut: 16))
                .overlay(ChamferedRect(cut: 16).strokeBorder(ThingsColor.separator, lineWidth: 1).allowsHitTesting(false))
        } else if ThemeStore.shared.look == .etiket {
            // Afgerond (op verzoek van de eigenaar, net als de mail; de kaarten erin blijven recht), met een dunne rand:
            // in donker liggen de panelen anders niet los van het zwart.
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            clipShape(shape)
                .overlay(shape.strokeBorder(ThingsColor.separator, lineWidth: 1).allowsHitTesting(false))
        } else if radius > 0 {
            panelClip(RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            self
        }
    }
}

/// De agenda in de werkbank, klein of vergroot. Een eigen onderdeel: alleen dit leest de stand, anders bouwde
/// omschakelen het hele venster opnieuw op, net bij het begin van de beweging.
private struct AgendaPanel: View {
    let small: CGSize
    let large: CGSize

    var body: some View {
        let expanded = EventDetailStore.shared.isExpanded
        AgendaView()
            .themePanel(inset: ThingsColor.agendaBackground)
            .frame(width: expanded ? large.width : small.width, height: expanded ? large.height : small.height)
            .shadow(color: .black.opacity(expanded ? 0.18 : 0), radius: 16, y: 4)
            .swapSlide(.bank, index: 1, of: 3)
    }
}

/// Scheidingslijn tussen twee panelen die je door te slepen kunt verschuiven. In het midden een kort greepje, ook in
/// thema's met losse vlakken (daar is de lijn zelf onzichtbaar), zodat je ziet dat hij schuift. Dubbelklik zet terug.
struct SplitDivider: View {
    /// `true`: een horizontale lijn (verschuift op en neer); `false`: een verticale lijn (links/rechts).
    let isHorizontalLine: Bool
    var label: String? = nil
    var fill: Color = ThingsColor.backgroundContent
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void
    let onReset: () -> Void

    @State private var isHovering = false

    /// Glas: zo breed als de ruimte rond de panelen.
    static var thickness: CGFloat { ThemeStore.shared.look == .glas ? 20 : 7 }

    var body: some View {
        // Een echt klikvlak van 7 pt (geen overlay buiten de eigen afmetingen), met de zichtbare lijn in het midden.
        // Glas: bij de muis een dunne, zachte lijn in het oranje van het thema; elders de accentkleur.
        let glas = ThemeStore.shared.look == .glas
        let hoverColor = glas ? ThingsColor.running.opacity(0.55) : ThingsColor.accent
        ZStack {
            Rectangle().fill(fill)
            Rectangle()
                .fill(isHovering ? hoverColor
                      : (ThemeStore.shared.look.panelGap > 0 ? Color.clear : ThingsColor.separator))
                .frame(width: isHorizontalLine ? nil : (isHovering && !glas ? 2 : 1),
                       height: isHorizontalLine ? (isHovering && !glas ? 2 : 1) : nil)
            Capsule()
                .fill(isHovering ? (glas ? ThingsColor.running.opacity(0.8) : ThingsColor.accent)
                      : ThingsColor.textTertiary.opacity(0.45))
                .frame(width: isHorizontalLine ? 32 : 3, height: isHorizontalLine ? 3 : 32)
        }
        .frame(width: isHorizontalLine ? nil : Self.thickness, height: isHorizontalLine ? Self.thickness : nil)
        .contentShape(Rectangle())
        .onHover { inside in
            isHovering = inside
            if inside {
                (isHorizontalLine ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).set()
            } else {
                NSCursor.arrow.set()
            }
        }
        .simultaneousGesture(TapGesture(count: 2).onEnded { onReset() })
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    onChanged(isHorizontalLine ? value.translation.height : value.translation.width)
                }
                .onEnded { _ in onEnded() }
        )
            .accessibilityLabel(label ?? (isHorizontalLine ? "Schuif de verdeling tussen board en agenda"
                                                           : "Schuif de verdeling tussen agenda en Tijd schrijven"))
    }
}

/// Een van de modi, als in het menu Weergave: zwoegbank, mail, kolommen (⌘1–⌘3), adresboek (⌘5), tijdlijn (⌘6). De
/// gekozen oranje.
private extension View {
    /// Ruimte buiten het glas van een knop in de balk: zonder gedeeld vlak zet macOS de knoppen tegen elkaar aan.
    func toolbarGap() -> some View { padding(.horizontal, 3) }
}

private struct ModeButton: View {
    let index: Int
    let current: Int
    private static let modes = [("Zwoegbank", "square.grid.2x2"), ("Mail", "envelope"),
                                ("Mail in kolommen", "rectangle.split.3x1"), ("Adresboek", "person.crop.rectangle.stack"),
                                ("Tijdlijn", "calendar.day.timeline.left")]

    var body: some View {
        let mode = Self.modes[index]
        let button = Button { go(index) } label: { Image(systemName: mode.1) }
            .accessibilityLabel(mode.0)
            .help("\(mode.0) (⌘\(index >= 3 ? index + 2 : index + 1))")
        Group {
            if index == current {
                if #available(macOS 26.0, *) {
                    button.buttonStyle(.glassProminent).tint(ThingsColor.accent)
                } else {
                    button.foregroundStyle(ThingsColor.accent)
                }
            } else {
                button
            }
        }
        .toolbarGap()
    }

    private func go(_ index: Int) {
        guard index != current else { return }
        switch index {
        case 0: WindowRouter.show(mail: false)
        case 1: WindowRouter.show(mail: true)
        case 2: WindowRouter.showColumns()
        case 3: WindowRouter.showAddressBook()
        default: WindowRouter.showTimeline()
        }
    }
}

/// Welk venster voor staat: daar komt wat je opent (mail, adresboek), en daar gaat ⌘Z heen. Een los onderdeel, zodat
/// een wissel van focus (elke appwissel) niet het hele venster opnieuw laat tekenen.
private struct WindowKeyWatcher: View {
    let windowID: String
    @Environment(\.controlActiveState) private var activeState
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        Color.clear
            .onChange(of: activeState, initial: true) { _, state in
                if state == .key {
                    WindowViews.shared.becameKey(windowID)
                    UndoCenter.shared.manager = undoManager
                } else {
                    WindowViews.shared.resignedKey(windowID)
                }
            }
    }
}
