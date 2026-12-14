import SwiftData
import SwiftUI
import WerkbankCore

/// "+ TIJD": eerst kiezen tussen inspreken (de bestaande tijdinvoer) en typen (het formulier hieronder).
struct TijdAddSheet: View {
    /// Inspreken gekozen: de lijst sluit dit blad en opent daarna de tijdinvoer met inspreken.
    let onVoice: () -> Void

    @State private var manual = false
    @Environment(\.dismiss) private var systemDismiss
    @Environment(\.phClose) private var phClose

    var body: some View {
        Group {
            if manual {
                TijdManualEntry()
            } else {
                chooser
            }
        }
    }

    @ViewBuilder private var chooser: some View {
        if Ph.isGlas { glasChooser } else { etiketChooser }
    }

    /// Glas: kruisje en naam in de kop, daaronder de twee manieren als lage vlakken.
    private var glasChooser: some View {
        VStack(spacing: 0) {
            PhSheetTitle(title: "Tijd schrijven")
            HStack(spacing: 10) {
                Button(action: onVoice) {
                    HStack(spacing: 8) {
                        Image(systemName: "mic.fill").font(.system(size: 17, weight: .semibold))
                        Text("Inspreken")
                    }
                }
                .buttonStyle(PhPrimaryStyle(height: 56))
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { manual = true }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "keyboard").font(.system(size: 17, weight: .medium))
                        Text("Typen").font(Ph.text(15, .semibold))
                    }
                }
                .buttonStyle(PhSecondaryStyle(height: 56))
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)
            PhSheetBar(close: { if let phClose { phClose() } else { systemDismiss() } })
        }
        .frame(maxWidth: .infinity)
        .phSheetFrame()
        .background(Ph.sheet.ignoresSafeArea())
    }

    private var etiketChooser: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Ph.caps("TIJD SCHRIJVEN"))
                .font(Ph.poster(32))
                .foregroundStyle(Ph.ink)
            HStack(spacing: 8) {
                Button(action: onVoice) {
                    VStack(spacing: 10) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 24, weight: .medium))
                        Text(Ph.caps("INSPREKEN"))
                    }
                }
                .buttonStyle(PhPrimaryStyle(height: 120))
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { manual = true }
                } label: {
                    VStack(spacing: 10) {
                        Image(systemName: "keyboard")
                            .font(.system(size: 24, weight: .medium))
                        Text(Ph.caps("TYPEN"))
                    }
                }
                .buttonStyle(PhSecondaryStyle(height: 120))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Ph.paper.ignoresSafeArea())
    }
}

