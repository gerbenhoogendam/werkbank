import SwiftUI
import WerkbankCore

/// "Werkzaamheden omschrijven": verplichte stopsheet met eindtijdcontrole.
/// De timer staat bevroren zolang de sheet open is; annuleren laat de regel gepauzeerd.
struct StopSheet: View {
    let entry: TimeEntry
    let defaultEnd: Date

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    @State private var startText = ""
    @State private var endText = ""
    /// Glas op de iPhone: welk wiel (Van of Tot) open staat.
    @State private var openReel: String?
    /// Zelf gekozen te factureren tijd ("0,75"); zolang `billedChosen` uit staat volgt hij de gewerkte tijd.
    @State private var billedText = ""
    @State private var billedChosen = false
    @FocusState private var billedFocused: Bool
    @State private var confirmDelete = false
    @State private var workDescription = ""
    @State private var caseTitle = ""
    @State private var clientName = ""
    @State private var descriptionError = false
    @State private var shakes: CGFloat = 0
    @FocusState private var descriptionFocused: Bool

    private var lastStart: Date { entry.lastStart ?? entry.firstStart ?? defaultEnd }
    private var endIsCustomised: Bool { endText != DutchDate.time(defaultEnd) }

    /// Ingevoerde tijd → datum. Ongeldige invoer telt als "niet aangepast".
    private var parsedEnd: Date? {
        guard let (h, m) = Self.parse(endText) else { return nil }
        return EndTimeCorrection.date(hour: h, minute: m, near: defaultEnd, notBefore: lastStart)
    }

    private var evaluation: EndTimeEvaluation {
        EndTimeCorrection.evaluate(lastStart: lastStart, defaultEnd: defaultEnd,
                                   requestedEnd: parsedEnd ?? defaultEnd,
                                   warningThresholdMinutes: AppSettings.longRunMinutes)
    }

    private var isInvalidText: Bool { parsedEnd == nil && !endText.isEmpty }
    private var showsRange: Bool { evaluation.isOutOfRange || isInvalidText }

    private var firstStart: Date { entry.firstStart ?? lastStart }
    private var startIsCustomised: Bool { startText != DutchDate.time(firstStart) }

