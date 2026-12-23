import AppKit
import SwiftData
import SwiftUI
import WerkbankCore

/// Details van een agenda-afspraak, als paneel boven het hoofdvenster.
struct EventDetailView: View {
    let target: EventTarget
    /// Losgehaald: wat er in de editor stond, zodat het zwevende venster verdergaat waar je was.
    var carry: EventCarry? = nil
    /// In een eigen zwevend venster (geen greep, klik ernaast sluit niet).
    var floating = false
    let onClose: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    private let service = CalendarService.shared
    @AppStorage(SettingsKey.hiddenCalendars) private var disabledRaw = ""

    private var existing: AgendaEvent? {
        if case .existing(let event) = target { return event }
        return nil
    }

    /// Hulp voor de weergave van een nieuwe afspraak: een lege "afspraak" met het gekozen tijdvak.
    private var event: AgendaEvent {
        if let existing { return existing }
        guard case .new(let start, let end) = target else { fatalError("onbereikbaar") }
        return AgendaEvent(id: "new", title: "", start: start, end: end, isAllDay: false, calendarID: "",
                           calendarTitle: "", color: .accentColor, eventIdentifier: "", isRecurring: false,
                           location: nil, notes: nil, url: nil, organizer: nil, attendees: [])
    }
    @State private var flightSource = FlightSource()
    @State private var original: EventEdit?
    @State private var draft: EventEdit?
    @State private var isEditing = false
    @State private var errorText: String?
    @State private var askSpan: SpanAction?
    /// Verwijderen van een afspraak met deelnemers: eerst bevestigen.
    @State private var confirmDelete = false
    /// Het vinkje bij een afspraak met deelnemers: eerst vragen, dan pas naar deze agenda ("Gedaan").
    @State private var confirmDone: AgendaCalendar?
    /// Delete (⌫) verwijdert de afspraak waarvan de details open staan (alleen in het venster van deze details).
    @State private var keyMonitor: Any?
    @State private var window: NSWindow?
    /// Bewerken: welk tekstveld de cursor heeft; welke datum- of tijdvelden (AppKit) de focus hebben.
    @FocusState private var editorField: EditorField?
    @State private var pickerFocus: Set<String> = []
    /// Klantsuggesties bij de titel: de gemarkeerde, en de titel waarbij de lijst dicht is (gekozen of Esc).
    @State private var titleHighlight = 0
    @State private var settledTitle: String?
    /// De locatie voor kaart en reistijd: even na de laatste toets.
    @State private var mapLocation = ""
    /// Het blok met de focus; de editor scrolt erheen (Tab gaat ook langs wat onder de rand staat).
    @State private var scrollTarget: String?
    /// Het zwevende venster waar je de afspraak met de greep naartoe sleept.
    @State private var floatingPanel: NSPanel?
    /// Breed genoeg (drie dagkolommen of een zwevend venster) voor de velden in twee kolommen, zonder scrollen.
    @State private var wide = false
    /// Laag venster (de agenda als strook): geen kop, minder lucht, zodat de velden erin passen.
    @State private var short = false

    private enum SpanAction: Hashable, Identifiable {
        case save, delete
        case move(AgendaCalendar)
        var id: Self { self }
    }

