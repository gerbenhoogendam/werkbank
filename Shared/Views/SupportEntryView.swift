import SwiftData
import SwiftUI
import WerkbankCore

/// Snelle support-invoer: klant, case, uitgevoerd en duur (zoals de regel in het boekhoudpakket komt). Wordt gebruikt in de snelle invoer (macOS),
/// het "+"-popover van Tijd schrijven en het invoerblad op iOS.
struct SupportEntryView: View {
    /// Snelle invoer (⌥⌘T): meteen in het klantveld beginnen.
    var autofocusClient = false
    /// Ingesproken (macOS `Dictation`, iPhone `TimeEntrySheet`): de velden staan al ingevuld. Wat je niet aanpast,
    /// krijgt in Tijd schrijven een microfoon.
    var dictation: DictatedTimeEntry? = nil
    /// Welke velden van `dictation` echt ingesproken zijn (iPhone: de rest is getypt); nil: alle ingevulde.
    var spokenFields: Set<DictatedField>? = nil
    /// iPhone, Glas: wat er bij het inspreken misging, boven de velden.
    var notice: String? = nil
    /// iPhone, Glas: de microfoon onderin, met wat er al getypt is; nil is geen microfoon.
    var onVoice: ((DictatedTimeEntry) -> Void)? = nil
    var onFinished: () -> Void = {}

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    @State private var client = ""
    @State private var caseTitle = ""
    @State private var performed = ""
    @State private var customMinutes = ""
    @State private var quickMinutes = 15
    @State private var caseError = false
    @State private var performedError = false
    @FocusState private var minutesFocused: Bool

    private static let quickChoices = [15, 30, 45, 60, 75, 90, 105, 120, 150]