    /// Begintijd op de dag van de eerste start. Ongeldige invoer telt als "niet aangepast".
    private var parsedStart: Date? {
        guard let (h, m) = Self.parse(startText) else { return nil }
        return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: firstStart)
    }

    private var startEvaluation: StartTimeEvaluation {
        StartTimeCorrection.evaluate(firstStart: firstStart, requestedStart: parsedStart ?? firstStart,
                                     end: evaluation.end,
                                     measuredSeconds: entry.accumulated - evaluation.subtractedSeconds)
    }

    private var isInvalidStartText: Bool { parsedStart == nil && !startText.isEmpty }
    private var showsStartRange: Bool { startEvaluation.isOutOfRange || isInvalidStartText }

    /// Werkelijk gewerkt: gemeten tijd na begin- en eindtijdcorrectie.
    private var worked: TimeInterval {
        max(0, entry.accumulated - evaluation.subtractedSeconds + startEvaluation.adjustmentSeconds)
    }
    /// Eén stap in de te factureren tijd: de afrondingseenheid (bijv. 0,25 u).
    private var unitHours: Double { Double(max(1, AppSettings.roundingMinutes)) / 60 }
    /// Automatisch: de gewerkte tijd, naar boven afgerond op de eenheid.
    private var autoBilled: Double {
        Billing.billedHours(seconds: worked, unitMinutes: AppSettings.roundingMinutes)
    }
    /// "0,75", "1", "1.5" → uren.
    private var typedBilled: Double? {
        Double(billedText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")).map { max(0, $0) }
    }
    private var billed: Double {
        guard billedChosen, let typed = typedBilled else { return autoBilled }
        return Billing.billedHours(seconds: typed * 3600, unitMinutes: AppSettings.roundingMinutes)
    }
    /// Verschil tussen gewerkt en te factureren; negatief als er meer gefactureerd wordt dan er gemeten is.
    private var correction: TimeInterval { billedChosen ? worked - billed * 3600 : 0 }

    var body: some View {
        content
            .onAppear {
                startText = DutchDate.time(firstStart)
                endText = DutchDate.time(defaultEnd)
                caseTitle = entry.title
                // Al ingevuld bij het starten (snelle invoer): meenemen.
                if workDescription.isEmpty { workDescription = entry.workDescription }
                clientName = entry.client == TimerService.noClient ? "" : entry.client
                descriptionFocused = true
            }
            .confirmationDialog("Tijdregel verwijderen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Verwijder tijdregel", role: .destructive) { discard() }
                Button("Annuleer", role: .cancel) {}
            } message: {
                Text("De gemeten tijd van \"\(entry.title)\" wordt niet bewaard.")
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
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Werkzaamheden omschrijven")
                    .thingsFont(.listTitle)
                    .foregroundStyle(ThingsColor.textPrimary)
            }

            bookingFields

            endTimeSection
            billingSection
            descriptionSection

            Text(summaryText)
                .thingsFont(.todoTitleOpen)
                .foregroundStyle(ThingsColor.textPrimary)
                .monospacedDigit()

            #if os(macOS)
            if ThemeStore.shared.look == .glas {
                // Glas: helder glas, Bewaar in oranje glas; Esc en ⌘↩ via onzichtbare knoppen.
                HStack {
                    GlassButton(material: .clear(tint: 0.6), size: .sm, action: { confirmDelete = true }) {
                        Text("Tijdregel verwijderen")
                    }
                    Spacer()
                    GlassButton(material: .clear(tint: 0.6), size: .sm, action: { appState.stopContext = nil }) {
                        Text("Annuleer")
                    }
                    GlassButton(material: .tinted(ThemeStore.shared.rgb(.accent)), size: .sm,
                                foreground: ThingsColor.onAccent, action: save) {
                        Text("Bewaar")
                    }
                }
                .glassSurface(ThemeStore.shared.rgb(.surface))
                .background {
                    Button("") { appState.stopContext = nil }.keyboardShortcut(.cancelAction).opacity(0)
                        .accessibilityHidden(true)
                    Button("") { save() }.keyboardShortcut(.return, modifiers: .command).opacity(0)
                        .accessibilityHidden(true)
                }
            } else {
                plainButtons
            }
            #else
            plainButtons
            #endif
        }
        .padding(20)
        #if os(macOS)
        // Vaste breedte: anders groeit het blad met de langste regel van Uitgevoerd mee en springt de tekst bij elk
        // woord naar een andere plek.
        .frame(width: 480)
        #endif
        .background(ThingsColor.backgroundContent)
    }

    private var plainButtons: some View {
        HStack {
            Button("Tijdregel verwijderen", role: .destructive) { confirmDelete = true }
                .help("Verwijdert deze tijdregel zonder iets te bewaren")
            Spacer()
            Button("Annuleer") { appState.stopContext = nil }
                .keyboardShortcut(.cancelAction)
            Button("Bewaar") { save() }
                .keyboardShortcut(.return, modifiers: .command)
                .werkProminent()
                .tint(ThingsColor.accent)
        }
    }

    // MARK: Eindtijd

    private var endTimeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Tijd controleren")
                .thingsFont(.heading)
                .foregroundStyle(ThingsColor.accent)

            HStack(spacing: 12) {
                timeField("Van", text: $startText, invalid: showsStartRange, onSubmit: {})
                timeField("Tot", text: $endText, invalid: showsRange, onSubmit: clampText)

                if startIsCustomised || endIsCustomised {
                    Button {
                        startText = DutchDate.time(firstStart)
                        endText = DutchDate.time(defaultEnd)
                    } label: {
                        Label("Terug naar standaard", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.borderless)
                    .thingsFont(.metadata)
                }
            }

            Text(infoText)
                .thingsFont(.metadata)
                .foregroundStyle(ThingsColor.textSecondary)

            if showsStartRange {
                Text("De begintijd moet vóór de eindtijd (\(DutchDate.time(evaluation.end))) liggen.")
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.error)
            }

            if showsRange {
                Text("De eindtijd moet na \(DutchDate.time(lastStart)) liggen.")
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.error)
            }

            if startEvaluation.adjustmentSeconds != 0 {
                let minutes = Int((abs(startEvaluation.adjustmentSeconds) / 60).rounded())
                Text(startEvaluation.adjustmentSeconds > 0
                     ? "\(minutes) min erbij door de eerdere begintijd"
                     : "\(minutes) min eraf door de latere begintijd")
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.textPrimary)
            }

            if evaluation.subtractedSeconds > 0 {
                Text("\(Int((evaluation.subtractedSeconds / 60).rounded())) min afgetrokken van de gemeten tijd")
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.textPrimary)
            } else if evaluation.subtractedSeconds < 0 {
                Text("\(Int((-evaluation.subtractedSeconds / 60).rounded())) min erbij door de latere eindtijd")
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.textPrimary)
            }

            if evaluation.showsLongRunWarning {
                Label("De timer liep \(Billing.formatHM(evaluation.continuousSeconds)) u zonder pauze. Pas de eindtijd aan als je al met iets anders bezig was.",
                      systemImage: "exclamationmark.triangle.fill")
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.deadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func timeField(_ title: String, text: Binding<String>, invalid: Bool,
                                        onSubmit: @escaping () -> Void) -> some View {
        #if os(macOS)
        if ThemeStore.shared.look == .glas {
            // Glas: uren en minuten als rollen (Tab, scrollen, pijltjes of typen); de tekst blijft de bron.
            let base = firstStart
            let date = Binding<Date>(get: {
                guard let (h, m) = Self.parse(text.wrappedValue) else { return base }
                return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: base) ?? base
            }, set: { new in
                text.wrappedValue = DutchDate.time(new)
                onSubmit()
            })
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.werk(size: 12, weight: .semibold))
                    .foregroundStyle(invalid ? ThingsColor.error : Color.fieldLabel)
                DateReel(date: date, parts: .time, minuteStep: 1)
                    .accessibilityLabel(title == "Van" ? "Begintijd" : "Eindtijd")
            }
        } else {
            plainTimeField(title, text: text, invalid: invalid, onSubmit: onSubmit)
        }
        #else
        plainTimeField(title, text: text, invalid: invalid, onSubmit: onSubmit)
        #endif
    }

    private func plainTimeField(_ title: String, text: Binding<String>, invalid: Bool,
                                onSubmit: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .thingsFont(.metadata)
                .foregroundStyle(ThingsColor.textSecondary)
            TextField("uu:mm", text: text)
                .textFieldStyle(.plain)
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .frame(width: 64)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: ThingsMetrics.selectionRadius, style: .continuous)
                        .strokeBorder(invalid ? ThingsColor.error : ThingsColor.separator, lineWidth: 1.5)
                )
                .onSubmit(onSubmit)
                #if os(iOS)
                .keyboardType(.numbersAndPunctuation)
                #endif
                .accessibilityLabel(title == "Van" ? "Begintijd" : "Eindtijd")
        }
    }

    // MARK: Te factureren

    /// De tijd die je schrijft, in stappen van de afrondingseenheid; standaard de gewerkte tijd naar boven afgerond.
    /// De gewerkte tijd blijft in de regel staan.
    private var billingSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Te factureren")
                .thingsFont(.heading)
                .foregroundStyle(ThingsColor.accent)

            HStack(spacing: 8) {
                SmallIconButton(symbol: "minus", label: "Minder") { step(-1) }
                    .disabled(billed <= 0)
                TextField("", text: billedBinding)
                    .textFieldStyle(.plain)
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .frame(width: 56)
                    .padding(.vertical, 5)
                    .background(Self.fieldBox(error: billedChosen && typedBilled == nil))
                    .focused($billedFocused)
                    .onSubmit(snapBilled)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .accessibilityLabel("Te factureren uren")
                SmallIconButton(symbol: "plus", label: "Meer") { step(1) }
                Text("u")
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.textSecondary)

                if billedChosen && billed != autoBilled {
                    Button {
                        billedChosen = false
                    } label: {
                        Label("Terug naar \(Billing.formatHours(autoBilled))", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.borderless)
                    .thingsFont(.metadata)
                }
            }
        }
        .onChange(of: billedFocused) { _, focused in if !focused { snapBilled() } }
    }

    /// Het veld toont de automatische tijd tot je zelf iets kiest.
    private var billedBinding: Binding<String> {
        Binding(get: { billedChosen ? billedText : Billing.formatHours(autoBilled) },
                set: { billedText = $0; billedChosen = true })
    }

    /// Eén eenheid erbij of eraf.
    private func step(_ direction: Double) {
        let next = max(0, ((billed / unitHours).rounded() + direction) * unitHours)
        billedText = Billing.formatHours(next)
        billedChosen = true
    }

    /// Wat je typte, afgerond op de eenheid terug in het veld ("0,6" → "0,75").
    private func snapBilled() {
        guard billedChosen else { return }
        billedText = Billing.formatHours(billed)
    }

    private var summaryText: String {
        "Gewerkt \(Billing.formatHMS(worked)) · te factureren \(Billing.formatHours(billed)) u"
    }

    private var infoText: String {
        let first = DutchDate.time(entry.firstStart ?? lastStart)
        let last = DutchDate.time(lastStart)
        return "Eerste start \(first) · laatst gestart \(last) · daarna \(Billing.formatHM(evaluation.continuousSeconds)) onafgebroken"
    }

    /// Het vak om Te factureren en Uitgevoerd: in Glas zoals `entryField()` (wit vlak, rand van 8 %), anders een rand.
    @ViewBuilder static func fieldBox(error: Bool) -> some View {
        if ThemeStore.shared.look == .glas {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            shape.fill(ThingsColor.cardBackground)
                .overlay(shape.strokeBorder(error ? ThingsColor.error : Color.primary.opacity(0.08), lineWidth: error ? 1.5 : 1))
        } else {
            RoundedRectangle(cornerRadius: ThingsMetrics.selectionRadius, style: .continuous)
                .strokeBorder(error ? ThingsColor.error : ThingsColor.separator, lineWidth: 1.5)
        }
    }

    // MARK: Klant en case

    /// Zoals de regel in het boekhoudpakket komt: klant, case (zeer kort) en wat er is uitgevoerd.
    private var bookingFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            bookingRow("Klant") {
                ClientField(text: $clientName)
            }
            bookingRow("Case") {
                // Zoals Klant (`ClientField`): in Glas een wit vlak, anders het systeemveld.
                TextField("", text: $caseTitle).entryField()
            }
        }
    }

    private func bookingRow<Field: View>(_ label: String, @ViewBuilder field: () -> Field) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(label)
                .font(.werk(size: 13, weight: .semibold))
                .foregroundStyle(Color.fieldLabel)
                .frame(width: 84, alignment: .leading)
            field()
        }
    }

    // MARK: Omschrijving

    private var descriptionSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Uitgevoerd")
                .font(.werk(size: 13, weight: .semibold))
                .foregroundStyle(Color.fieldLabel)

            TextEditor(text: $workDescription)
                .thingsFont(.notes)
                .scrollContentBackground(.hidden)
                // Geen schuifbalk die bij het typen verschijnt en verdwijnt (dan loopt de tekst steeds anders af).
                .scrollIndicators(.never)
                .focused($descriptionFocused)
                .frame(minHeight: 110)
                .padding(6)
                .background(Self.fieldBox(error: descriptionError))
                .modifier(ShakeEffect(shakes: shakes))
                .onChange(of: workDescription) { _, _ in
                    if descriptionError && TimerService.validDescription(workDescription) { descriptionError = false }
                }

            if descriptionError {
                Text("Vul in wat er is uitgevoerd (minimaal 3 tekens).")
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.error)
            }
        }
    }

    // MARK: Acties

    private func clampText() {
        // Begrens de waarde en zet die terug in het veld.
        guard let requested = parsedEnd else { endText = DutchDate.time(defaultEnd); return }
        let evaluated = EndTimeCorrection.evaluate(lastStart: lastStart, defaultEnd: defaultEnd, requestedEnd: requested)
        endText = DutchDate.time(evaluated.end)
    }

    private func save() {
        guard TimerService.validDescription(workDescription) else {
            descriptionError = true
            withAnimation(.linear(duration: 0.4)) { shakes += 3 }
            descriptionFocused = true
            return
        }
        let result = evaluation
        let start = startEvaluation
        TimerService.finish(entry, description: workDescription, end: result.end,
                            subtracted: result.subtractedSeconds,
                            startAdjust: start.adjustmentSeconds,
                            newFirstStart: start.adjustmentSeconds != 0 ? start.start : nil,
                            correction: correction, caseTitle: caseTitle, client: clientName, in: context)
        appState.stopContext = nil
        appState.showToast("Tijd vastgelegd, klaar om te factureren")
    }

    private func discard() {
        TimerService.discard(entry, in: context)
        appState.stopContext = nil
        appState.showToast("Tijdregel verwijderd")
    }

    /// "10:15", "1015", "9.05" → (uur, minuut).
    static func parse(_ text: String) -> (Int, Int)? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let parts = t.split(whereSeparator: { $0 == ":" || $0 == "." })
        var hour: Int?
        var minute: Int?
        if parts.count == 2 {
            hour = Int(parts[0]); minute = Int(parts[1])
        } else if parts.count == 1, parts[0].count >= 3, parts[0].count <= 4, let n = Int(parts[0]) {
            hour = n / 100; minute = n % 100
        }
        guard let h = hour, let m = minute, (0...23).contains(h), (0...59).contains(m) else { return nil }
        return (h, m)
    }
}