    var body: some View {
        // Glas: de knoppen en vinkjes zijn glas, en glas moet weten op welk vlak het ligt.
        if ThemeStore.shared.look == .glas {
            panel.glassSurface(ThemeStore.shared.rgb(.surface)).background(FlightProbe(source: flightSource))
        } else {
            panel
        }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            if !floating { grabber }
            if isEditing, let binding = Binding($draft) {
                editor(binding)
            } else {
                reader
            }
        }
        .padding(.top, floating ? 22 : 0)   // ruimte voor de vensterknoppen
        .background(ThingsColor.backgroundContent)
        .opacity(floatingPanel == nil ? 1 : 0)
        // Klik buiten het venster sluit het (niet als je wijzigingen hebt die nog niet zijn opgeslagen).
        .background(OutsideClickCatcher {
            if !floating, !isEditing || draft == original { onClose() }
        })
        .onGeometryChange(for: Bool.self) { $0.size.width >= 600 } action: { wide = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.height < 480 } action: { short = $0 }
        .overlay(alignment: .topTrailing) {
            if ThemeStore.shared.look == .glas {
                GlassButton(size: .sm, width: 28, action: onClose) {
                    Image(systemName: "xmark").font(.werk(size: 10, weight: .bold))
                }
                .padding(.top, floating ? 10 : 14)
                .padding(.trailing, 14)
                .help("Sluiten")
                .accessibilityLabel("Sluiten")
            } else {
            Button(action: onClose) {
                if ThemeStore.shared.look == .etiket {
                    EtiketKey(symbol: "xmark", size: 24)
                        .padding(.top, floating ? 10 : 14)
                        .padding(.trailing, 14)
                } else {
                    Image(systemName: "xmark.circle.fill")
                        .font(.werk(size: 17))
                        .foregroundStyle(ThingsColor.textTertiary)
                        .padding(10)
                }
            }
            .buttonStyle(.plain)
            .help("Sluiten")
            .accessibilityLabel("Sluiten")
            }
        }
        .task {
            if let carry {
                original = carry.original
                draft = carry.draft
                isEditing = carry.isEditing
            } else if let existing {
                original = service.editableEvent(for: existing)
                // Eén klik op een afspraak opent meteen bewerken; alleen-lezen blijft de lezer.
                if let original, original.canModify {
                    draft = original
                    isEditing = true
                }
            } else if case .new(let start, let end) = target {
                var blank = service.blankEdit(start: start, end: end, hiddenCalendarIDs: AppSettings.parseHidden(disabledRaw))
                blank.title = Self.titlePrefix
                original = blank
                draft = blank
                isEditing = true
                await focusTitleAtEnd()
            }
            await ClientDirectory.shared.refresh()
        }
        .onChange(of: draft) { _, _ in updatePreview() }
        .onChange(of: pickerFocus) { _, _ in updatePreview() }
        .onChange(of: isEditing) { _, _ in updatePreview() }
        .task(id: draft?.location) {
            let location = (draft?.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !mapLocation.isEmpty || location.isEmpty {
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
            }
            mapLocation = location
        }
        .confirmationDialog("Deze afspraak herhaalt",
                            isPresented: Binding(get: { askSpan != nil }, set: { if !$0 { askSpan = nil } }),
                            titleVisibility: .visible, presenting: askSpan) { action in
            Button("Alleen deze \(Self.verb(action))") { commit(action, future: false) }
            Button("Deze en alle volgende \(Self.verb(action))") {
                commit(action, future: true)
            }
            Button("Annuleer", role: .cancel) {}
        }
        // Hier en niet bij het lezen: een klik op een afspraak opent meteen de bewerker, en daar kwam de vraag niet.
        .confirmationDialog("Afspraak met deelnemers verwijderen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Verwijderen", role: .destructive) { commit(.delete, future: false) }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text("\(event.title) · \(event.attendees.count) deelnemers")
        }
        .confirmationDialog("Afspraak met deelnemers naar \(confirmDone?.title ?? "")?",
                            isPresented: Binding(get: { confirmDone != nil }, set: { if !$0 { confirmDone = nil } }),
                            titleVisibility: .visible, presenting: confirmDone) { target in
            Button("Naar \(target.title)") { markDone(target) }
            Button("Annuleer", role: .cancel) {}
        } message: { _ in
            Text("\(event.title) · \(event.attendees.count) deelnemers")
        }
        .background(WindowReader(window: $window))
        .onAppear(perform: installKeys)
        .onDisappear {
            removeKeys()
            if EventDetailStore.shared.preview != nil { EventDetailStore.shared.preview = nil }
        }
    }

    /// Greep bovenaan: pak vast en sleep, dan gaat de afspraak mee als een los zwevend venster.
    private var grabber: some View {
        Image(systemName: "line.3.horizontal")
            .font(.werk(size: 15, weight: .semibold))
            .foregroundStyle(ThingsColor.textTertiary)
            .frame(width: 96, height: 22)
            .background(RoundedRectangle(cornerRadius: ThemeStore.shared.look == .etiket ? 0 : 8, style: .continuous)
                .fill(ThingsColor.backgroundSidebar))
            .contentShape(Rectangle())
            .padding(.top, 8)
            .onHover { inside in
                if inside { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
            }
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { value in
                        if floatingPanel == nil, hypot(value.translation.width, value.translation.height) > 12 {
                            let carry = EventCarry(original: original, draft: draft, isEditing: isEditing)
                            floatingPanel = FloatingEvent.open(target: target, carry: carry, appState: appState)
                        }
                        if let floatingPanel, let window, let content = window.contentView {
                            // Van vensterpunten (y omlaag) naar schermpunten (y omhoog).
                            let point = NSPoint(x: value.location.x, y: content.frame.height - value.location.y)
                            FloatingEvent.move(floatingPanel, grabAt: window.convertPoint(toScreen: point))
                        }
                    }
                    .onEnded { _ in
                        if let floatingPanel {
                            floatingPanel.makeKeyAndOrderFront(nil)
                            onClose()
                        }
                    }
            )
            .accessibilityLabel("Afspraak loshalen")
            .accessibilityAction { 
                let carry = EventCarry(original: original, draft: draft, isEditing: isEditing)
                let panel = FloatingEvent.open(target: target, carry: carry, appState: appState)
                panel.center()
                onClose()
            }
    }

    private func addToTimesheet() {
        if TimerService.addCalendarEvent(event, in: context) != nil {
            appState.showToast("Afspraak toegevoegd aan Tijd schrijven")
        } else {
            appState.showToast("Deze afspraak staat al in Tijd schrijven")
        }
    }

    private func startEditing() {
        guard !isEditing, let original, original.canModify else { return }
        draft = original
        errorText = nil
        isEditing = true
    }

    /// Niets ingetikt of gewijzigd. De titel van een nieuwe afspraak telt als leeg zolang er alleen "GH:" staat.
    private func isUntouched(_ draft: EventEdit) -> Bool {
        guard let original else { return true }
        var compared = draft
        let bare = draft.title.trimmingCharacters(in: .whitespaces)
        if existing == nil, bare.isEmpty || bare == Self.titlePrefix.trimmingCharacters(in: .whitespaces) {
            compared.title = original.title
        }
        return compared == original
    }

    private func save() {
        if event.isRecurring { askSpan = .save } else { commit(.save, future: false) }
    }

    // MARK: Verwijderen

    private var canDelete: Bool { existing != nil && original?.canModify == true }

    /// Herhalend: alleen deze of ook de volgende; met deelnemers: eerst bevestigen; anders meteen (⌘Z zet hem terug).
    private func requestDelete() {
        guard canDelete else { return }
        switch EventDeletion.question(for: event) {
        case .span: askSpan = .delete
        case .confirm: confirmDelete = true
        case .none: commit(.delete, future: false)
        }
    }

    // MARK: Gedaan

    /// De agenda "Gedaan" voor het vinkje; nil als die er niet is, de afspraak er al in staat of alleen te lezen is.
    private var doneTarget: AgendaCalendar? {
        guard canDelete, let existing, let done = service.doneCalendar(for: existing), done.id != existing.calendarID
        else { return nil }
        return done
    }

    /// Zonder agenda "Gedaan" (de klantversie) staat op de plek van het vinkje de link naar Google Agenda.
    private var googleLink: URL? {
        guard let existing, service.doneCalendar(for: existing) == nil else { return nil }
        return existing.googleLink
    }

    private func requestDone(_ target: AgendaCalendar) {
        // Deelnemers kunnen van hun agenda een afzegging krijgen: dan eerst vragen.
        if event.attendees.isEmpty { markDone(target) } else { confirmDone = target }
    }

    /// Naar de agenda "Gedaan", bij een herhaling alleen deze keer; wat je net wijzigde gaat mee.
    private func markDone(_ target: AgendaCalendar) {
        if isEditing, draft != original {
            draft?.calendarID = target.id
            commit(.save, future: false)
        } else {
            commit(.move(target), future: false)
        }
    }

    private func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handleKey(event) } ? nil : event
        }
    }

    private func removeKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Alleen in het venster van deze details en niet als er een vraag open staat:
    /// ⌘↩ bewaart en sluit (bij bewerken), ⌫ of ⌦ verwijdert (bij lezen, niet in een tekstveld). Esc sluit klantsuggesties,
    /// anders het venster: bij bewerken met iets ingevuld of gewijzigd bewaart hij eerst (zoals Bewaren).
    private func handleKey(_ event: NSEvent) -> Bool {
        guard askSpan == nil, !confirmDelete, confirmDone == nil, let window, event.window === window, window.attachedSheet == nil
        else { return false }
        let flags = event.modifierFlags.intersection([.shift, .option, .control, .command])
        if isEditing {
            if event.keyCode == 53, flags.isEmpty, let draft {
                if !titleMatches(draft.title).isEmpty {
                    settledTitle = draft.title
                } else if isUntouched(draft) {
                    onClose()
                } else {
                    save()
                }
                return true
            }
            guard event.keyCode == 36 || event.keyCode == 76, flags == .command else { return false }
            save()
            return true
        }
        if event.keyCode == 53, flags.isEmpty {
            onClose()
            return true
        }
        guard event.keyCode == 51 || event.keyCode == 117, flags.subtracting(.command).isEmpty, canDelete
        else { return false }
        if let text = window.firstResponder as? NSTextView, text.isEditable { return false }
        requestDelete()
        return true
    }

    // MARK: Lezen

    private var reader: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(event.title)
                            .font(ThemeStore.shared.look == .etiket ? .werkPoster(size: 32) : .werk(size: 20, weight: .semibold))
                            .foregroundStyle(ThingsColor.textPrimary)
                            .textSelection(.enabled)
                        HStack(spacing: 6) {
                            calendarLabel
                            if event.isRecurring {
                                Image(systemName: "repeat")
                                    .font(.werk(size: 10))
                                    .foregroundStyle(ThingsColor.textTertiary)
                            }
                        }
                    }
                    .padding(.trailing, 28)

                    if wide, let location = event.location {
                        // Breed: de gegevens links, de kaart rechts.
                        HStack(alignment: .top, spacing: 24) {
                            VStack(alignment: .leading, spacing: 16) { readerRows }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            EventLocationView(location: location, arrival: event.start)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        readerRows
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture(count: 2).onEnded { startEditing() })
            }
            readerFooter
        }
    }

    @ViewBuilder private var readerRows: some View {
        row("clock", whenText)
        if let location = event.location {
            row("mappin.and.ellipse", location)
            if !wide { EventLocationView(location: location, arrival: event.start) }
        }
        if let url = event.url {
            row("link", url.absoluteString) { NSWorkspace.shared.open(url) }
        }
        if let organizer = event.organizer { row("person.crop.circle", "Organisator: \(organizer)") }
        if !event.attendees.isEmpty {
            row("person.2", event.attendees.joined(separator: ", "))
        }
        if let notes = event.notes {
            Rectangle().fill(ThingsColor.separator).frame(height: 1)
            Text(notes)
                .thingsFont(.notes)
                .foregroundStyle(ThingsColor.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var readerFooter: some View {
        Rectangle().fill(ThingsColor.separator).frame(height: 1)
        HStack {
            if !Klantversie.aan {
                Button(action: addToTimesheet) {
                    Label("Toevoegen aan Tijd schrijven", systemImage: "clock.badge.checkmark")
                }
            }
            if let link = googleLink {
                Button { NSWorkspace.shared.open(link) } label: {
                    Label("Google Agenda", systemImage: "arrow.up.right.square")
                }
                .help("Openen in Google Agenda")
            }
            Spacer()
            if canDelete {
                Button(role: .destructive, action: requestDelete) {
                    Label("Verwijderen", systemImage: "trash")
                }
                .help("Verwijderen (⌫)")
            }
            if let original, original.canModify {
                Button(action: startEditing) {
                    Label("Bewerken", systemImage: "pencil")
                }
            }
        }
        // Zelfde inspringing als de inhoud erboven, zodat de knoppen in de lijn van de tekst staan.
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: Bewerken

    /// Een nieuwe afspraak begint zo; weghalen mag.
    private static let titlePrefix = Klantversie.aan ? "" : "GH: "

    private enum EditorField: Hashable { case title, location, notes }

    /// In de stijl van het zoekvenster: labels boven de velden, keuzes als knopjes. Tab loopt langs alles (ook de
    /// knopjes, Enter kiest), ⌘↩ bewaart, Esc sluit (en bewaart als er iets is ingevuld).
    private func editor(_ edit: Binding<EventEdit>) -> some View {
        let value = edit.wrappedValue
        return VStack(spacing: 0) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: short ? 10 : 14) {
                    if !short {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "calendar")
                            .font(.werk(size: 17, weight: .semibold))
                        Text(existing == nil ? "Nieuwe afspraak" : "Afspraak")
                            .font(ThemeStore.shared.look == .etiket ? .werkPoster(size: 30) : .werk(size: 22, weight: .bold))
                        if let name = service.writableCalendars.first(where: { $0.id == value.calendarID })?.title {
                            Text(name)
                                .font(.werk(size: 13))
                                .foregroundStyle(ThingsColor.textSecondary)
                        }
                    }
                    .foregroundStyle(ThingsColor.textPrimary)
                    .padding(.trailing, 28)
                    }

                    if wide {
                        HStack(alignment: .top, spacing: 24) {
                            VStack(alignment: .leading, spacing: short ? 10 : 14) { mainFields(edit) }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading, spacing: short ? 10 : 14) { sideFields(edit) }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                // Zonder kop staat de sluitknop rechtsboven over deze kolom.
                                .padding(.trailing, short ? 34 : 0)
                        }
                    } else {
                        mainFields(edit)
                        sideFields(edit)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, short ? 10 : 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: scrollTarget) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
            }
            .onChange(of: editorField) { _, field in
                switch field {
                case .title: scrollTarget = "titel"
                case .location: scrollTarget = "locatie"
                case .notes: scrollTarget = "notities"
                case nil: break
                }
            }
            }
            Rectangle().fill(ThingsColor.separator).frame(height: 1)
            VStack(alignment: .leading, spacing: 6) {
                if let errorText {
                    Text(errorText)
                        .thingsFont(.metadata)
                        .foregroundStyle(ThingsColor.deadline)
                }
                HStack(spacing: 10) {
                    if existing != nil {
                        Button(role: .destructive, action: requestDelete) {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ThingsColor.textSecondary)
                        .help("Verwijderen")
                        if !Klantversie.aan {
                            Button(action: addToTimesheet) {
                                Image(systemName: "clock.badge.checkmark")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(ThingsColor.textSecondary)
                            .help("Toevoegen aan Tijd schrijven")
                        }
                    }
                    if let doneTarget {
                        Button { requestDone(doneTarget) } label: {
                            Image(systemName: "checkmark.circle")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ThingsColor.textSecondary)
                        .help("Naar agenda \(doneTarget.title)")
                    }
                    if let link = googleLink {
                        Button { NSWorkspace.shared.open(link) } label: {
                            Image(systemName: "arrow.up.right.square")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ThingsColor.textSecondary)
                        .help("Openen in Google Agenda")
                    }
                    Spacer(minLength: 0)
                    // Geen Esc op Annuleren: Esc gaat via handleKey (bewaart als er iets is ingevuld).
                    if ThemeStore.shared.look == .glas {
                        GlassButton(size: .sm, action: onClose) { Text("Annuleren").font(.werk(size: 13, weight: .semibold)) }
                        GlassButton(material: .tinted(ThemeStore.shared.rgb(.accent)), size: .sm, foreground: ThingsColor.onAccent,
                                    action: save) {
                            HStack(spacing: 6) {
                                Text("Bewaren")
                                Text("⌘↩").opacity(0.75)
                            }
                            .font(.werk(size: 13, weight: .semibold))
                        }
                    } else {
                        Button("Annuleren", action: onClose)
                            .buttonStyle(EditorButtonStyle())
                        Button(action: save) {
                            HStack(spacing: 6) {
                                Text("Bewaren")
                                Text("⌘↩").textCase(nil)
                            }
                        }
                        .buttonStyle(EditorButtonStyle(primary: true))
                    }
                }
            }
            // Zelfde inspringing als de inhoud erboven, zodat de knoppen in de lijn van de tekst staan.
            .padding(.horizontal, 24)
            .padding(.vertical, short ? 8 : 12)
        }
    }

    /// Titel, locatie, tijd en herhalen: links in het brede venster.
    @ViewBuilder private func mainFields(_ edit: Binding<EventEdit>) -> some View {
        let value = edit.wrappedValue
        titleField(edit).id("titel")
        SheetField(label: "Locatie") {
            TextField("", text: edit.location)
                .sheetInput()
                .focused($editorField, equals: .location)
        }
        .id("locatie")
        if !wide, !mapLocation.isEmpty {
            EventLocationView(location: mapLocation, arrival: value.start, sideBySide: true)
        }
        dateFields(edit).id("tijd")
        if !wide { allDayChip(edit) }
        HStack(alignment: .top, spacing: 24) {
            chipRow("Herhalen", Self.options([.none, .daily, .weekly, .monthly], current: value.repeatOption),
                    selection: edit.repeatOption, title: Self.repeatTitle)
            chipRow("Herinnering", Self.options([.none, .min15, .hour1, .day1], current: value.alert),
                    selection: edit.alert, title: Self.alertTitle)
        }
    }

    private func allDayChip(_ edit: Binding<EventEdit>) -> some View {
        KeyChip(title: "Hele dag", isOn: edit.wrappedValue.isAllDay, checkbox: true,
                onFocus: { if $0 { scrollTarget = "heledag" } }) {
            edit.wrappedValue.isAllDay.toggle()
        }
        .id("heledag")
    }

    /// Kaart, agenda, notities en deelnemers: rechts in het brede venster.
    @ViewBuilder private func sideFields(_ edit: Binding<EventEdit>) -> some View {
        let value = edit.wrappedValue
        if wide, !mapLocation.isEmpty {
            EventLocationView(location: mapLocation, arrival: value.start)
        }
        if wide {
            chipRow("Agenda", service.writableCalendars.map(\.id), selection: edit.calendarID) { id in
                service.writableCalendars.first { $0.id == id }?.title ?? id
            }
            HStack(alignment: .bottom, spacing: 24) {
                chipRow("Toon als", Self.options([.busy, .free], current: value.availability),
                        selection: edit.availability) { $0 == .free ? "Vrij" : $0.title }
                    .fixedSize()
                allDayChip(edit).padding(.bottom, 6)
                Spacer(minLength: 0)
            }
        } else {
            HStack(alignment: .top, spacing: 24) {
                chipRow("Agenda", service.writableCalendars.map(\.id), selection: edit.calendarID) { id in
                    service.writableCalendars.first { $0.id == id }?.title ?? id
                }
                chipRow("Toon als", Self.options([.busy, .free], current: value.availability),
                        selection: edit.availability) { $0 == .free ? "Vrij" : $0.title }
            }
        }
        SheetField(label: "Notities") {
            TextEditor(text: edit.notes)
                .focused($editorField, equals: .notes)
                .font(.werk(size: 13))
                .scrollContentBackground(.hidden)
                .frame(minHeight: short ? 40 : 74)
                .sheetInput(height: nil)
        }
        .id("notities")
        if !event.attendees.isEmpty {
            SheetField(label: "Deelnemers") {
                Text(event.attendees.joined(separator: ", "))
                    .font(.werk(size: 13))
                    .foregroundStyle(ThingsColor.textSecondary)
            }
        }
    }

    // MARK: Titel met klanten

    /// Klanten bij het woord dat je nu typt (vanaf drie letters): "GH: naar kin" zoekt op "kin".
    private func titleMatches(_ title: String) -> [ClientRecord] {
        guard editorField == .title, title != settledTitle else { return [] }
        return ClientDirectory.shared.titleSuggestions(title)
    }

    private func titleField(_ edit: Binding<EventEdit>) -> some View {
        let matches = titleMatches(edit.wrappedValue.title)
        return SheetField(label: "Titel") {
            VStack(alignment: .leading, spacing: 4) {
                TextField("", text: edit.title)
                    .sheetInput()
                    .focused($editorField, equals: .title)
                    .onKeyPress(.downArrow) {
                        guard !matches.isEmpty else { return .ignored }
                        titleHighlight = min(titleHighlight + 1, matches.count - 1)
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        guard !matches.isEmpty else { return .ignored }
                        titleHighlight = max(titleHighlight - 1, 0)
                        return .handled
                    }
                    .onSubmit {
                        guard !matches.isEmpty else { return }
                        pick(matches[min(titleHighlight, matches.count - 1)], in: edit)
                    }
                if !matches.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(matches.enumerated()), id: \.element) { index, record in
                            suggestionRow(record, isOn: index == min(titleHighlight, matches.count - 1)) {
                                pick(record, in: edit)
                            }
                        }
                    }
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: MailModeMetrics.radius, style: .continuous)
                        .fill(ThingsColor.cardBackground))
                    .overlay(RoundedRectangle(cornerRadius: MailModeMetrics.radius, style: .continuous)
                        .strokeBorder(ThingsColor.textPrimary))
                }
            }
        }
        .onChange(of: edit.wrappedValue.title) { _, _ in titleHighlight = 0 }
    }

    private func suggestionRow(_ record: ClientRecord, isOn: Bool, action: @escaping () -> Void) -> some View {
        let etiket = ThemeStore.shared.look == .etiket
        let ink = isOn ? (etiket ? Etiket.ink : ThingsColor.onAccent) : ThingsColor.textPrimary
        return Button(action: action) {
            HStack(spacing: 8) {
                ClientLogo(name: record.name, size: 14)
                Text(record.name)
                    .font(.werk(size: 13, weight: isOn ? .semibold : .regular))
                    .foregroundStyle(ink)
                Spacer(minLength: 0)
                if !record.details.isEmpty {
                    Text(record.details.joined(separator: " · "))
                        .font(.werk(size: 11.5))
                        .foregroundStyle(ink.opacity(0.7))
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Rectangle().fill(isOn ? (etiket ? Etiket.lime : ThingsColor.accent) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Het woord dat je typte wordt de klantnaam; de cursor blijft erachter.
    private func pick(_ record: ClientRecord, in edit: Binding<EventEdit>) {
        let title = edit.wrappedValue.title
        guard let word = ClientDirectory.lastWord(title) else { return }
        let updated = String(title[..<word.startIndex]) + record.name
        edit.wrappedValue.title = updated
        settledTitle = updated
        titleHighlight = 0
    }

    /// De cursor in de titel, achter "GH: " (niet alles geselecteerd, zodat typen het niet vervangt).
    private func focusTitleAtEnd() async {
        for delay in [40, 120, 300] {
            try? await Task.sleep(for: .milliseconds(delay))
            if editorField != .title { editorField = .title }
        }
        if let text = window?.firstResponder as? NSTextView { text.moveToEndOfDocument(nil) }
    }

    // MARK: Datum en tijd

    /// Datum, begin en einde apart. Een andere datum neemt begin en einde mee; een ander begin schuift het einde
    /// mee (de duur blijft).
    private func dateFields(_ edit: Binding<EventEdit>) -> some View {
        let value = edit.wrappedValue
        let calendar = Calendar.current
        let day = Binding<Date>(get: { edit.wrappedValue.start }, set: { new in
            let old = edit.wrappedValue.start
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: old),
                                               to: calendar.startOfDay(for: new)).day ?? 0
            guard days != 0 else { return }
            var next = edit.wrappedValue
            next.start = calendar.date(byAdding: .day, value: days, to: old) ?? new
            next.end = calendar.date(byAdding: .day, value: days, to: next.end) ?? next.end
            edit.wrappedValue = next
        })
        let start = Binding<Date>(get: { edit.wrappedValue.start }, set: { new in
            let shift = new.timeIntervalSince(edit.wrappedValue.start)
            // In één keer schrijven: na een losse schrijfactie leest de binding nog de oude waarde, en dan zette het
            // einde het oude begin terug.
            var next = edit.wrappedValue
            next.start = new
            next.end = next.end.addingTimeInterval(shift)
            edit.wrappedValue = next
        })
        let end = Binding<Date>(get: { edit.wrappedValue.end }, set: { new in
            edit.wrappedValue.end = max(new, edit.wrappedValue.start.addingTimeInterval(15 * 60))
        })
        return HStack(alignment: .top, spacing: 14) {
            SheetField(label: "Datum") {
                ReelBox(focused: pickerFocused("datum")) { dayReel(day, name: "datum") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if value.isAllDay {
                SheetField(label: "Einde") {
                    ReelBox(focused: pickerFocused("einde")) { dayReel(edit.end, name: "einde") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                SheetField(label: "Begin") {
                    ReelBox(focused: pickerFocused("begin")) {
                        timeReels(start, name: "begin", focusOnAppear: existing != nil)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Einde")
                            .font(.werk(size: 12, weight: .semibold))
                            .foregroundStyle(Color.fieldLabel)
                        Spacer(minLength: 4)
                        Text(Self.durationText(value.end.timeIntervalSince(value.start)))
                            .font(.werk(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(ThingsColor.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    ReelBox(focused: pickerFocused("einde")) { timeReels(end, name: "einde") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func pickerFocused(_ name: String) -> Bool { pickerFocus.contains { $0.hasPrefix(name) } }

    /// Een rol met dagen ("wo 9 dec", met het jaar als dat niet dit jaar is), van ruim een jaar terug tot twee jaar
    /// vooruit (en altijd de dagen rond de afspraak).
    private func dayReel(_ date: Binding<Date>, name: String) -> some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let offset = { (d: Date) in calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: d)).day ?? 0 }
        let around = [original?.start, original?.end, date.wrappedValue].compactMap { $0 }.map(offset)
        let range = min(-370, (around.min() ?? 0) - 30)...max(730, (around.max() ?? 0) + 30)
        let selection = Binding<Int>(get: { offset(date.wrappedValue) }, set: { new in
            let old = date.wrappedValue
            date.wrappedValue = calendar.date(byAdding: .day, value: new - offset(old), to: old) ?? old
        })
        return Reel(Array(range), selection: selection, onFocus: noteFocus(name)) { n in
            Self.dayLabel(calendar.date(byAdding: .day, value: n, to: today) ?? today)
        }
    }

    private static let dayFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = "EEEEEE d MMM"
        return formatter
    }()

    private static func dayLabel(_ date: Date) -> String {
        let text = dayFormat.string(from: date).replacingOccurrences(of: ".", with: "")
        let year = Calendar.current.component(.year, from: date)
        return year == Calendar.current.component(.year, from: Date()) ? text : "\(text) \(year)"
    }

    /// Uren en minuten als twee rollen; minuten per 5, plus de minuut van de afspraak als die daar niet in past.
    @ViewBuilder private func timeReels(_ date: Binding<Date>, name: String, focusOnAppear: Bool = false) -> some View {
        let calendar = Calendar.current
        let minute = { (d: Date) in calendar.component(.minute, from: d) }
        let odd = [original?.start, original?.end, date.wrappedValue].compactMap { $0 }.map(minute)
        let minutes = Set(Array(stride(from: 0, to: 60, by: 5)) + odd).sorted()
        let set = { (h: Int, m: Int) in
            if let new = calendar.date(bySettingHour: h, minute: m, second: 0, of: date.wrappedValue) { date.wrappedValue = new }
        }
        let hour = Binding<Int>(get: { calendar.component(.hour, from: date.wrappedValue) },
                                set: { set($0, minute(date.wrappedValue)) })
        let minuteBinding = Binding<Int>(get: { minute(date.wrappedValue) },
                                         set: { set(calendar.component(.hour, from: date.wrappedValue), $0) })
        Reel(Array(0..<24), selection: hour, focusOnAppear: focusOnAppear, onFocus: noteFocus(name + ".u")) {
            String(format: "%02d", $0)
        }
        ReelStyle.text(":")
        Reel(minutes, selection: minuteBinding, onFocus: noteFocus(name + ".m")) { String(format: "%02d", $0) }
    }

    /// "45 min", "1 uur", "1u30" (kort: het staat naast "Einde" boven een smalle kolom).
    private static func durationText(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) uur" : String(format: "%du%02d", minutes / 60, minutes % 60)
    }

    private func noteFocus(_ name: String) -> (Bool) -> Void {
        { focused in
            if focused {
                // Anders denkt SwiftUI dat Locatie nog de focus heeft en tabt het na een wijziging niet verder.
                editorField = nil
                pickerFocus.insert(name)
                scrollTarget = "tijd"
            } else {
                pickerFocus.remove(name)
            }
        }
    }

    /// Naar een andere dag (en de cursor in datum of tijd): die dag klapt naast de editor open. Verder tabben klapt
    /// hem weer weg.
    private func updatePreview() {
        let store = EventDetailStore.shared
        var next: EventDetailStore.DayPreview?
        if isEditing, let draft, let original, !pickerFocus.isEmpty,
           !Calendar.current.isDate(draft.start, inSameDayAs: original.start) {
            next = EventDetailStore.DayPreview(start: draft.start, end: draft.end, title: draft.title,
                                               excludeID: existing?.id)
        }
        guard store.preview != next else { return }
        if (store.preview == nil) != (next == nil) {
            withAnimation(.easeOut(duration: 0.18)) { store.preview = next }
        } else {
            store.preview = next
        }
    }

    // MARK: Knopjes

    private func chipRow<Option: Hashable>(_ label: String, _ options: [Option], selection: Binding<Option>,
                                           title: @escaping (Option) -> String) -> some View {
        SheetField(label: label) {
            WrapStack(spacing: 6) {
                ForEach(options, id: \.self) { option in
                    KeyChip(title: title(option), isOn: selection.wrappedValue == option,
                            onFocus: { if $0 { scrollTarget = label } }) {
                        selection.wrappedValue = option
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(label)
    }

    /// De vaste keuzes, plus de huidige als die er niet bij staat (zoals Elke 2 weken).
    private static func options<Option: Equatable>(_ base: [Option], current: Option) -> [Option] {
        base.contains(current) ? base : base + [current]
    }

    private static func repeatTitle(_ option: EventRepeat) -> String {
        switch option {
        case .none: "Nooit"
        case .daily: "Dag"
        case .weekly: "Week"
        case .monthly: "Maand"
        default: option.title
        }
    }

    private static func alertTitle(_ option: EventAlert) -> String {
        switch option {
        case .none: "Geen"
        case .min15: "15 min"
        case .hour1: "1 uur"
        case .day1: "1 dag"
        default: option.title
        }
    }

    private static func verb(_ action: SpanAction) -> String {
        switch action {
        case .save: "opslaan"
        case .delete: "verwijderen"
        case .move: "verplaatsen"
        }
    }

    // MARK: Agenda wisselen

    /// De agenda van de afspraak; aanklikken geeft een menu met de andere agenda's waarin je mag schrijven.
    @ViewBuilder private var calendarLabel: some View {
        let label = HStack(spacing: 6) {
            Circle().fill(event.color).frame(width: 9, height: 9)
            Text(CalendarNames.name(for: event.calendarID) ?? event.calendarTitle)
                .thingsFont(.metadata)
                .foregroundStyle(ThingsColor.textSecondary)
        }
        let targets = service.writableCalendars.filter { $0.id != event.calendarID }
        if existing != nil, original?.canModify == true, !targets.isEmpty {
            Menu {
                ForEach(targets) { target in
                    Button {
                        if event.isRecurring { askSpan = .move(target) } else { commit(.move(target), future: false) }
                    } label: {
                        Label { Text(target.title) } icon: { Image(nsImage: Self.dot(target.color)) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    label
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.werk(size: 8, weight: .semibold))
                        .foregroundStyle(ThingsColor.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Andere agenda kiezen")
        } else {
            label
        }
    }

    /// Gekleurd rondje voor een menu-item (SF Symbols worden in een menu eenkleurig getekend).
    private static func dot(_ color: Color) -> NSImage {
        let image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            NSColor(color).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    private func commit(_ action: SpanAction?, future: Bool) {
        if case .move(let target) = action, let existing {
            do {
                try service.moveEvent(existing, toCalendarID: target.id, thisAndFuture: future)
                appState.showToast("Verplaatst naar \(target.title)")
                onClose()   // EventKit kan de afspraak bij een andere agenda een nieuw id geven
            } catch {
                errorText = error.localizedDescription
                appState.showToast("Verplaatsen mislukt: \(error.localizedDescription)", seconds: 5)
            }
            return
        }
        if action == .delete, let existing {
            // Uit de details (lezen of bewerken); er hoeft niets bewaard te zijn.
            if EventDeletion.delete(existing, thisAndFuture: future, appState: appState) { onClose() }
            return
        }
        guard let action, let draft, let original else { return }
        do {
            switch action {
            case .save:
                if let existing {
                    try service.saveEvent(existing, edit: draft, original: original, thisAndFuture: future)
                } else {
                    try service.createEvent(edit: draft)
                }
            case .delete, .move:
                return
            }
            appState.showToast("Afspraak opgeslagen")
            // Glas: een nieuwe afspraak landt op zijn plek in de agenda.
            if existing == nil {
                let color = service.calendars.first { $0.id == draft.calendarID }?.color ?? ThingsColor.running
                // De landing laat Plof horen als de afspraak neerkomt; zonder landing meteen.
                if !SendFlight.land(from: flightSource.view, title: draft.title, start: draft.start, end: draft.end,
                                    color: color, cornerRadius: 12) {
                    MailSounds.play(MailSounds.added)
                }
            }
            onClose()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private var whenText: String {
        let calendar = Calendar.current
        if event.isAllDay {
            // Het einde van een hele dag is 23:59:59 of de start van de dag erna.
            let last = event.end.addingTimeInterval(-1)
            let first = event.start.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "nl_NL")))
            if calendar.isDate(last, inSameDayAs: event.start) { return "\(first), hele dag" }
            let end = last.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "nl_NL")))
            return "\(first) t/m \(end)"
        }
        let day = event.start.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "nl_NL")))
        if calendar.isDate(event.start, inSameDayAs: event.end) {
            return "\(day), \(DutchDate.range(event.start, event.end))"
        }
        let endDay = event.end.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "nl_NL")))
        return "\(day) \(DutchDate.time(event.start)) – \(endDay) \(DutchDate.time(event.end))"
    }

    @ViewBuilder private func row(_ symbol: String, _ text: String, action: (() -> Void)? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(.werk(size: 13))
                .foregroundStyle(ThingsColor.textTertiary)
                .frame(width: 18)
            if let action {
                Button(action: action) {
                    Text(text).foregroundStyle(ThingsColor.accent).lineLimit(2)
                }
                .buttonStyle(.plain)
            } else {
                Text(text)
                    .foregroundStyle(ThingsColor.textPrimary)
                    .textSelection(.enabled)
            }
        }
        .thingsFont(.notes)
    }
}

/// Meldt een muisklik in hetzelfde venster maar buiten deze view (menu's en kalenderpopovers zijn eigen vensters
/// en tellen dus niet mee).
struct OutsideClickCatcher: NSViewRepresentable {
    let onOutsideClick: () -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onOutsideClick = onOutsideClick
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.onOutsideClick = onOutsideClick
    }

    static func dismantleNSView(_ view: CatcherView, coordinator: ()) {
        view.stopMonitoring()
    }

    final class CatcherView: NSView {
        var onOutsideClick: (() -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }
                let point = self.convert(event.locationInWindow, from: nil)
                if !self.bounds.contains(point) {
                    DispatchQueue.main.async { self.onOutsideClick?() }
                }
                return event
            }
        }

        func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