    /// "45m", vanaf een uur in uren: "1h", "1.25h", "2.5h".
    private static func chipLabel(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes)m" : String(format: "%gh", Double(minutes) / 60)
    }

    /// Eigen invoer heeft voorrang op de snelkeuzes.
    private var minutes: Int {
        if let custom = Int(customMinutes), custom > 0 { return custom }
        return quickMinutes
    }
    private var usesCustom: Bool { (Int(customMinutes) ?? 0) > 0 }

    var body: some View {
        content
            .onAppear {
                guard let dictation else { return }
                client = dictation.client
                caseTitle = dictation.caseTitle
                performed = dictation.performed
                if let minutes = dictation.minutes, minutes > 0 { customMinutes = String(min(minutes, 999)) }
            }
            .onChange(of: customMinutes) { _, new in
                let digits = String(new.filter { $0.isASCII && $0.isNumber }.prefix(3))
                if digits != new { customMinutes = digits }
            }
            .onChange(of: caseTitle) { _, new in
                if caseError && !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { caseError = false }
            }
            .onChange(of: performed) { _, new in
                if performedError && TimerService.validDescription(new) { performedError = false }
            }
    }

    @ViewBuilder private var content: some View {
        #if os(iOS)
        phoneForm
        #else
        form
        #endif
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                label("Klant")
                ClientField(text: $client, autofocus: autofocusClient)
            }

            VStack(alignment: .leading, spacing: 4) {
                label("Case")
                TextField("", text: $caseTitle)
                    .entryField(error: caseError)
                if caseError {
                    Text("Vul een case in.")
                        .thingsFont(.metadata)
                        .foregroundStyle(ThingsColor.error)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                label("Uitgevoerd")
                TextField("", text: $performed, axis: .vertical)
                    .lineLimit(EntryField.performedLines)
                    #if os(macOS)
                    // Enter maakt een nieuwe regel, ook die van het cijferblok; loggen is ⌘↩. Het tekstvak verwerkt de toets
                    // zelf, even niet als invoerveld: zo blijft een half getypt accent of gedicteerde tekst staan.
                    .onKeyPress(keys: [.return, "\u{3}"]) { _ in
                        guard let event = NSApp.currentEvent,
                              let editor = event.window?.firstResponder as? NSTextView else { return .ignored }
                        editor.isFieldEditor = false
                        defer { editor.isFieldEditor = true }
                        editor.interpretKeyEvents([event])
                        return .handled
                    }
                    #endif
                    .entryField(multiline: true, error: performedError)
                if performedError {
                    Text("Vul in wat er is uitgevoerd (minimaal 3 tekens).")
                        .thingsFont(.metadata)
                        .foregroundStyle(ThingsColor.error)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                label("Duur")
                // Past alles op één regel, dan zo; anders het eigen veld boven de snelkeuzes.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        customMinutesField
                        quickChoiceChips(Self.quickChoices)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        customMinutesField
                        HStack(spacing: 6) { quickChoiceChips(Self.quickChoices) }
                    }
                    // Smal (iPhone): de snelkeuzes over twee regels.
                    VStack(alignment: .leading, spacing: 6) {
                        customMinutesField
                        HStack(spacing: 6) { quickChoiceChips(Array(Self.quickChoices.prefix(5))) }
                        HStack(spacing: 6) { quickChoiceChips(Array(Self.quickChoices.dropFirst(5))) }
                    }
                }
            }

            if ThemeStore.shared.look == .glas {
                // Glas: helder glas en oranje getint glas; ⌘↩ via een onzichtbare knop.
                HStack {
                    GlassButton(material: .clear(tint: 0.6), size: .sm) { submit(startTimer: true) } label: {
                        Text("Start timer")
                    }
                    Spacer()
                    GlassButton(material: .tinted(ThemeStore.shared.rgb(.accent)), size: .sm, foreground: ThingsColor.onAccent) {
                        submit(startTimer: false)
                    } label: {
                        Text("Log \(minutes) min").monospacedDigit()
                    }
                    .background {
                        Button("") { submit(startTimer: false) }
                            .keyboardShortcut(.return, modifiers: .command)
                            .opacity(0)
                            .accessibilityHidden(true)
                    }
                }
                .glassSurface(ThemeStore.shared.rgb(.surface))
            } else {
            HStack {
                Button("Start timer") { submit(startTimer: true) }
                    .werkBordered()
                Spacer()
                Button("Log \(minutes) min") { submit(startTimer: false) }
                    .werkProminent()
                    .keyboardShortcut(.return, modifiers: .command)
                    .help("Loggen (⌘↩)")
            }
            }
        }
        .padding(2)
    }

    /// Eigen aantal minuten: alleen cijfers, max. 3. Krijgt een eigen focusmarkering in plaats van de systeemring.
    private var customMinutesField: some View {
        HStack(spacing: 4) {
            TextField("", text: $customMinutes)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .frame(width: 38)
                .monospacedDigit()
                .focused($minutesFocused)
                .focusEffectDisabled()
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            Text("min")
                .thingsFont(.metadata)
                .foregroundStyle(ThingsColor.textSecondary)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(chipBackground(selected: usesCustom || minutesFocused))
        .fixedSize()
        .accessibilityLabel("Eigen aantal minuten")
    }

    @ViewBuilder private func quickChoiceChips(_ values: [Int]) -> some View {
        ForEach(values, id: \.self) { value in
            Button(Self.chipLabel(value)) { customMinutes = ""; quickMinutes = value }
                .buttonStyle(.plain)
                .thingsFont(.tag)
                .foregroundStyle(!usesCustom && quickMinutes == value ? Color.white : ThingsColor.textPrimary)
                .padding(.horizontal, ThemeStore.shared.look == .glas ? 11 : 8)
                .padding(.vertical, 5)
                .background(chipBackground(selected: !usesCustom && quickMinutes == value, filled: true))
                .fixedSize()
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.werk(size: 12, weight: .semibold))
            .foregroundStyle(Color.fieldLabel)
    }

    @ViewBuilder private func chipBackground(selected: Bool, filled: Bool = false) -> some View {
        if ThemeStore.shared.look == .glas {
            // Glas: capsules van wit glas, gekozen vol in het accent (nooit smaller dan rond: de tekst is breder).
            Capsule(style: .continuous)
                .fill(selected && filled ? ThingsColor.accent : ThingsColor.cardBackground)
                .overlay(Capsule(style: .continuous).strokeBorder(selected && !filled ? ThingsColor.accent : Color.primary.opacity(0.08),
                                                                  lineWidth: selected && !filled ? 1.5 : 1))
                .shadow(color: .black.opacity(0.06), radius: 3, y: 1.5)
        } else {
            plainChipBackground(selected: selected, filled: filled)
        }
    }

    private func plainChipBackground(selected: Bool, filled: Bool) -> some View {
        RoundedRectangle(cornerRadius: ThingsMetrics.tagRadius + 2, style: .continuous)
            .fill(selected ? (filled ? ThingsColor.accent : ThingsColor.selection) : ThingsColor.tagBackground)
            .overlay(
                RoundedRectangle(cornerRadius: ThingsMetrics.tagRadius + 2, style: .continuous)
                    .strokeBorder(selected && !filled ? ThingsColor.accent : .clear, lineWidth: 1.5)
            )
    }

    /// Case is altijd nodig. Uitgevoerd alleen bij direct loggen; bij een timer vul je het bij het stoppen aan.
    private func submit(startTimer: Bool) {
        let title = caseTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let done = performed.trimmingCharacters(in: .whitespacesAndNewlines)
        caseError = title.isEmpty
        performedError = !startTimer && !TimerService.validDescription(done)
        guard !caseError, !performedError else { return }
        let entry: TimeEntry
        if startTimer {
            // Zelf ingetikte minuten staan er al op; een snelkeuze (standaard 15m) telt bij een timer niet mee.
            entry = TimerService.startSupport(client: client, caseTitle: title, performed: done,
                                              alreadyMinutes: usesCustom ? minutes : 0, in: context)
            appState.announce("Timer gestart: \(title)")
        } else {
            entry = TimerService.logSupport(client: client, caseTitle: title, performed: done, minutes: minutes,
                                            in: context)
            appState.announce("\(minutes) min gelogd: \(title)")
        }
        let dictated = dictatedFields(client: client, caseTitle: title, performed: done)
        if !dictated.isEmpty {
            entry.dictatedFields = dictated
            TimerService.save(context)
        }
        client = ""
        caseTitle = ""
        performed = ""
        customMinutes = ""
        quickMinutes = 15
        caseError = false
        performedError = false
        onFinished()
    }
}

