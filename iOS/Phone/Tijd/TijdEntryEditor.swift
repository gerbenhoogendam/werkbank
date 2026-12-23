import SwiftData
import SwiftUI
import WerkbankCore

/// Een tijdregel aanpassen: klant, case, uitgevoerd, duur en geschreven; of verwijderen.
/// Het blad leest de regel alleen bij het openen (in `init`) en bij het bewaren.
struct TijdEntryEditor: View {
    let entry: TimeEntry
    /// Verwijderen gaat via de lijst: die sluit eerst het blad en verwijdert dan de regel.
    let onDelete: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    private let isFinished: Bool
    private let originalMinutes: Int
    @State private var client: String
    @State private var caseTitle: String
    @State private var performed: String
    @State private var minutes: Int
    @State private var durationText: String
    @State private var written: Bool
    @State private var failure: String?
    @State private var confirmDelete = false
    @FocusState private var durationFocused: Bool
    /// Begin en einde aanpassen (Glas, een afgeronde regel): de regels met wielen staan open.
    @State private var editsTimes = false
    @State private var timesChanged = false
    @State private var begin: Date
    @State private var end: Date
    @State private var openReel: String?

    init(entry: TimeEntry, onDelete: @escaping () -> Void) {
        self.entry = entry
        self.onDelete = onDelete
        let minutes = Int((entry.accumulated / 60).rounded())
        isFinished = entry.status == .finished
        originalMinutes = minutes
        _client = State(initialValue: entry.client == TimerService.noClient ? "" : entry.client)
        _caseTitle = State(initialValue: entry.title)
        _performed = State(initialValue: entry.workDescription)
        _minutes = State(initialValue: minutes)
        _durationText = State(initialValue: Self.format(minutes))
        _written = State(initialValue: entry.isWritten)
        let start = entry.firstStart ?? Date().addingTimeInterval(-entry.accumulated)
        _begin = State(initialValue: start)
        _end = State(initialValue: entry.finishedAt ?? start.addingTimeInterval(entry.accumulated))
    }

    /// Glas: begin en einde met de wielen; de duur volgt.
    private var times: some View {
        PhTimeSpan(begin: $begin, end: $end, open: $openReel)
            .phFieldCard()
        .onChange(of: begin) { _, _ in timesMoved() }
        .onChange(of: end) { _, _ in timesMoved() }
    }

    private func timesMoved() {
        timesChanged = true
        let length = Int((end.timeIntervalSince(begin) / 60).rounded())
        if length > 0 { setMinutes(length) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if Ph.isGlas { PhSheetTitle(title: "Tijdregel") }
            PhSheetBody {
                VStack(alignment: .leading, spacing: 16) {
                    if !Ph.isGlas {
                        Text(Ph.caps("TIJDREGEL"))
                            .font(Ph.poster(36))
                            .foregroundStyle(Ph.ink)
                    }
                    fields
                    if isFinished, Ph.isGlas { times }
                    if isFinished { if Ph.isGlas { glasDuration } else { duration } }
                    if isFinished {
                        Toggle(isOn: $written) {
                            if Ph.isGlas { PhFieldLabel(text: "Geschreven") }
                            else { PhCaps(text: "Geschreven", size: 11, color: Ph.ink) }
                        }
                        .toggleStyle(PhToggleStyle())
                        .padding(.horizontal, Ph.isGlas ? 20 : 14)
                        .frame(minHeight: Ph.isGlas ? 56 : 48)
                        .phCard()
                    }
                    if let failure {
                        Text(failure)
                            .font(Ph.text(13, .medium))
                            .foregroundStyle(Ph.danger)
                    }
                    if !Ph.isGlas {
                        asksDelete(Button(Ph.caps("VERWIJDER")) { confirmDelete = true }
                            .buttonStyle(PhSecondaryStyle(tint: Ph.danger)))
                    }
                }
                .padding(.horizontal, Ph.isGlas ? 16 : 20)
                .padding(.top, Ph.isGlas ? 8 : 24)
                .padding(.bottom, 16)
            }
            if Ph.isGlas {
                PhSheetBar(actionIcon: "checkmark", actionLabel: "Bewaar", close: { dismiss() }, action: save) {
                    asksDelete(Button { confirmDelete = true } label: {
                        Image(systemName: "trash").font(.system(size: 16, weight: .medium)).foregroundStyle(Ph.danger)
                    }
                    .buttonStyle(PhIconButtonStyle(size: 48))
                    .accessibilityLabel("Verwijder"))
                    .padding(.trailing, 4)
                }
            } else {
                buttons
            }
        }
        .phSheetFrame()
        .background(Ph.sheet.ignoresSafeArea())
        .phDetents([.large])
        // Glas: het blad is een kaart óp het scherm; de rest blijft doorzichtig, zodat je de pagina erachter ziet.
        .presentationBackground { if Ph.isGlas { Color.clear } else { PhPaper() } }
        .tint(Ph.isGlas ? Ph.lime : Ph.ink)
    }

