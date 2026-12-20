import SwiftData
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
import KeyboardShortcuts
#endif

/// Voorkeuren zoals Systeeminstellingen: links de onderdelen, rechts het gekozen paneel.
/// macOS: eigen venster (⌘,). iOS: een lijst met dezelfde rijen, zonder wat alleen op de Mac bestaat.
struct PreferencesView: View {
    @AppStorage("preferencesPane") private var paneRaw = PreferencesPane.accounts.rawValue

    private var pane: PreferencesPane { PreferencesPane(rawValue: paneRaw) ?? .accounts }

    var body: some View {
        #if os(macOS)
        NavigationSplitView {
            List(PreferencesPane.available, selection: Binding(get: { pane }, set: { paneRaw = ($0 ?? pane).rawValue })) {
                PaneLabel(pane: $0).tag($0)
            }
            .navigationSplitViewColumnWidth(200)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            NavigationStack { pane.content.navigationTitle(pane.title) }
                .id(pane)
        }
        .frame(width: 820, height: 600)
        #else
        NavigationStack {
            List(PreferencesPane.available) { pane in
                NavigationLink { pane.content.navigationTitle(pane.title) } label: { PaneLabel(pane: pane) }
            }
            .navigationTitle("Voorkeuren")
        }
        #endif
    }
}

enum PreferencesPane: String, CaseIterable, Identifiable {
    case accounts, display, agenda, integrations, animations, notifications, shortcuts, other

    var id: String { rawValue }

    static var available: [PreferencesPane] {
        #if os(macOS)
        // Klantversie: zonder Claude (Integraties) en zonder Overig (klanten, facturatie, iCloud, inspreken).
        Klantversie.aan ? allCases.filter { $0 != .integrations && $0 != .other } : allCases
        #else
        [.display, .other]
        #endif
    }

    var title: String {
        switch self {
        case .accounts: "Accounts"
        case .display: "Weergave"
        case .agenda: "Agenda"
        case .integrations: "Integraties"
        case .animations: "Animaties"
        case .notifications: "Meldingen"
        case .shortcuts: "Sneltoetsen"
        case .other: "Overig"
        }
    }

    var symbol: String {
        switch self {
        case .accounts: "at"
        case .display: "paintbrush"
        case .agenda: "calendar"
        case .integrations: "puzzlepiece.extension"
        case .animations: "wand.and.stars"
        case .notifications: "bell"
        case .shortcuts: "command"
        case .other: "gearshape"
        }
    }

    @MainActor @ViewBuilder var content: some View {
        switch self {
        case .display: DisplayPreferences()
        case .other: OtherPreferences()
        #if os(macOS)
        case .accounts: SignaturePreferences()
        case .agenda: CalendarsPreferences()
        case .integrations: IntegrationsPreferences()
        case .animations: AnimationPreferences()
        case .notifications: NotificationPreferences()
        case .shortcuts: ShortcutPreferences()
        #else
        default: EmptyView()
        #endif
        }
    }
}

/// Het SF Symbol met de naam ernaast.
private struct PaneLabel: View {
    let pane: PreferencesPane

    var body: some View {
        Label(pane.title, systemImage: pane.symbol)
    }
}

#if os(macOS)
// MARK: - Integraties