#if os(iOS)
// MARK: - iPhone (Etiket-stijl, `Ph`)

extension SupportEntryView {
    @ViewBuilder var phoneForm: some View {
        if Ph.isGlas { glasSheet } else { phoneFields }
    }

    /// Glas: het hele blad, zo hoog als de velden. De gekozen duur staat onder de titel; onderin rond het kruisje,
    /// inspreken, de timer starten en de ene blauwe handeling: loggen.
    private var glasSheet: some View {
        VStack(spacing: 0) {
            PhSheetTitle(title: "Tijd schrijven", detail: Billing.formatHM(TimeInterval(minutes * 60)))
            PhSheetBody {
                VStack(alignment: .leading, spacing: 16) {
                    if let notice { phoneError(notice) }
                    phoneFields
                }
                .padding(.horizontal, PhSize.pad)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            PhSheetBar(closeLabel: "Sluit", actionIcon: "checkmark", actionLabel: "Log \(minutes) min",
                       close: onFinished, action: { submit(startTimer: false) }) {
                if let onVoice {
                    Button {
                        onVoice(DictatedTimeEntry(client: client, caseTitle: caseTitle, performed: performed,
                                                  minutes: minutes == 15 ? nil : minutes))
                    } label: { Image(systemName: "mic.fill") }
                        .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                        .accessibilityLabel("Inspreken")
                }
                Button { submit(startTimer: true) } label: { Image(systemName: "play.fill") }
                    .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                    .accessibilityLabel("Start timer")
            }
        }
    }

    /// Klant, case, uitgevoerd en duur; buiten Glas met de knoppen eronder.
    private var phoneFields: some View {
        VStack(alignment: .leading, spacing: 16) {
            phoneLabeled("Klant") { PhClientField(text: $client, autofocus: autofocusClient) }
            phoneLabeled("Case") {
                TextField("", text: $caseTitle)
                    .font(Ph.text(Ph.isGlas ? 17 : 15))
                    .foregroundStyle(Ph.ink)
                    .padding(.horizontal, Ph.isGlas ? 20 : 12)
                    .frame(minHeight: Ph.isGlas ? 56 : 46)
                    .phCard(border: caseError ? Ph.danger : Ph.edge)
                if caseError { phoneError("Vul een case in.") }
            }
            phoneLabeled("Uitgevoerd") {
                TextField("", text: $performed, axis: .vertical)
                    .font(Ph.text(15))
                    .foregroundStyle(Ph.ink)
                    .lineLimit(EntryField.performedLines)
                    .padding(.horizontal, Ph.isGlas ? 20 : 12)
                    .padding(.vertical, Ph.isGlas ? 16 : 12)
                    .frame(minHeight: 46, alignment: .topLeading)
                    .phCard(border: performedError ? Ph.danger : Ph.edge)
                if performedError { phoneError("Vul in wat er is uitgevoerd (minimaal 3 tekens).") }
            }
            phoneLabeled("Duur") {
                PhFlow(spacing: 6) {
                    phoneMinutesField
                    ForEach(Self.quickChoices, id: \.self) { value in
                        PhChip(title: Self.chipLabel(value), isOn: !usesCustom && quickMinutes == value) {
                            customMinutes = ""
                            quickMinutes = value
                        }
                    }
                }
            }
            if !Ph.isGlas {
                HStack(spacing: 8) {
                    Button { submit(startTimer: true) } label: {
                        Label(Ph.caps("START TIMER"), systemImage: "play.fill")
                    }
                    .buttonStyle(PhSecondaryStyle(height: 52))
                    Button(Ph.caps("LOG \(minutes) MIN")) { submit(startTimer: false) }
                        .buttonStyle(PhPrimaryStyle())
                }
                .padding(.top, 4)
            }
        }
        .tint(Ph.isGlas ? Ph.lime : Ph.ink)
    }

    private func phoneLabeled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PhCaps(text: label, size: 11)
            content()
        }
    }

    private func phoneError(_ text: String) -> some View {
        Text(text).font(Ph.text(12.5)).foregroundStyle(Ph.danger)
    }

    /// Eigen aantal minuten, in een putje; limoen omrand zolang het telt.
    private var phoneMinutesField: some View {
        HStack(spacing: 4) {
            TextField("", text: $customMinutes)
                .font(Ph.text(15, .semibold))
                .foregroundStyle(Ph.ink)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .keyboardType(.numberPad)
                .focused($minutesFocused)
                .frame(width: 38)
            PhCaps(text: "min", size: 10)
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .phWell()
        // Glas: een capsule zoals de keuzes ernaast, oranje omrand als hij telt.
        .overlay(PhRect(radius: 99).strokeBorder(usesCustom || minutesFocused ? (Ph.isGlas ? Ph.lime : Ph.bar) : Ph.line,
                                                  lineWidth: usesCustom || minutesFocused ? 2 : 1))
        .clipShape(PhRect(radius: 99))
        .accessibilityLabel("Eigen aantal minuten")
    }
}
#endif