    /// De vraag hangt aan de knop en groeit daaruit, bij de duim (aan het blad staat hij helemaal bovenaan).
    private func asksDelete(_ button: some View) -> some View {
        button.confirmationDialog("Tijdregel verwijderen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Verwijder", role: .destructive, action: onDelete)
            Button("Annuleer", role: .cancel) {}
        }
    }

    private var fields: some View {
        VStack(spacing: 0) {
            PhFieldRow(label: "Klant") {
                TextField("", text: $client)
                    .font(Ph.text(15))
                    .foregroundStyle(Ph.ink)
                    .textInputAutocapitalization(.words)
            }
            PhFieldRow(label: "Case") {
                TextField("", text: $caseTitle)
                    .font(Ph.text(15))
                    .foregroundStyle(Ph.ink)
            }
            // Eigen regel (de naam past niet in de smalle kolom van PhFieldRow).
            VStack(alignment: .leading, spacing: 6) {
                if Ph.isGlas { PhFieldLabel(text: "Uitgevoerd") } else { PhCaps(text: "Uitgevoerd", size: 11) }
                TextField("", text: $performed, axis: .vertical)
                    .font(Ph.text(15))
                    .foregroundStyle(Ph.ink)
                    .lineLimit(1...6)
            }
            .padding(.horizontal, Ph.isGlas ? 20 : 14)
            .padding(.vertical, Ph.isGlas ? 14 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .phFieldCard()
    }

    /// Glas: de duur als wiel in kwartieren (zoals Te factureren in het stopblad).
    private var glasDuration: some View {
        let current = Int((Double(minutes) / 15).rounded())
        let last = max(64, current)
        return PhReelWheel(labels: (0...last).map { Self.format($0 * 15) },
                           index: Binding(get: { current }, set: { value in
                               guard value != current else { return }
                               setMinutes(value * 15)
                           }), cyclic: false, width: 300, name: "Duur")
            .phReelBand()
            .phFieldCard()
    }

    private var duration: some View {
        VStack(alignment: .leading, spacing: 6) {
            PhCaps(text: "Duur")
            HStack(spacing: 8) {
                Button {
                    setMinutes(minutes - 15)
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(PhIconButtonStyle(size: 52))
                .accessibilityLabel("Kwartier minder")
                TextField("0:00", text: $durationText)
                    .font(Ph.poster(34))
                    .foregroundStyle(Ph.ink)
                    .multilineTextAlignment(.center)
                    .keyboardType(.numbersAndPunctuation)
                    .focused($durationFocused)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .phWell(Ph.card)
                    .overlay(PhRect().strokeBorder(Ph.rule, lineWidth: 2))
                    .onSubmit(readDuration)
                    .onChange(of: durationFocused) { _, focused in
                        if !focused { readDuration() }
                    }
                Button {
                    setMinutes(minutes + 15)
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(PhIconButtonStyle(size: 52))
                .accessibilityLabel("Kwartier meer")
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button(Ph.caps("ANNULEER")) { dismiss() }
                .buttonStyle(PhSecondaryStyle(height: 52))
                .frame(width: 130)
            Button(Ph.caps("BEWAAR"), action: save)
                .buttonStyle(PhPrimaryStyle())
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Ph.paper)
        .overlay(alignment: .top) { PhRect().fill(Ph.rule).frame(height: 2) }
    }

    // MARK: Duur

    private static func format(_ minutes: Int) -> String {
        String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    /// "1:30" → 90, "1,5" → 90, "45" → 45 (minuten).
    static func parseMinutes(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), h >= 0, (0..<60).contains(m) {
            return h * 60 + m
        }
        let decimal = trimmed.replacingOccurrences(of: ",", with: ".")
        if decimal.contains("."), let hours = Double(decimal), hours >= 0 {
            return Int((hours * 60).rounded())
        }
        if let value = Int(trimmed), value >= 0 { return value }
        return nil
    }

    private func setMinutes(_ value: Int) {
        minutes = min(max(0, value), 24 * 60)
        durationText = Self.format(minutes)
        failure = nil
    }

    private func readDuration() {
        if let parsed = Self.parseMinutes(durationText) {
            setMinutes(parsed)
        } else {
            failure = "Duur niet herkend: \(durationText)"
        }
    }

    // MARK: Bewaren

    private func save() {
        if isFinished {
            guard let parsed = Self.parseMinutes(durationText) else {
                failure = "Duur niet herkend: \(durationText)"
                return
            }
            minutes = parsed
        }
        let newClient = TimerService.normalized(client)
        if newClient != entry.client {
            entry.client = newClient
            entry.dictatedFields.remove(.client)
        }
        let newTitle = caseTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !newTitle.isEmpty, newTitle != entry.title {
            entry.title = newTitle
            entry.dictatedFields.remove(.caseTitle)
        }
        let newPerformed = performed.trimmingCharacters(in: .whitespacesAndNewlines)
        if newPerformed != entry.workDescription {
            entry.workDescription = newPerformed
            entry.dictatedFields.remove(.performed)
        }
        if isFinished, timesChanged, end > begin {
            entry.firstStart = begin
            entry.finishedAt = end
            entry.accumulated = Double(minutes) * 60
        } else if isFinished, minutes != originalMinutes {
            entry.accumulated = Double(minutes) * 60
            if let start = entry.firstStart { entry.finishedAt = start.addingTimeInterval(entry.accumulated) }
        }
        TimerService.save(context)
        if isFinished, written != entry.isWritten {
            TimerService.setWritten(entry, written, in: context)
        }
        dismiss()
    }
}