private struct IntegrationsPreferences: View {
    var body: some View {
        Form {
            Section {
                NavigationLink {
                    ClaudePreferences().navigationTitle("Claude")
                } label: {
                    Label("Claude", systemImage: "sparkles")
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Animaties

private struct AnimationPreferences: View {
    var body: some View {
        Form {
            Section("Vouwen") {
                ForEach(FoldSpeed.allCases) { part in
                    FoldSpeedRow(part: part)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Sneltoetsen

private struct ShortcutPreferences: View {
    var body: some View {
        Form {
            Section("Snelle invoer") {
                KeyboardShortcuts.Recorder("Sneltoets", name: .quickEntry)
                if !Klantversie.aan { KeyboardShortcuts.Recorder("Tweede sneltoets", name: .quickEntryAlt) }
            }
            if !Klantversie.aan {
                Section("Inspreken") {
                    KeyboardShortcuts.Recorder("Sneltoets", name: .dictate)
                    KeyboardShortcuts.Recorder("Sneltoets verbetering", name: .dictateFeedback)
                }
            }
            MailModeKeysSection()
        }
        .formStyle(.grouped)
    }
}
#endif

// MARK: - Agenda's

private struct CalendarsPreferences: View {
    @AppStorage(SettingsKey.hiddenCalendars) private var hiddenRaw = ""
    @AppStorage(SettingsKey.timelineIgnored) private var timelineIgnoredRaw = ""
    @AppStorage(SettingsKey.defaultCalendar) private var defaultCalendar = ""
    @AppStorage(SettingsKey.officeAddress) private var officeAddress = AppSettings.defaultOfficeAddress
    @AppStorage(SettingsKey.homeAddress) private var homeAddress = ""
    @AppStorage(SettingsKey.eventOpacity) private var eventOpacity = 0.18
    @AppStorage(SettingsKey.glasEventOpacity) private var glasEventOpacity = 1.0
    @AppStorage(SettingsKey.glasEventStyle) private var glasEventStyle = "agenda"
    @AppStorage(SettingsKey.agendaMode) private var agendaMode = "week"
    @AppStorage(SettingsKey.workDays) private var workDays = "1,2,3,4,5"
    @AppStorage(SettingsKey.startHour) private var startHour = 8
    @AppStorage(SettingsKey.endHour) private var endHour = 18

    private let service = CalendarService.shared
    private static let dayNames = ["ma", "di", "wo", "do", "vr", "za", "zo"]

    var body: some View {
        Form {
            Section("Indeling") {
                WerkSegmented(title: "Weergave", selection: $agendaMode, options: [("week", "Werkweek"), ("day", "Dag")])

                LabeledContent("Werkdagen") {
                    HStack(spacing: 4) {
                        ForEach(1...7, id: \.self) { day in
                            Toggle(Self.dayNames[day - 1], isOn: dayBinding(day))
                                .werkChipToggle()
                        }
                    }
                }
                Stepper("Begin: \(startHour):00", value: $startHour, in: 0...(endHour - 1))
                Stepper("Einde: \(endHour):00", value: $endHour, in: (startHour + 1)...24)
            }

            if service.hasAccess {
                Section {
                    ForEach(service.calendars) { calendar in
                        HStack {
                            Toggle(isOn: visibleBinding(calendar.id)) {
                                Label {
                                    Text(calendar.originalTitle)
                                } icon: {
                                    Image(systemName: "circle.fill").foregroundStyle(calendar.color)
                                }
                            }
                            #if os(macOS)
                            .werkCheckbox()
                            #endif
                            Spacer()
                            // Eigen naam in Werkbank (leeg: de naam van de agenda zelf).
                            TextField("Naam van \(calendar.originalTitle)",
                                      text: Binding(get: { CalendarNames.name(for: calendar.id) ?? "" },
                                                    set: { service.rename(calendar: calendar.id, to: $0) }),
                                      prompt: Text(calendar.originalTitle))
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 180)
                            if service.hasCustomColor(calendar.id) {
                                Button {
                                    service.setColor(nil, forCalendar: calendar.id)
                                } label: {
                                    Image(systemName: "arrow.uturn.backward")
                                }
                                .buttonStyle(.borderless)
                                .help("Oorspronkelijke kleur terugzetten")
                            }
                            ColorPicker("Kleur van \(calendar.title)",
                                        selection: Binding(get: { calendar.color },
                                                           set: { service.setColor($0, forCalendar: calendar.id) }),
                                        supportsOpacity: false)
                                .labelsHidden()
                        }
                    }
                } header: {
                    Text("Zichtbare agenda's")
                }

                #if os(macOS)
                // De tijdlijn onder de agenda: welke agenda's meetellen voor druk of rustig.
                Section("Tijdlijn") {
                    ForEach(service.calendars.filter { !AppSettings.parseHidden(hiddenRaw).contains($0.id) }) { calendar in
                        Toggle(isOn: countsBinding(calendar.id)) {
                            Label {
                                Text(calendar.title)
                            } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(calendar.color)
                            }
                        }
                        .werkCheckbox()
                    }
                }
                #endif

                Section("Standaard agenda") {
                    Picker("Nieuwe afspraken in", selection: $defaultCalendar) {
                        Text("Automatisch (\"Werk\" of eerste)").tag("")
                        ForEach(service.writableCalendars) { calendar in
                            Text(calendar.title).tag(calendar.id)
                        }
                    }
                }
                Section {
                    if ThemeStore.shared.look == .glas {
                        WerkSegmented(title: "Stijl", selection: $glasEventStyle,
                                      options: [("agenda", "Agenda"), ("vol", "Vol"), ("glaskaart", "Glaskaart")])
                    }
                    if ThemeStore.shared.look != .glas || glasEventStyle == "vol" {
                    LabeledContent("Dekking") {
                        HStack {
                            let value = ThemeStore.shared.look == .glas ? $glasEventOpacity : $eventOpacity
                            Slider(value: value, in: 0.1...1, step: 0.05)
                            Text("\(Int((value.wrappedValue * 100).rounded())) %")
                                .monospacedDigit()
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                    }
                } header: {
                    Text("Kleur van afspraken")
                }

                Section("Reistijd per auto") {
                    TextField("Kantoor", text: $officeAddress, prompt: Text("Straat 1, 1234 AB Plaats"))
                    TextField("Thuis", text: $homeAddress, prompt: Text("Straat 1, 1234 AB Plaats"))
                }
            } else {
                Section {
                    CalendarAccessView(service: service)
                        .frame(minHeight: 260)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func countsBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !AppSettings.parseHidden(timelineIgnoredRaw).contains(id) },
            set: { counts in
                var ignored = AppSettings.parseHidden(timelineIgnoredRaw)
                if counts { ignored.remove(id) } else { ignored.insert(id) }
                timelineIgnoredRaw = ignored.sorted().joined(separator: ",")
            }
        )
    }

    private func visibleBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !AppSettings.parseHidden(hiddenRaw).contains(id) },
            set: { visible in
                var hidden = AppSettings.parseHidden(hiddenRaw)
                if visible { hidden.remove(id) } else { hidden.insert(id) }
                hiddenRaw = hidden.sorted().joined(separator: ",")
            }
        )
    }

    private func dayBinding(_ day: Int) -> Binding<Bool> {
        Binding(
            get: { AppSettings.parseWorkDays(workDays).contains(day) },
            set: { on in
                var days = Set(AppSettings.parseWorkDays(workDays))
                if on { days.insert(day) } else if days.count > 1 { days.remove(day) }
                workDays = days.sorted().map(String.init).joined(separator: ",")
            }
        )
    }
}

// MARK: - Weergave

private struct DisplayPreferences: View {
    @AppStorage(SettingsKey.appearance) private var appearance = AppearanceSetting.system.rawValue
    @AppStorage(SettingsKey.miniTimerSize) private var miniTimerSize = MiniTimerSize.small.rawValue
    @AppStorage(SettingsKey.mailLogos) private var mailLogos = true
    @AppStorage(SettingsKey.windowGradient) private var gradient = WindowGradient.geen.rawValue
    @AppStorage(SettingsKey.wallpaperVersion) private var wallpaperVersion = 0.0
    @AppStorage(SettingsKey.wallpaperOpacity) private var wallpaperOpacity = 1.0
    @AppStorage(SettingsKey.glasGridCell) private var gridCell = 40.0
    @AppStorage(SettingsKey.glasGridWidth) private var gridWidth = 1.0
    @AppStorage(SettingsKey.glasGridColor) private var gridColorHex = -1
    @AppStorage(SettingsKey.glasGridDots) private var gridDots = false
    #if os(macOS)
    @AppStorage(DockIcon.key) private var dockIcon = DockIcon.papier.rawValue
    #endif

    var body: some View {
        Form {
            Section("Uiterlijk") {
                WerkSegmented(title: "Licht of donker", selection: $appearance,
                              options: AppearanceSetting.allCases.map { ($0.rawValue, $0.title) })
                LabeledContent("Accentkleur") {
                    HStack(spacing: 10) {
                        ColorPicker("Accentkleur", selection: Binding(
                            get: { ThemeStore.shared.color(.accent) },
                            set: { if let hex = ThemeColor.hex(of: $0) { ThemeStore.shared.setAccent(hex) } }),
                                    supportsOpacity: false)
                            .labelsHidden()
                        if ThemeStore.shared.hasCustomAccent {
                            Button("Standaard") { ThemeStore.shared.resetAccent() }
                        }
                    }
                }

                if ThemeStore.shared.look == .glas {
                    LabeledContent("Achtergrond") {
                        HStack(spacing: 14) {
                            ForEach(WindowGradient.allCases) { option in
                                gradientSwatch(option)
                            }
                        }
                    }
                    if gradient == WindowGradient.eigen.rawValue {
                        LabeledContent("Transparantie") {
                            HStack(spacing: 10) {
                                Slider(value: Binding(get: { 1 - wallpaperOpacity }, set: { wallpaperOpacity = 1 - $0 }),
                                       in: 0...0.9)
                                    .frame(width: 180)
                                Text("\(Int(((1 - wallpaperOpacity) * 100).rounded())) %")
                                    .monospacedDigit()
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                    WerkSegmented(title: "Raster", selection: $gridDots,
                                  options: [(value: false, label: "Lijnen"), (value: true, label: "Stippen")])
                    LabeledContent("Afstand") {
                        HStack(spacing: 10) {
                            Slider(value: $gridCell, in: 8...160, step: 0.5).frame(width: 180)
                            Text(gridCell.formatted(.number.precision(.fractionLength(0...1))) + " pt")
                                .monospacedDigit().frame(width: 56, alignment: .trailing)
                        }
                    }
                    LabeledContent(gridDots ? "Stip" : "Lijndikte") {
                        HStack(spacing: 10) {
                            Slider(value: $gridWidth, in: 0.5...4, step: 0.125).frame(width: 180)
                            // Een stip is twee keer de lijndikte breed (`GlassSpanGrid`).
                            Text((gridDots ? max(1, gridWidth * 2) : gridWidth)
                                .formatted(.number.precision(.fractionLength(1...3))) + " pt")
                                .monospacedDigit().frame(width: 56, alignment: .trailing)
                        }
                    }
                    LabeledContent("Kleur") {
                        HStack(spacing: 10) {
                            ColorPicker("Kleur van het raster", selection: Binding(
                                get: { gridColorHex < 0 ? Color.secondary : Color(hex: UInt32(gridColorHex)) },
                                set: { gridColorHex = ThemeColor.hex(of: $0).map(Int.init) ?? -1 }), supportsOpacity: false)
                                .labelsHidden()
                            if gridColorHex >= 0 {
                                Button("Standaard") { gridColorHex = -1 }
                            }
                        }
                    }
                }
            }

            Section {
                NavigationLink("Thema") { ThemePreferences().navigationTitle("Thema") }
                NavigationLink("Kolommen") { ColumnsPreferences().navigationTitle("Kolommen") }
            }

            #if os(macOS)
            // Glas kiest zijn eigen icoon (licht of donker).
            if ThemeStore.shared.look != .glas {
            Section("Dock") {
                WerkSegmented(title: "Icoon", selection: $dockIcon,
                              options: DockIcon.allCases.map { ($0.rawValue, $0.title) })
                .onChange(of: dockIcon) { _, value in
                    (DockIcon(rawValue: value) ?? .papier).apply()
                }
            }
            }

            if !Klantversie.aan {
                Section {
                    WerkSegmented(title: "Grootte", selection: $miniTimerSize,
                                  options: MiniTimerSize.allCases.map { ($0.rawValue, $0.title) })
                } header: {
                    Text("Minitimer")
                }
            }

            Section("Mail") {
                Toggle("Logo's bij afzenders", isOn: $mailLogos)
            }

            TimelineHiddenAppsSection()
            #endif
        }
        .formStyle(.grouped)
        .onChange(of: appearance) { _, new in
            #if os(macOS)
            AppearanceSetting(stored: new).applyToApp()
            #endif
        }
    }

    private func gradientSwatch(_ option: WindowGradient) -> some View {
        let selected = gradient == option.rawValue
        let empty = option == .eigen && WallpaperCache.load() == nil
        return Button { pick(option) } label: {
            VStack(spacing: 4) {
                WindowGradientView(gradient: option)
                    .overlay {
                        if empty {
                            Image(systemName: "plus")
                                .font(.werk(size: 11, weight: .semibold))
                                .foregroundStyle(ThingsColor.textSecondary)
                        }
                    }
                    .id(option == .eigen ? wallpaperVersion : 0)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.separator))
                    .frame(width: 30, height: 30)
                    .padding(3)
                    .overlay(Circle().strokeBorder(ThingsColor.accent, lineWidth: 2).opacity(selected ? 1 : 0))
                Text(option.title).font(.werk(size: 10))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        #if os(macOS)
        .contextMenu {
            if option == .eigen, !empty { Button("Andere afbeelding…") { chooseWallpaper() } }
        }
        #endif
    }

    /// Eigen: zonder afbeelding eerst een kiezen; daarna wisselt een klik gewoon naar de eigen achtergrond.
    private func pick(_ option: WindowGradient) {
        #if os(macOS)
        if option == .eigen, WallpaperCache.load() == nil || gradient == option.rawValue {
            chooseWallpaper()
            return
        }
        #endif
        gradient = option.rawValue
    }

    #if os(macOS)
    private func chooseWallpaper() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if WindowGradient.storeWallpaper(from: url) {
            wallpaperVersion = UserDefaults.standard.double(forKey: SettingsKey.wallpaperVersion)
            gradient = WindowGradient.eigen.rawValue
        }
    }
    #endif
}

#if os(macOS)
/// Duur van één vouwanimatie (`DuoFold`), in seconden.
private struct FoldSpeedRow: View {
    let part: FoldSpeed
    @AppStorage private var duration: Double

    init(part: FoldSpeed) {
        self.part = part
        _duration = AppStorage(wrappedValue: part.defaultDuration, part.key)
    }

    var body: some View {
        LabeledContent(part.title) {
            HStack(spacing: 10) {
                Slider(value: $duration, in: FoldSpeed.range, step: 0.05)
                    .frame(width: 180)
                Text("\(duration.formatted(.number.precision(.fractionLength(2)))) s")
                    .monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
            }
        }
    }
}
#endif

// MARK: - Kolommen

/// Kolommen van het board beheren: toevoegen, hernoemen, icoon en kleur, verwijderen.
private struct ColumnsPreferences: View {
    @Query(sort: \ColumnRecord.sortOrder) private var records: [ColumnRecord]
    @State private var request: ColumnRequest?

    var body: some View {
        Form {
            Section {
                ForEach(records) { record in
                    HStack(spacing: 10) {
                        Button {
                            request = .icon(record.key)
                        } label: {
                            ColumnIcon(symbol: record.symbol, color: record.column.color)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Icoon en kleur kiezen")
                        .accessibilityLabel("Icoon en kleur van \(record.title) kiezen")

                        Text(record.title)
                        Spacer()

                        Button { request = .rename(record.key) } label: { Image(systemName: "pencil") }
                            .buttonStyle(.borderless)
                            .help("Naam wijzigen")
                            .accessibilityLabel("Wijzig de naam van \(record.title)")
                        Button { request = .delete(record.key) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .disabled(records.count <= 1)
                            .help(records.count <= 1 ? "De laatste kolom blijft altijd staan" : "Kolom verwijderen")
                            .accessibilityLabel("Verwijder \(record.title)")
                    }
                }
            } header: {
                Text("Kolommen van het board")
            }

            Section {
                Button("Kolom toevoegen…") { request = .add }
            }
        }
        .formStyle(.grouped)
        .columnManagement($request)
    }
}

// MARK: - Overig

private struct OtherPreferences: View {
    @AppStorage(SettingsKey.roundingMinutes) private var rounding = 15
    @AppStorage(SettingsKey.longRunMinutes) private var longRunMinutes = 60
    @AppStorage(SettingsKey.googleAPIKey) private var apiKey = ""
    @AppStorage(SettingsKey.googleCX) private var searchEngineID = ""
    @AppStorage(Persistence.cloudToggleKey) private var iCloudSync = true

    @Environment(\.modelContext) private var context
    @Query(sort: \ClientMapping.domain) private var mappings: [ClientMapping]
    @Query(sort: \ColumnRecord.sortOrder) private var allColumns: [ColumnRecord]
    @State private var newDomain = ""
    @State private var newClient = ""
    @State private var managingClients = false

    var body: some View {
        Form {
            Section {
                NavigationLink("Verbeteringen") { FeatureRequestsPreferences().navigationTitle("Verbeteringen") }
            }

            #if os(macOS)
            Section("Inspreken") {
                DictationPreferences()
            }
            #else
            Section("Inspreken") {
                PhoneDictationPreferences()
            }
            #endif

            Section {
                Toggle("Synchroniseren via iCloud", isOn: $iCloudSync)
                    .disabled(!Persistence.isCloudBuild)
            } header: {
                Text("iCloud")
            } footer: {
                Text(iCloudStatus)
            }

            if Persistence.isCloudBuild { Section("Synchronisatie-details") { syncDetails } }

            Section("Klanten") {
                LabeledContent("Klanten") {
                    Text("\(ClientDirectory.shared.records.count)").monospacedDigit().foregroundStyle(.secondary)
                }
                #if os(macOS)
                Button("Klanten beheren…") { managingClients = true }
                #else
                NavigationLink("Klanten beheren") {
                    ClientsEditor().navigationTitle("Klanten")
                }
                #endif
            }
            .task { await ClientDirectory.shared.refresh() }
            #if os(macOS)
            .sheet(isPresented: $managingClients) {
                VStack(spacing: 0) {
                    ClientsEditor()
                    Divider()
                    HStack {
                        Spacer()
                        Button("Klaar") { managingClients = false }
                            .keyboardShortcut(.defaultAction)
                    }
                    .padding(12)
                }
                .frame(width: 640, height: 600)
            }
            #endif

            #if os(macOS)
            Section("iCloud Drive") {
                let sync = PreferencesSync.shared
                LabeledContent("Map Werkbank") {
                    if sync.isAvailable {
                        Button("Openen") { NSWorkspace.shared.open(WerkbankFolder.url) }
                    } else {
                        Text("Niet beschikbaar").foregroundStyle(.secondary)
                    }
                }
                if let date = sync.lastSync {
                    LabeledContent("Voorkeuren") {
                        Text("\(DutchDate.dayAndTime(date)) · \(sync.lastSource ?? "")")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            #endif

            Section("Facturatie") {
                Picker("Afronden op", selection: $rounding) {
                    Text("1 minuut").tag(1)
                    Text("6 minuten").tag(6)
                    Text("15 minuten").tag(15)
                }
                Stepper("Waarschuwing na \(longRunMinutes) min zonder pauze",
                        value: $longRunMinutes, in: 15...480, step: 15)
            }

            Section {
                ForEach(mappings) { mapping in
                    HStack {
                        Text(mapping.domain).monospaced()
                        Spacer()
                        Text(mapping.client).foregroundStyle(ThingsColor.textSecondary)
                        Button(role: .destructive) {
                            context.delete(mapping)
                            try? context.save()
                        } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField("domein.nl", text: $newDomain)
                    TextField("Klant", text: $newClient)
                    Button("Voeg toe") { addMapping() }
                        .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty
                                  || newClient.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Koppeltabel domein → klant")
            }

            Section {
                SecureField("API-sleutel", text: $apiKey)
                TextField("Search Engine ID (cx)", text: $searchEngineID)
            } header: {
                Text("Logo's zoeken (Google Afbeeldingen)")
            }
        }
        .formStyle(.grouped)
    }

    private func addMapping() {
        BoardService.upsertMapping(domain: newDomain.trimmingCharacters(in: .whitespaces),
                                   client: newClient.trimmingCharacters(in: .whitespaces), in: context)
        try? context.save()
        newDomain = ""
        newClient = ""
    }
}

extension OtherPreferences {
    fileprivate var iCloudStatus: String {
        switch Persistence.cloudState {
        case .notCloudBuild:
            return "Deze build is niet voor iCloud ingericht: de gegevens blijven alleen op dit apparaat."
        case .active:
            return "Actief: kaarten, kolommen, subtaken en tijdregels worden via iCloud met je andere apparaten gesynchroniseerd. Voorkeuren, de agenda-keuze, de indeling van het venster en de Gmail-login blijven per apparaat. Een wijziging van deze schakelaar geldt na herstarten."
        case .switchedOff:
            return "Uit: de gegevens blijven alleen op dit apparaat. Geldt na herstarten."
        case .noAccount:
            return "Niet actief: log in bij iCloud op dit apparaat en start Werkbank opnieuw."
        case .failed(let reason):
            return "iCloud kon niet starten, de gegevens staan nu alleen op dit apparaat. Reden: \(reason)"
        }
    }
}

extension OtherPreferences {
    /// Wat dit apparaat nu heeft en wanneer iCloud voor het laatst iets deed: vergelijk dit op je Mac en iPhone.
    @ViewBuilder fileprivate var syncDetails: some View {
        let monitor = SyncMonitor.shared
        syncRow("Laatste import (binnenhalen)", monitor.imported)
        syncRow("Laatste export (wegschrijven)", monitor.exported)
        if let setup = monitor.setup, !setup.succeeded { syncRow("Start van de koppeling", setup) }

        // Tellingen in de database (niet alle rijen inlezen); ververst bij elke import of export hierboven.
        let cards = (try? context.fetchCount(FetchDescriptor<TodoCard>())) ?? 0
        let done = (try? context.fetchCount(FetchDescriptor<TodoCard>(predicate: #Predicate { $0.columnRaw == "done" }))) ?? 0
        LabeledContent("Taken op het board", value: "\(cards - done)")
        LabeledContent("Afgeronde taken", value: "\(done)")
        LabeledContent("Subtaken", value: "\((try? context.fetchCount(FetchDescriptor<Subtask>())) ?? 0)")
        LabeledContent("Tijdregels", value: "\((try? context.fetchCount(FetchDescriptor<TimeEntry>())) ?? 0)")
        LabeledContent("Kolommen", value: "\(allColumns.count)")
        Text(allColumns.map { "\($0.title) (\($0.key.prefix(8)))" }.joined(separator: ", "))
            .font(.caption)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
    }

    private func syncRow(_ title: String, _ entry: SyncMonitor.Entry?) -> some View {
        LabeledContent(title) {
            if let entry {
                VStack(alignment: .trailing, spacing: 2) {
                    Text((entry.succeeded ? "gelukt " : "mislukt ") + DutchDate.dayAndTime(entry.date))
                    if let error = entry.error {
                        Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                    }
                }
            } else {
                Text("nog niet sinds het starten")
            }
        }
    }
}

#if os(macOS)
/// Apps die de tijdlijn niet bij de apps toont: weer tonen met het oogje, verbergen uit de apps van vandaag (of met een
/// rechtsklik op een app in de tijdlijn).
private struct TimelineHiddenAppsSection: View {
    @AppStorage(SettingsKey.timelineHiddenApps) private var raw = ""

    var body: some View {
        let hidden = TimelineModel.hiddenApps(raw)
        let today = Set(TimelineStore.shared.day(.now).windows.map(\.app)).subtracting(hidden).filter { !$0.isEmpty }.sorted()
        Section("Verborgen in de tijdlijn") {
            ForEach(hidden, id: \.self) { name in
                LabeledContent(name) {
                    Button { raw = hidden.filter { $0 != name }.joined(separator: "\n") } label: {
                        Image(systemName: "eye")
                    }
                    .buttonStyle(.borderless)
                    .help("Weer tonen")
                    .accessibilityLabel("Weer tonen")
                }
            }
            Menu("App verbergen") {
                ForEach(today, id: \.self) { name in
                    Button(name) { raw = (hidden + [name]).joined(separator: "\n") }
                }
            }
            .disabled(today.isEmpty)
        }
    }
}
#endif