extension SupportEntryView {
    /// Velden die nog precies zo zijn als ingesproken.
    private func dictatedFields(client: String, caseTitle: String, performed: String) -> Set<DictatedField> {
        guard let dictation else { return [] }
        let trimmed = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        var fields: Set<DictatedField> = []
        if !dictation.client.isEmpty, trimmed(client) == trimmed(dictation.client) { fields.insert(.client) }
        if !dictation.caseTitle.isEmpty, caseTitle == trimmed(dictation.caseTitle) { fields.insert(.caseTitle) }
        if !dictation.performed.isEmpty, performed == trimmed(dictation.performed) { fields.insert(.performed) }
        return spokenFields.map { fields.intersection($0) } ?? fields
    }
}

/// Invoervelden van de snelle invoer: op de Mac het gewone kader, op iOS ruim en groot (duim, één hand).
enum EntryField {
    #if os(iOS)
    static let performedLines = 3...8
    #else
    static let performedLines = 2...12
    #endif

    /// Glas: een wit vlak met een rand van 8 %, zoals de velden van het kaart- en afspraakvenster. Eén regel heeft ronde
    /// einden; een vak met meer regels gewone afgeronde hoeken, zodat de tekst er bij elke hoogte binnen blijft.
    @ViewBuilder static func glasBox(multiline: Bool, error: Bool) -> some View {
        if multiline {
            box(RoundedRectangle(cornerRadius: 14, style: .continuous), error: error)
        } else {
            box(Capsule(style: .continuous), error: error)
        }
    }

    private static func box(_ shape: some InsettableShape, error: Bool) -> some View {
        shape.fill(ThingsColor.cardBackground)
            .overlay(shape.strokeBorder(error ? ThingsColor.error : Color.primary.opacity(0.08), lineWidth: error ? 1.5 : 1))
    }
}

extension View {
    /// `multiline`: het veld groeit mee met zijn tekst (`axis: .vertical`).
    @ViewBuilder func entryField(multiline: Bool = false, error: Bool = false) -> some View {
        #if os(iOS)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        self.textFieldStyle(.plain)
            .font(.werk(size: 17))
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(shape.fill(ThingsColor.backgroundSidebar))
            .overlay(shape.strokeBorder(error ? ThingsColor.error : .clear, lineWidth: 1.5))
        #else
        if ThemeStore.shared.look == .glas {
            self.textFieldStyle(.plain)
                .font(.werk(size: 13))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(EntryField.glasBox(multiline: multiline, error: error))
        } else {
            self.textFieldStyle(.roundedBorder)
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(error ? ThingsColor.error : .clear, lineWidth: 1.5))
        }
        #endif
    }
}

extension Color {
    /// Labels van invoervelden (Klant, Case, Uitgevoerd, …): uit het thema; in Standaard helder blauw #1A8CFF.
    static var fieldLabel: Color { ThemeStore.shared.color(.fieldLabel) }
}