// MARK: - iPhone (Etiket-stijl, `Ph`)

#if os(iOS)
extension StopSheet {
    var phoneForm: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("WERKZAAMHEDEN OMSCHRIJVEN")
                        .font(Ph.poster(32))
                        .foregroundStyle(Ph.ink)
                    phoneClient
                    phoneLabeled("Case") {
                        TextField("", text: $caseTitle)
                            .font(Ph.text(Ph.isGlas ? 17 : 15))
                            .foregroundStyle(Ph.ink)
                            .padding(.horizontal, Ph.isGlas ? 22 : 12)
                            .frame(minHeight: Ph.isGlas ? 56 : 46)
                            .phCard(border: Ph.edge)
                    }
                    phoneTimes
                    phoneBilling
                    phoneDescription
                    phoneSummary
                    Button { confirmDelete = true } label: {
                        PhCaps(text: "Tijdregel verwijderen", size: 11, color: Ph.danger)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 22)
                .padding(.bottom, 16)
            }
            // Het blad past met het toetsenbord erbij niet: scrollen, en vegen haalt het toetsenbord weg.
            .scrollDismissesKeyboard(.interactively)
            HStack(spacing: 8) {
                Button("ANNULEER") { appState.stopContext = nil }
                    .buttonStyle(PhSecondaryStyle(height: 52))
                    .frame(width: 130)
                Button("BEWAAR \(Billing.formatHours(billed)) U") { save() }
                    .buttonStyle(PhPrimaryStyle())
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .background(Ph.paper)
        }
        .background(Ph.paper.ignoresSafeArea())
        .tint(Ph.ink)
    }

    private func phoneLabeled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PhCaps(text: label, size: 11)
            content()
        }
    }

    private func phoneNote(_ text: String, color: Color = Ph.ink2) -> some View {
        Text(text)
            .font(Ph.text(12.5))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Klant

    private var phoneClient: some View {
        phoneLabeled("Klant") { PhClientField(text: $clientName) }
    }

    // MARK: Tijd

    private var phoneTimes: some View {
        phoneLabeled("Tijd controleren") {
            VStack(alignment: .leading, spacing: 8) {
                if Ph.isGlas {
                    // Glas: begin en einde met de wielen.
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            reelChip("Van", text: startText)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Ph.ink3)
                                .accessibilityHidden(true)
                            reelChip("Tot", text: endText)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 20)
                        .frame(minHeight: PhSize.row)
                        if openReel == "Van" {
                            PhDateReel(selection: reelTime($startText, fallback: firstStart), mode: .time)
                                .padding(.bottom, 8).transition(.opacity)
                        } else if openReel == "Tot" {
                            PhDateReel(selection: reelTime($endText, fallback: defaultEnd), mode: .time)
                                .padding(.bottom, 8).transition(.opacity)
                        }
                    }
                    .phFieldCard()
                } else {
                HStack(spacing: 6) {
                    phoneTimeWell("Van", text: $startText, invalid: showsStartRange, onSubmit: {})
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Ph.ink2)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                    phoneTimeWell("Tot", text: $endText, invalid: showsRange, onSubmit: clampText)
                }
                }
                if startIsCustomised || endIsCustomised {
                    Button {
                        startText = DutchDate.time(firstStart)
                        endText = DutchDate.time(defaultEnd)
                    } label: {
                        Label("Terug naar standaard", systemImage: "arrow.uturn.backward")
                            .font(Ph.text(12, .semibold))
                            .foregroundStyle(Ph.ink)
                    }
                    .buttonStyle(.plain)
                }
                if !Ph.isGlas { phoneNote(infoText) }
                if showsStartRange {
                    phoneNote("De begintijd moet vóór de eindtijd (\(DutchDate.time(evaluation.end))) liggen.", color: Ph.danger)
                }
                if showsRange {
                    phoneNote("De eindtijd moet na \(DutchDate.time(lastStart)) liggen.", color: Ph.danger)
                }
                if startEvaluation.adjustmentSeconds != 0 {
                    let minutes = Int((abs(startEvaluation.adjustmentSeconds) / 60).rounded())
                    phoneNote(startEvaluation.adjustmentSeconds > 0
                              ? "\(minutes) min erbij door de eerdere begintijd"
                              : "\(minutes) min eraf door de latere begintijd", color: Ph.ink)
                }
                if evaluation.subtractedSeconds > 0 {
                    phoneNote("\(Int((evaluation.subtractedSeconds / 60).rounded())) min afgetrokken van de gemeten tijd",
                              color: Ph.ink)
                } else if evaluation.subtractedSeconds < 0 {
                    phoneNote("\(Int((-evaluation.subtractedSeconds / 60).rounded())) min erbij door de latere eindtijd",
                              color: Ph.ink)
                }
                if evaluation.showsLongRunWarning {
                    phoneNote("De timer liep \(Billing.formatHM(evaluation.continuousSeconds)) u zonder pauze. Pas de eindtijd aan als je al met iets anders bezig was.",
                              color: Ph.late)
                }
            }
        }
    }

    /// Een tijd op de regel Van → Tot; tikken opent zijn wiel eronder (één tegelijk).
    private func reelChip(_ label: String, text: String) -> some View {
        let isOpen = openReel == label
        return Button {
            withAnimation(PhMotion.open) { openReel = isOpen ? nil : label }
        } label: {
            HStack(spacing: 8) {
                Text(label).font(Ph.text(PhSize.label)).foregroundStyle(Ph.ink2)
                Text(text)
                    .font(Ph.text(16, isOpen ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isOpen ? Ph.lime : Ph.ink)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Capsule().fill(isOpen ? Ph.lime.opacity(0.14) : Ph.well))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label): \(text)")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    /// De tijd uit het tekstveld ("09:15") als moment op de dag van de timer, voor de wielen; kiezen schrijft de tekst.
    private func reelTime(_ text: Binding<String>, fallback: Date) -> Binding<Date> {
        Binding(get: {
            let parts = text.wrappedValue.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return fallback }
            return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: fallback) ?? fallback
        }, set: { text.wrappedValue = DutchDate.time($0) })
    }

    private func phoneTimeWell(_ label: String, text: Binding<String>, invalid: Bool,
                               onSubmit: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            PhCaps(text: label, size: 10)
            TextField("", text: text)
                .font(Ph.poster(26))
                .foregroundStyle(Ph.ink)
                .monospacedDigit()
                .keyboardType(.numbersAndPunctuation)
                .onSubmit(onSubmit)
                .accessibilityLabel(label == "Van" ? "Begintijd" : "Eindtijd")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phWell()
        .overlay(Rectangle().strokeBorder(invalid ? Ph.danger : .clear, lineWidth: 2))
    }

    // MARK: Te factureren

    private var phoneBilling: some View {
        phoneLabeled("Te factureren") {
            if Ph.isGlas {
                // Glas: een wiel in stappen van de eenheid (0,25 uur).
                let current = Int((billed / unitHours).rounded())
                let last = max(Int((16 / unitHours).rounded()), current)
                VStack(spacing: 6) {
                    PhReelWheel(labels: (0...last).map { Billing.formatHours(Double($0) * unitHours) + " u" },
                                index: Binding(get: { current }, set: { value in
                                    guard value != current else { return }
                                    billedText = Billing.formatHours(Double(value) * unitHours)
                                    billedChosen = true
                                }), cyclic: false, width: 300, name: "Te factureren uren")
                        .phReelBand()
                    // shortcut: vast uurtarief van 105 euro; maak er een voorkeur van zodra er meer tarieven zijn.
                    Text((billed * 105).formatted(.currency(code: "EUR").locale(Locale(identifier: "nl_NL"))))
                        .font(.geist(PhSize.label, .regular))
                        .monospacedDigit()
                        .foregroundStyle(Ph.ink3.opacity(0.7))
                        .contentTransition(.numericText())
                        .padding(.bottom, 10)
                    if billedChosen && billed != autoBilled {
                        Button { billedChosen = false } label: {
                            Label(Billing.formatHours(autoBilled), systemImage: "arrow.uturn.backward")
                                .font(Ph.text(12, .semibold))
                                .foregroundStyle(Ph.ink)
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 8)
                    }
                }
                .phFieldCard()
            } else {
            HStack(spacing: 6) {
                Button { step(-1) } label: { Image(systemName: "minus") }
                    .buttonStyle(PhIconButtonStyle(size: 46))
                    .disabled(billed <= 0)
                    .accessibilityLabel("Minder")
                HStack(spacing: 4) {
                    TextField("", text: billedBinding)
                        .font(Ph.poster(26))
                        .foregroundStyle(Ph.ink)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                        .focused($billedFocused)
                        .onSubmit(snapBilled)
                        .accessibilityLabel("Te factureren uren")
                    PhCaps(text: "u", size: 11)
                }
                .padding(.horizontal, 12)
                .frame(width: 110, height: 46)
                .phWell()
                .overlay(Rectangle().strokeBorder(billedChosen && typedBilled == nil ? Ph.danger : .clear, lineWidth: 2))
                Button { step(1) } label: { Image(systemName: "plus") }
                    .buttonStyle(PhIconButtonStyle(size: 46))
                    .accessibilityLabel("Meer")
                Spacer(minLength: 4)
                if billedChosen && billed != autoBilled {
                    Button { billedChosen = false } label: {
                        Label(Billing.formatHours(autoBilled), systemImage: "arrow.uturn.backward")
                            .font(Ph.text(12, .semibold))
                            .foregroundStyle(Ph.ink)
                    }
                    .buttonStyle(.plain)
                }
            }
            }
        }
        .onChange(of: billedFocused) { _, focused in if !focused { snapBilled() } }
    }

    // MARK: Uitgevoerd

    private var phoneDescription: some View {
        phoneLabeled("Uitgevoerd") {
            VStack(alignment: .leading, spacing: 6) {
                TextEditor(text: $workDescription)
                    .font(Ph.text(15))
                    .foregroundStyle(Ph.ink)
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .focused($descriptionFocused)
                    .frame(minHeight: 110)
                    .padding(6)
                    .phCard(border: descriptionError ? Ph.danger : Ph.edge)
                    .modifier(ShakeEffect(shakes: shakes))
                    .onChange(of: workDescription) { _, _ in
                        if descriptionError && TimerService.validDescription(workDescription) { descriptionError = false }
                    }
                if descriptionError {
                    phoneNote("Vul in wat er is uitgevoerd (minimaal 3 tekens).", color: Ph.danger)
                }
            }
        }
    }

    /// Gewerkt en, in limoen, wat er gefactureerd wordt.
    @ViewBuilder private var phoneSummary: some View {
        if Ph.isGlas {
            // Glas: het getal groot, zoals de cijfers op liquidglass.onemorethink.dev; eronder lichtgrijs het bedrag.
            VStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Billing.formatHours(billed))
                        .font(.geist(56, .semibold))
                        .tracking(-2)
                        .monospacedDigit()
                        .foregroundStyle(Ph.ink)
                        .contentTransition(.numericText())
                    Text("u").font(.geist(22, .medium)).foregroundStyle(Ph.ink3)
                }
                Text("\(Billing.formatHMS(worked)) gewerkt")
                    .font(.geist(PhSize.label, .regular))
                    .monospacedDigit()
                    .foregroundStyle(Ph.ink3.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .animation(PhMotion.slide, value: billed)
        } else {
            etiketSummary
        }
    }

    private var etiketSummary: some View {
        HStack(spacing: 12) {
            PhCaps(text: "Gewerkt", size: 11)
            Text(Billing.formatHMS(worked))
                .font(Ph.poster(24))
                .foregroundStyle(Ph.ink)
                .monospacedDigit()
            Spacer(minLength: 4)
            Text("\(Billing.formatHours(billed)) u")
                .font(Ph.poster(30))
                .foregroundStyle(Ph.onAccent)
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(Rectangle().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1))))
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(minHeight: 58)
        .phCard()
    }
}
#endif