/// Tijd met de hand invoeren: klant (met suggesties), case, dag, begin en einde, de duur (afgerond zoals in de
/// voorkeuren) en wat er gedaan is. Bewaart een afgeronde regel.
struct TijdManualEntry: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var systemDismiss
    /// In `phFlipCover`: de kaart klapt terug in plaats van weg te schuiven.
    @Environment(\.phClose) private var phClose

    private func dismiss() {
        if let phClose { phClose() } else { systemDismiss() }
    }
    @Environment(AppState.self) private var appState

    @State private var client = ""
    @State private var caseTitle = ""
    @State private var performed = ""
    @State private var day: Date
    @State private var start: Date
    @State private var end: Date
    @State private var names: [String] = []
    @State private var failure: String?

    init() {
        let calendar = TijdDates.calendar
        let now = Date()
        // Einde nu (op vijf minuten), begin een half uur eerder.
        let minute = calendar.component(.minute, from: now)
        let rounded = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let finish = rounded.addingTimeInterval(-Double(minute % 5) * 60)
        _day = State(initialValue: calendar.startOfDay(for: now))
        _start = State(initialValue: finish.addingTimeInterval(-30 * 60))
        _end = State(initialValue: finish)
    }

    /// De laatste vijf werkdagen tot en met vandaag (vandaag ook als het weekend is).
    private var days: [Date] {
        let calendar = TijdDates.calendar
        let today = calendar.startOfDay(for: .now)
        var result: [Date] = []
        var day = today
        var guardCount = 0
        while result.count < 5 && guardCount < 14 {
            if !calendar.isDateInWeekend(day) || calendar.isDate(day, inSameDayAs: today) {
                result.insert(day, at: 0)
            }
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
            guardCount += 1
        }
        return result
    }

    private var suggestions: [String] {
        let typed = client.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty { return Array(names.prefix(6)) }
        let found = ClientDirectory.shared.suggestions(for: typed, known: names, limit: 6).map(\.name)
        return found.filter { $0.caseInsensitiveCompare(typed) != .orderedSame }
    }

    /// Dag uit de dagkeuze, uur en minuut uit de tijdvelden.
    private func combine(_ day: Date, _ time: Date) -> Date {
        let calendar = TijdDates.calendar
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    private var measured: TimeInterval {
        max(0, combine(day, end).timeIntervalSince(combine(day, start)))
    }

    private var unit: Int { AppSettings.roundingMinutes }

    private var billedMinutes: Int {
        Billing.billedMinutes(seconds: measured, unitMinutes: unit)
    }

    var body: some View {
        VStack(spacing: 0) {
            if Ph.isGlas {
                PhSheetTitle(title: "Tijd invoeren", detail: Billing.formatHM(TimeInterval(billedMinutes * 60)))
            }
            PhSheetBody {
                VStack(alignment: .leading, spacing: 14) {
                    if !Ph.isGlas {
                        HStack(alignment: .lastTextBaseline) {
                            Text(Ph.caps("TIJD INVOEREN"))
                                .font(Ph.poster(32))
                                .foregroundStyle(Ph.ink)
                            Spacer(minLength: 8)
                            PhCaps(text: "Handmatig", size: 11)
                        }
                    }
                    if Ph.isGlas {
                        glasForm
                    } else {
                        clientField
                        labeled("Case") {
                            TextField("Case", text: $caseTitle)
                                .font(Ph.text(15))
                                .foregroundStyle(Ph.ink)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 46)
                                .phCard(border: Ph.edge)
                        }
                        labeled("Datum") { dayStrip }
                        times
                        durationRow
                        labeled("Omschrijving") {
                            TextField("Wat is er gedaan", text: $performed, axis: .vertical)
                                .font(Ph.text(15))
                                .foregroundStyle(Ph.ink)
                                .lineLimit(1...5)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 12)
                                .frame(minHeight: 46)
                                .phCard()
                        }
                    }
                    if let failure {
                        Text(failure)
                            .font(Ph.text(13, .medium))
                            .foregroundStyle(Ph.danger)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, Ph.isGlas ? 8 : 20)
                .padding(.bottom, 16)
            }
            if Ph.isGlas {
                PhSheetBar(actionIcon: "checkmark", actionLabel: "Bewaar", enabled: measured > 0,
                           close: dismiss, action: save)
            } else {
                buttons
            }
        }
        .phSheetFrame()
        .background(Ph.sheet.ignoresSafeArea())
        .environment(\.locale, Locale(identifier: "nl_NL"))
        .tint(Ph.isGlas ? Ph.lime : Ph.ink)
        .onAppear {
            if names.isEmpty { names = WhisperModel.knownClients() }
        }
    }

    private func labeled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PhCaps(text: label, size: 11)
            content()
        }
    }

    // MARK: Glas

    /// De regel waarvan de wielen open staan (Begin of Einde).
    @State private var openReel: String?

    /// Glas: dezelfde velden als regels in kaarten (naam links, waarde ernaast), de dagen als spoor met een lens.
    @ViewBuilder private var glasForm: some View {
        VStack(spacing: 0) {
            PhFieldRow(label: "Klant") {
                TextField("", text: $client, prompt: Text("Geen").foregroundStyle(Ph.ink3))
                    .font(Ph.text(15))
                    .foregroundStyle(Ph.ink)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
            }
            PhFieldRow(label: "Case") {
                TextField("", text: $caseTitle)
                    .font(Ph.text(15))
                    .foregroundStyle(Ph.ink)
            }
        }
        .phFieldCard()
        let list = suggestions
        if !list.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(list, id: \.self) { name in
                        PhChip(title: name, isOn: name == client) {
                            withAnimation(.easeOut(duration: 0.15)) { client = name }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollIndicators(.never)
            .padding(.horizontal, -16)
            .padding(.top, -6)
        }
        glasDayStrip
        VStack(spacing: 0) {
            PhReelRow(label: "Begin", selection: $start, mode: .time, open: $openReel)
            PhReelRow(label: "Einde", selection: $end, mode: .time, open: $openReel)
            PhFieldRow(label: "Duur") {
                let changed = Int(measured.rounded()) != billedMinutes * 60
                if changed {
                    Text(Billing.formatHM(measured))
                        .font(Ph.text(15))
                        .foregroundStyle(Ph.ink3)
                        .strikethrough(true, color: Ph.ink3)
                }
                Text(Billing.formatHM(TimeInterval(billedMinutes * 60)))
                    .font(Ph.text(17, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Ph.ink)
                    .contentTransition(.numericText())
                Spacer(minLength: 4)
                if unit > 1 {
                    Text("per \(unit) min").font(Ph.text(12.5)).foregroundStyle(Ph.ink3)
                }
            }
        }
        .phFieldCard()
        .animation(.easeOut(duration: 0.2), value: billedMinutes)
        TextField("Wat is er gedaan", text: $performed, axis: .vertical)
            .font(Ph.text(15))
            .foregroundStyle(Ph.ink)
            .lineLimit(2...6)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .phCard()
    }

    /// De dagen als glazen spoor; de gekozen dag is de witte lens, vandaag heet "Vandaag" in het accent.
    private var glasDayStrip: some View {
        HStack(spacing: 3) {
            ForEach(days, id: \.self) { date in
                let on = TijdDates.calendar.isDate(date, inSameDayAs: day)
                let today = TijdDates.calendar.isDateInToday(date)
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { day = date }
                } label: {
                    VStack(spacing: 1) {
                        Text(today ? "Vandaag" : DutchDate.weekdayShort(date).phCaps)
                            .font(Ph.text(11, .medium))
                            .foregroundStyle(today ? Ph.lime : Ph.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("\(TijdDates.calendar.component(.day, from: date))")
                            .font(Ph.text(17, .semibold))
                            .foregroundStyle(on ? Ph.ink : Ph.ink2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background { if on { PhChosen() } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(PhGlass(radius: 28, lifted: false))
    }

    // MARK: Klant

    private var clientField: some View {
        labeled("Klant") {
            VStack(alignment: .leading, spacing: 6) {
                TextField("Klant", text: $client)
                    .font(Ph.text(15))
                    .foregroundStyle(Ph.ink)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 46)
                    .phCard(border: Ph.edge)
                let list = suggestions
                if !list.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(list, id: \.self) { name in
                                PhChip(title: name, isOn: name == client) {
                                    client = name
                                }
                            }
                        }
                        .padding(3)
                    }
                    .scrollIndicators(.never)
                    .phWell()
                }
            }
        }
    }

    // MARK: Dag en tijden

    private var dayStrip: some View {
        HStack(spacing: 3) {
            ForEach(days, id: \.self) { date in
                let on = TijdDates.calendar.isDate(date, inSameDayAs: day)
                let today = TijdDates.calendar.isDateInToday(date)
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { day = date }
                } label: {
                    VStack(spacing: 1) {
                        Text(today ? "VANDAAG" : DutchDate.weekdayShort(date).phCaps)
                            .font(Ph.text(9.5, .semibold))
                            .phTracking(1.2)
                            .foregroundStyle(on ? Ph.onAccent : Ph.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("\(TijdDates.calendar.component(.day, from: date))")
                            .font(Ph.poster(20))
                            .foregroundStyle(on ? Ph.onAccent : Ph.ink)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if on {
                            PhRect().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                                .shadow(color: Ph.shade.opacity(0.18), radius: 0, y: 1)
                                .shadow(color: Ph.shade.opacity(0.12), radius: 2, y: 2)
                        }
                    }
                    .contentShape(PhRect())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .phWell()
    }

    private var times: some View {
        HStack(spacing: 6) {
            timeWell("Begin", selection: $start)
            Image(systemName: "arrow.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Ph.ink2)
                .frame(width: 22)
                .accessibilityHidden(true)
            timeWell("Eind", selection: $end)
        }
    }

    private func timeWell(_ label: String, selection: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            PhCaps(text: label, size: 10)
            DatePicker(label, selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phWell()
    }

    /// Gemeten duur (doorgestreept als de afronding hem verandert) en de afgeronde duur in limoen.
    private var durationRow: some View {
        let billed = TimeInterval(billedMinutes * 60)
        let changed = Int(measured.rounded()) != billedMinutes * 60
        return HStack(spacing: 12) {
            PhCaps(text: "Duur", size: 11)
            if changed {
                Text(Billing.formatHM(measured))
                    .font(Ph.poster(24))
                    .foregroundStyle(Ph.ink3)
                    .strikethrough(true, color: Ph.ink)
                Image(systemName: "arrow.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Ph.ink2)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 4)
            if unit > 1 {
                PhCaps(text: "Op \(unit) min", size: 10, color: Ph.olive)
            }
            Text(Billing.formatHM(billed))
                .font(Ph.poster(34))
                .foregroundStyle(Ph.onAccent)
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(PhRect().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1))))
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(minHeight: 58)
        .phCard()
    }

    // MARK: Bewaren

    private var buttons: some View {
        HStack(spacing: 8) {
            Button(Ph.caps("ANNULEER")) { dismiss() }
                .buttonStyle(PhSecondaryStyle(height: 52))
                .frame(width: 130)
            Button("BEWAAR \(Billing.formatHM(TimeInterval(billedMinutes * 60)))", action: save)
                .buttonStyle(PhPrimaryStyle())
                .disabled(measured <= 0)
                .opacity(measured > 0 ? 1 : 0.5)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Ph.paper)
        .overlay(alignment: .top) { PhRect().fill(Ph.rule).frame(height: 2) }
    }

    /// Een afgeronde regel van begin tot einde op de gekozen dag. De gemeten duur wordt bewaard; afronden gebeurt
    /// bij het factureren (zoals bij elke andere regel).
    private func save() {
        let begin = combine(day, start)
        let finish = combine(day, end)
        guard finish > begin else {
            failure = "Het einde moet na het begin liggen."
            return
        }
        let minutes = Int((finish.timeIntervalSince(begin) / 60).rounded())
        let entry = TimerService.logSupport(client: client,
                                            caseTitle: caseTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                                            performed: performed.trimmingCharacters(in: .whitespacesAndNewlines),
                                            minutes: minutes, in: context, now: finish)
        // Op de gekozen dag in de lijst (de lijst haalt regels op aanmaakmoment op).
        entry.createdAt = begin
        TimerService.save(context)
        appState.showToast("Tijd bewaard: \(Billing.formatHM(TimeInterval(billedMinutes * 60)))")
        dismiss()
    }
}
