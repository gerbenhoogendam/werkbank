import SwiftData
import SwiftUI

/// Kaart op het board: titel, optioneel klantlabel en -logo, afzenderregel, uitklapbare mailtekst, subtaken en
/// onderaan een rij met afronden, timer en mail lezen. Klikken op de kaart opent de taak (notities en subtaken); een nieuwe kaart opent direct in bewerkmodus.
struct CardView: View {
    let card: TodoCard
    var isTimerRunning = false
    /// De lopende tijdregel van deze kaart (voor "loopt" met de tijd, zoals het thema dat toont).
    var runningEntry: TimeEntry?
    /// Nieuwe kaarten openen in bewerkmodus; op macOS kun je onderaan een subtaak toevoegen.
    var isEditable = false
    var onStartTimer: () -> Void = {}
    /// Klik op de kaart (niet op een knop of veld).
    var onOpen: () -> Void = {}

    private enum Field: Hashable { case title, minutes, subtask }

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    /// Subtaken komen van één gedeelde query hoger in de boom (niet één query per kaart).
    @Environment(\.subtasksByCard) private var subtasksByCard
    private var subtasks: [Subtask] { subtasksByCard[card.id] ?? [] }
    @State private var editing = false
    @State private var titleDraft = ""
    @State private var minutesDraft = ""
    @State private var expanded = false
    @State private var bodyHeight: CGFloat = 0
    @State private var isHovering = false
    /// Het vinkje is gezet; de taak gaat even later naar het archief.
    @State private var completing = false
    @State private var addingSubtask = false
    /// Alle subtaken in beeld (na een klik op de kaart of "+N meer").
    @State private var allSubtasks = false
    @State private var subtaskDraft = ""
    /// Tussen twee subtaken door verliest het veld heel even de focus; dat telt dan niet als "klaar".
    @State private var ignoreFocusLoss = false
    @FocusState private var focus: Field?

    init(card: TodoCard, isTimerRunning: Bool = false, runningEntry: TimeEntry? = nil, isEditable: Bool = false,
         onStartTimer: @escaping () -> Void = {}, onOpen: @escaping () -> Void = {}) {
        self.card = card
        self.isTimerRunning = isTimerRunning
        self.runningEntry = runningEntry
        self.isEditable = isEditable
        self.onStartTimer = onStartTimer
        self.onOpen = onOpen
    }

    private var hasBody: Bool { !(card.bodyText ?? "").isEmpty }

    var body: some View {
        #if os(iOS)
        compactCard
        #else
        fullCard
        #endif
    }

    #if os(iOS)
    /// iPhone en iPad: één compacte regel met logo, titel, afzender en subtaken, en de timer. Openen, afronden en
    /// verplaatsen gaan via tikken, vegen en lang indrukken.
    private var compactCard: some View {
        HStack(alignment: .center, spacing: 8) {
            if card.isNew {
                Circle()
                    .fill(ThingsColor.accent)
                    .frame(width: 6, height: 6)
                    .accessibilityLabel("Nieuw")
            }
            if let domain = card.logoDomain {
                LogoView(domain: domain, fallbackName: card.clientLabel ?? domain, size: 14)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(card.title.isEmpty ? "Nieuwe taak" : card.title)
                    .cardFont(.title)
                    .foregroundStyle(card.title.isEmpty ? ThingsColor.textTertiary : ThingsColor.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let detail = compactDetail {
                    Text(detail)
                        .cardFont(.meta)
                        .foregroundStyle(ThingsColor.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            TimerButton(isRunning: isTimerRunning, action: onStartTimer)
        }
        .padding(.horizontal, ThemeStore.shared.look == .drukproef ? 2 : 10)
        .padding(.leading, isTimerRunning && ThemeStore.shared.look == .sneeuwwitje ? 8 : 0)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lightScheme(isTimerRunning && ThemeStore.shared.look == .principes)
        .background(CardSurface(isRunning: isTimerRunning))
        .contentShape(RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous))
        .onTapGesture { open() }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open de taak") { open() }
    }

    /// Onder de titel: de afzender en hoeveel subtaken af zijn ("Jan Jansen · 1/3").
    private var compactDetail: String? {
        var parts: [String] = []
        if let senderName { parts.append(senderName) }
        if !subtasks.isEmpty { parts.append("\(subtasks.filter(\.isDone).count)/\(subtasks.count)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    #endif

    private var fullCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            titleRow
            if editing && !Klantversie.aan { minutesRow }
            if let sender = senderName {
                Group {
                    // Tischsuper: "Van: naam" zoals de voetregel van het RT 20-blad.
                    if ThemeStore.shared.look == .tischsuper {
                        ThemeParts.labelValue("Van", sender)
                    } else {
                        Text(sender)
                            .font(.werk(size: 11))
                            .foregroundStyle(ThingsColor.textSecondary)
                    }
                }
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentShape(Rectangle())
                    .onTapGesture { if hasBody { toggleExpanded() } else { open() } }
            }
            if expanded, let text = card.bodyText, !text.isEmpty { bodyView(text) }
            subtaskList
            #if os(macOS)
            if isEditable && addingSubtask { subtaskField }
            #endif
            // De knoppen staan rechtsboven in de titelregel; "+ Subtaak" alleen nog tijdens bewerken.
            if editing { actionRow }
            if isTimerRunning, let runningEntry, ThemeStore.shared.look != .standaard {
                RunningStrip(entry: runningEntry)
                    .padding(.bottom, 6)
            }
        }
        .padding(.horizontal, ThemeStore.shared.look == .drukproef ? 2 : (ThemeStore.shared.look == .glas ? 16 : 10))
        // Glas: de ronde knoppen rechts staan even ver van de zijrand als van boven en onder (12).
        .padding(.trailing, ThemeStore.shared.look == .glas ? -4 : 0)
        // Sneeuwwitje: een lopende kaart heeft links een houten rand.
        .padding(.leading, isTimerRunning && ThemeStore.shared.look == .sneeuwwitje ? 8 : 0)
        .padding(.top, ThemeStore.shared.look == .glas ? 12 : 10)
        .padding(.bottom, ThemeStore.shared.look == .glas ? (editing ? 8 : 12) : (editing ? 4 : 10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottomLeading) {
            if isTimerRunning, ThemeStore.shared.look == .wandklok { SecondHandLine() }
        }
        // Principes: een lopende kaart is een geel vlak met zwarte tekst.
        .lightScheme(isTimerRunning && ThemeStore.shared.look == .principes)
        // Klein en onopvallend rechtsboven: de mail bij deze taak.
        .background(CardSurface(isRunning: isTimerRunning))
        .contentShape(RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous))
        .onTapGesture { open() }
        .onHover { isHovering = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: expanded)
        .onAppear {
            // Een nieuwe kaart (mail gesleept, plusknop) opent direct in bewerkmodus.
            if isEditable, InlineEditing.pendingEditID == card.id {
                InlineEditing.pendingEditID = nil
                startEditing()
            }
        }
        .onDisappear {
            finishEditing()
            endAddingSubtask()
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open de taak") { open() }
    }

    /// Alleen de naam van de afzender ("Naam · adres" → "Naam"); een kaal mailadres tonen we niet.
    private var senderName: String? {
        guard let line = card.senderLine, !line.isEmpty else { return nil }
        if let name = line.components(separatedBy: " · ").first, line.contains(" · ") { return name }
        return line.contains("@") ? nil : line
    }

    /// Klik op de kaart opent de taak, behalve tijdens bewerken ter plekke.
    private func open() {
        guard !editing, !addingSubtask else { return }
        // Staan er subtaken weggeklapt, dan klapt de eerste klik ze open.
        if !allSubtasks, collapsedSubtasks.hidden > 0 {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { allSubtasks = true }
            return
        }
        onOpen()
    }

    // MARK: Onderdelen

    private var titleRow: some View {
        let glass = ThemeStore.shared.look == .glas
        return HStack(alignment: glass ? .center : .firstTextBaseline, spacing: 6) {
            if card.isNew {
                Circle()
                    .fill(ThingsColor.accent)
                    .frame(width: 7, height: 7)
                    .accessibilityLabel("Nieuw")
            }
            if let domain = card.logoDomain {
                LogoView(domain: domain, fallbackName: card.clientLabel ?? domain, size: 15)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            }
            if editing {
                TextField("Titel", text: $titleDraft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .cardFont(.title)
                    .foregroundStyle(ThingsColor.textPrimary)
                    .focused($focus, equals: .title)
                    .onSubmit(commitEditing)
                    #if os(macOS)
                    .onExitCommand(perform: cancelEditing)
                    #endif
            } else if glass {
                // Eén regel; een te lange titel rolt door zolang de muis op de kaart staat.
                Marquee(text: card.title.isEmpty ? "Nieuwe taak" : card.title, running: isHovering,
                        font: .werk(size: CardText.title.size, weight: .semibold), onlyIfLong: true)
                    .foregroundStyle(card.title.isEmpty ? ThingsColor.textTertiary : ThingsColor.textPrimary)
                    .accessibilityLabel(card.title)
                hoverSubtaskButton
                if hasBody { mailButton }
                TimerButton(isRunning: isTimerRunning, action: onStartTimer)
                completeButton
            } else {
                Text(card.title.isEmpty ? "Nieuwe taak" : card.title)
                    .cardFont(.title)
                    .foregroundStyle(card.title.isEmpty ? ThingsColor.textTertiary : ThingsColor.textPrimary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Mail, timer en afvinken rechtsboven, op de hoogte van de eerste regel.
                HStack(spacing: 2) {
                    hoverSubtaskButton
                    if hasBody { mailButton }
                    TimerButton(isRunning: isTimerRunning, action: onStartTimer)
                    completeButton
                }
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            }
        }
        .onChange(of: focus) { _, new in
            // Focus weg uit alle velden = klaar met bewerken.
            if new == nil && editing { commitEditing() }
            if new == nil && addingSubtask && !ignoreFocusLoss { commitSubtask(keepAdding: false) }
        }
    }

    /// Rond vakje links van de titel: aanklikken rondt de taak af en zet hem in het archief.
    @ViewBuilder private var completeButton: some View {
        if ThemeStore.shared.look == .glas {
            // Rond en zacht, even groot als de startknop van de timer ernaast (24 pt glas).
            GlassCheckbox(isOn: Binding(get: { completing }, set: { if $0 && !completing { complete() } }),
                          box: 20, circle: true, subtle: true)
                .frame(width: ThingsMetrics.minTapTarget * 0.6, height: ThingsMetrics.minTapTarget * 0.6)
                .glassSurface(ThemeStore.shared.rgb(.card))
                .help("Taak afronden")
                .accessibilityLabel("Taak afronden")
        } else {
            plainCompleteButton
        }
    }

    private var plainCompleteButton: some View {
        Button(action: complete) {
            ZStack {
                RoundedRectangle(cornerRadius: ThingsMetrics.checkboxRadius, style: .continuous)
                    .fill(completing ? ThingsColor.accent : Color.clear)
                RoundedRectangle(cornerRadius: ThingsMetrics.checkboxRadius, style: .continuous)
                    .strokeBorder(completing ? Color.clear : ThingsColor.checkboxStroke, lineWidth: 1.5)
                if completing {
                    Image(systemName: "checkmark")
                        .font(.werk(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: ThingsMetrics.checkboxSize, height: ThingsMetrics.checkboxSize)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Taak afronden")
        .accessibilityLabel("Taak afronden: \(card.title)")
    }

    private func complete() {
        guard !completing else { return }
        withAnimation(.easeOut(duration: 0.15)) { completing = true }
        let title = card.title
        Task { @MainActor in
            // Het vinkje is even te zien voordat de kaart van het board verdwijnt.
            try? await Task.sleep(for: .milliseconds(350))
            BoardService.complete(card, in: context)
            appState.showToast("\"\(title)\" afgerond")
        }
    }

    /// Tijd die al aan deze taak besteed is voordat de kaart er was (bijv. een gesprek over de mail).
    private var minutesRow: some View {
        HStack(spacing: 5) {
            Image(systemName: "clock")
                .foregroundStyle(ThingsColor.textSecondary)
            Text("Reeds besteed")
                .foregroundStyle(ThingsColor.textSecondary)
            TextField("", text: $minutesDraft, prompt: Text("0"))
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 34)
                .focused($focus, equals: .minutes)
                .onSubmit(commitEditing)
                #if os(macOS)
                .onExitCommand(perform: cancelEditing)
                #endif
                .onChange(of: minutesDraft) { _, new in
                    let digits = String(new.filter { $0.isASCII && $0.isNumber }.prefix(3))
                    if digits != new { minutesDraft = digits }
                }
            Text("min").foregroundStyle(ThingsColor.textSecondary)
        }
        .cardFont(.meta)
    }

    /// De tekst van de mail, klein en binnen de kaart; lange teksten scrollen.
    private func bodyView(_ text: String) -> some View {
        ScrollView {
            Text(text)
                .font(.werk(size: 10.5))
                .foregroundStyle(ThingsColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .background(
                    GeometryReader { geo in
                        Color.clear.onAppear { bodyHeight = geo.size.height }
                            .onChange(of: geo.size.height) { _, new in bodyHeight = new }
                    }
                )
        }
        .frame(height: min(max(bodyHeight, 20), 150) + 12)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(ThingsColor.tagBackground))
        .transition(.opacity)
    }

    private func toggleExpanded() { expanded.toggle() }

    // MARK: Subtaken

    /// Open subtaken boven de afgevinkte. Dicht: hooguit vier regels, waarvan hooguit drie open (dan nog één
    /// afgevinkte eronder).
    private var collapsedSubtasks: (shown: [Subtask], hidden: Int) {
        let open = subtasks.filter { !$0.isDone }.prefix(3)
        let shown = Array(open) + subtasks.filter(\.isDone).prefix(4 - open.count)
        return (shown, subtasks.count - shown.count)
    }

    @ViewBuilder private var subtaskList: some View {
        if !subtasks.isEmpty {
            let collapsed = collapsedSubtasks
            let shown = allSubtasks ? subtasks.filter { !$0.isDone } + subtasks.filter(\.isDone) : collapsed.shown
            VStack(alignment: .leading, spacing: 0) {
                ForEach(shown) { subtask in
                    HStack(alignment: .center, spacing: 4) {
                        SubtaskCheckbox(isDone: subtask.isDone) { BoardService.toggle(subtask, in: context) }
                        Text(subtask.title)
                            .cardFont(.subtask)
                            .strikethrough(subtask.isDone)
                            .foregroundStyle(subtask.isDone ? ThingsColor.textSecondary : ThingsColor.textPrimary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if collapsed.hidden > 0 {
                    Text(allSubtasks ? "Minder" : "+\(collapsed.hidden) meer")
                        .font(.werk(size: 11, weight: .medium))
                        .foregroundStyle(ThingsColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { allSubtasks.toggle() }
                        }
                }
            }
            .padding(.top, 2)
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: subtasks.map(\.isDone))
        }
    }

    /// Onderste rij: afronden, timer en (bij een mail) de mailtekst lezen. Op de Mac verschijnt rechts
    /// "Subtaak" zodra je boven de kaart zweeft.
    /// Onderaan: subtaak toevoegen links (bij aanwijzen), timer en afvinken rechts.
    private var actionRow: some View {
        HStack(spacing: 2) {
            #if os(macOS)
            if isEditable && !addingSubtask { addSubtaskButton }
            #endif
            Spacer(minLength: 4)
        }
    }

    /// Een plusje in de titelregel dat bij hover verschijnt: subtaak toevoegen.
    @ViewBuilder private var hoverSubtaskButton: some View {
        #if os(macOS)
        if isEditable && !addingSubtask {
            Button(action: startAddingSubtask) {
                Image(systemName: "plus")
                    .font(.werk(size: 10, weight: .semibold))
                    .foregroundStyle(ThingsColor.textTertiary)
                    .frame(width: 16, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isHovering ? 1 : 0)
            .allowsHitTesting(isHovering)
            .help("Subtaak toevoegen")
            .accessibilityLabel("Subtaak toevoegen aan \(card.title)")
        }
        #endif
    }

    private var mailButton: some View {
        Button(action: toggleExpanded) {
            Image(systemName: expanded ? "envelope.open" : "envelope")
                .font(.werk(size: 9))
                .foregroundStyle(expanded ? ThingsColor.accent : ThingsColor.textTertiary)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(expanded ? "Verberg de mailtekst" : "Lees de mail")
        .accessibilityLabel(expanded ? "Verberg de mailtekst" : "Lees de mail")
    }

    #if os(macOS)
    private var addSubtaskButton: some View {
        Button(action: startAddingSubtask) {
            HStack(spacing: 3) {
                Image(systemName: "plus")
                    .font(.werk(size: 9, weight: .semibold))
                Text("Subtaak")
                    .cardFont(.meta)
            }
            .foregroundStyle(ThingsColor.textSecondary)
            .padding(.horizontal, 4)
            .frame(height: ThingsMetrics.minTapTarget * 0.6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isHovering ? 1 : 0)
        .allowsHitTesting(isHovering)
        .help("Subtaak toevoegen")
        .accessibilityLabel("Subtaak toevoegen aan \(card.title)")
    }

    private var subtaskField: some View {
        HStack(spacing: 4) {
            Circle()
                .strokeBorder(ThingsColor.checkboxStroke, lineWidth: 1.2)
                .frame(width: 12, height: 12)
                .frame(width: 22, height: 22)
            TextField("Nieuwe subtaak", text: $subtaskDraft)
                .textFieldStyle(.plain)
                .cardFont(.subtask)
                .focused($focus, equals: .subtask)
                .onSubmit { commitSubtask(keepAdding: true) }
                .onExitCommand(perform: endAddingSubtask)
        }
    }
    #endif

    private func startAddingSubtask() {
        subtaskDraft = ""
        addingSubtask = true
        InlineEditing.cardID = card.id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            focus = .subtask
        }
    }

    /// Bewaart de subtaak. Return gaat direct door met de volgende; een leeg veld (of focus kwijt) sluit het toevoegen.
    private func commitSubtask(keepAdding: Bool) {
        guard addingSubtask else { return }
        let text = subtaskDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        subtaskDraft = ""
        guard !text.isEmpty else {
            endAddingSubtask()
            return
        }
        BoardService.addSubtask(to: card, title: text, in: context)
        if keepAdding {
            ignoreFocusLoss = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(120))
                focus = .subtask
                ignoreFocusLoss = false
            }
        } else {
            endAddingSubtask()
        }
    }

    private func endAddingSubtask() {
        addingSubtask = false
        subtaskDraft = ""
        if InlineEditing.cardID == card.id && !editing { InlineEditing.cardID = nil }
    }

    // MARK: Bewerken ter plekke (nieuwe kaart)

    private func startEditing() {
        titleDraft = card.title
        minutesDraft = ""
        editing = true
        InlineEditing.cardID = card.id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            focus = .title
        }
    }

    /// Bewaart titel en eventueel al bestede tijd. Een nieuwe kaart die leeg blijft, wordt weer verwijderd.
    private func commitEditing() {
        guard editing else { return }
        let text = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let minutes = Int(minutesDraft) ?? 0
        finishEditing()

        if text.isEmpty && card.title.isEmpty {
            BoardService.delete(card, in: context)
            return
        }
        if !text.isEmpty && text != card.title { card.title = text }
        if minutes > 0 {
            TimerService.logPriorTime(for: card, minutes: minutes, in: context)
            appState.showToast("\(minutes) min gelogd op \"\(card.title)\"")
        }
        try? context.save()
    }

    private func cancelEditing() {
        let wasEmptyNewCard = editing && card.title.isEmpty
        finishEditing()
        if wasEmptyNewCard { BoardService.delete(card, undoable: false, in: context) }
    }

    private func finishEditing() {
        editing = false
        if InlineEditing.cardID == card.id && !addingSubtask { InlineEditing.cardID = nil }
    }
}

/// Tekstgroottes op de kaart. Op de Mac klein, zodat de tekst ook in smalle kolommen leesbaar blijft; op iOS iets
/// groter, maar compact. Ook voor tegels die zich aan de kaarten houden (de voorstellen in Tijd schrijven).
enum CardText {
    case title, subtask, meta

    var size: CGFloat {
        #if os(macOS)
        switch self {
        case .title:   return 12.5
        case .subtask: return 11.5
        case .meta:    return 10.5
        }
        #else
        switch self {
        case .title:   return 14.5
        case .subtask: return 13
        case .meta:    return 11.5
        }
        #endif
    }
}

private struct CardFont: ViewModifier {
    let kind: CardText

    func body(content: Content) -> some View {
        if kind == .title {
            // De titel volgt het thema: Drukproef groot en strak, Spark vet, de Braun-thema's medium.
            switch ThemeStore.shared.look {
            case .drukproef: content.font(.werk(size: kind.size + 2, weight: .medium)).tracking(-0.35)
            case .spark, .glas: content.font(.werk(size: kind.size, weight: .semibold))
            case .wandklok, .principes, .sneeuwwitje, .karmijn, .viertakt, .puls, .etiket: content.font(.werk(size: kind.size, weight: .medium))
            case .telemetrie: content.font(.werk(size: kind.size + 0.5, weight: .medium))
            default: content.font(.werk(size: kind.size))
            }
        } else {
            content.font(.werk(size: kind.size))
        }
    }
}

/// De achtergrond van een kaart, zoals het thema hem tekent.
private struct CardSurface: View {
    let isRunning: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous)
        switch ThemeStore.shared.look {
        case .drukproef:
            // Geen kaart, alleen een haarlijn erboven.
            VStack(spacing: 0) {
                Rectangle().fill(ThingsColor.separator).frame(height: 1)
                Spacer(minLength: 0)
            }
        case .principes:
            shape.fill(isRunning ? ThingsColor.today : ThingsColor.cardBackground)
        case .tischsuper:
            shape.fill(ThingsColor.cardBackground)
        case .wandklok:
            shape.fill(ThingsColor.cardBackground)
                .shadow(color: ThingsColor.cardShadow, radius: 1, y: 1)
                .shadow(color: ThingsColor.cardShadow, radius: 12, y: 6)
        case .sneeuwwitje:
            shape.fill(ThingsColor.cardBackground)
                .overlay(alignment: .leading) {
                    if isRunning { ThemeParts.elmGrain.frame(width: 8) }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
                .shadow(color: ThingsColor.cardShadow, radius: 12, y: 6)
        case .spark:
            shape.fill(ThingsColor.cardBackground)
                .overlay(shape.strokeBorder(ThingsColor.separator, lineWidth: 1))
                .shadow(color: ThingsColor.cardShadow, radius: 1, y: 1)
        case .rekenmachine:
            // Bol: licht verloop van boven en een schaduw eronder.
            shape.fill(ThingsColor.cardBackground)
                .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(scheme == .dark ? 0.05 : 0.45), .clear],
                                                   startPoint: .top, endPoint: .bottom)))
                .overlay(shape.strokeBorder(Color.white.opacity(scheme == .dark ? 0.05 : 0.7), lineWidth: 0.5))
                .shadow(color: ThingsColor.cardShadow, radius: 3, y: 2)
        case .karmijn:
            // Recht, met een donkerrode haarlijn; een lopende kaart is alleen een rood kader.
            Rectangle()
                .fill(isRunning ? Color.clear : ThingsColor.cardBackground)
                .overlay(Rectangle().strokeBorder(isRunning ? ThemeParts.karmijn : ThingsColor.separator, lineWidth: 1))
        case .telemetrie:
            // Een paneel met een afgesneden hoek; een lopende kaart krijgt een oranje rand met hoekjes eromheen.
            let panel = ChamferedRect(cut: 8)
            panel.fill(ThingsColor.cardBackground)
                .overlay(panel.strokeBorder(isRunning ? ThingsColor.running : ThingsColor.separator, lineWidth: 1))
                .overlay {
                    if isRunning {
                        CornerBrackets(length: 6).stroke(ThingsColor.running, lineWidth: 2).padding(-3)
                    }
                }
        case .viertakt:
            // Een witte kaart met een zachte schaduw; een lopende kaart heeft een rood streepje linksboven.
            shape.fill(ThingsColor.cardBackground)
                .overlay(alignment: .topLeading) {
                    if isRunning { Rectangle().fill(ThingsColor.running).frame(width: 22, height: 3) }
                }
                .clipShape(shape)
                .shadow(color: ThingsColor.cardShadow, radius: 1, y: 1)
                .shadow(color: ThingsColor.cardShadow, radius: 10, y: 4)
        case .puls:
            // Een grijze kaart op de tegel, zonder schaduw; een lopende kaart krijgt een gele gloed vanuit linksboven.
            shape.fill(ThingsColor.cardBackground)
                .overlay {
                    if isRunning {
                        shape.fill(EllipticalGradient(stops: [
                            .init(color: Puls.geel.opacity(light: 0.3, dark: 0.16), location: 0),
                            .init(color: Puls.geel.opacity(light: 0, dark: 0), location: 1),
                        ], center: .topLeading, startRadiusFraction: 0, endRadiusFraction: 1))
                    }
                }
        case .etiket:
            // Recht met een dunne rand; wat loopt krijgt een sterkere rand en limoen blokjes op twee hoeken.
            Rectangle().fill(ThingsColor.cardBackground)
                .overlay(Rectangle().strokeBorder(isRunning ? ThingsColor.textTertiary : ThingsColor.separator, lineWidth: 1))
                .overlay { if isRunning { EtiketCorners() } }
        case .diskette:
            // Papier met een dunne rand en een harde schaduw eronder; een lopende kaart heeft een oranje rand.
            DisketteWindow(radius: ThingsMetrics.cardRadius,
                           border: isRunning ? ThingsColor.running : ThingsColor.textPrimary.opacity(0.24),
                           lineWidth: isRunning ? 1.5 : 1)
        case .standaard:
            shape.fill(ThingsColor.cardBackground)
                .shadow(color: ThingsColor.cardShadow, radius: 3, x: 0, y: 1)
        case .glas:
            // Het surface van de site: wit met de rand van 8 % en een zachte schaduw.
            shape.fill(ThingsColor.cardBackground)
                .overlay(shape.strokeBorder(ThingsColor.separator, lineWidth: 1))
                .shadow(color: ThingsColor.cardShadow, radius: 8, x: 0, y: 2)
        }
    }
}

/// "Loopt" met de tijd onderaan een kaart waarvan de timer loopt, in de vorm van het thema.
private struct RunningStrip: View {
    let entry: TimeEntry

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            strip(elapsed: entry.elapsed(at: context.date))
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func strip(elapsed: TimeInterval) -> some View {
        let time = Self.format(elapsed)
        switch ThemeStore.shared.look {
        case .drukproef:
            // De rode geluidsgolf van de poster naast de tijd.
            HStack(alignment: .center, spacing: 10) {
                Text(time)
                    .font(.werkNumbers(size: 28))
                    .tracking(-0.8)
                    .foregroundStyle(ThingsColor.today)
                Waveform(count: 22, height: 22, phase: Int(elapsed) % 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
            }
        case .rekenmachine:
            LCDPanel(radius: 8) {
                HStack {
                    Text("LOOPT").font(.werk(size: 9)).tracking(0.8).foregroundStyle(ThemeParts.lcdLabel)
                    Spacer()
                    LCDDigits(text: time, size: 13)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
            }
        case .tischsuper:
            HStack(spacing: 8) {
                Circle().fill(ThingsColor.running).frame(width: 7, height: 7)
                Text("Loopt:").font(.werk(size: 10.5)).foregroundStyle(ThingsColor.textPrimary)
                Spacer()
                Text(time).font(.werk(size: 15, weight: .ultraLight)).monospacedDigit().foregroundStyle(ThingsColor.textPrimary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(ThingsColor.tagBackground))
        case .sneeuwwitje:
            // Hoe ver het lopende uur is, op een afstemschaal met het houten schuifje.
            HStack(spacing: 8) {
                Text("Loopt").font(.werk(size: 10.5, weight: .semibold)).foregroundStyle(Color.fieldLabel)
                TuningBar(fraction: elapsed.truncatingRemainder(dividingBy: 3600) / 3600, sections: 2, height: 12)
                Text(time).font(.werk(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(ThingsColor.textPrimary)
            }
        case .spark:
            HStack(spacing: 6) {
                Circle().fill(ThingsColor.running).frame(width: 7, height: 7)
                Text(time).font(.werk(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(ThingsColor.accent)
            }
        case .principes:
            HStack(spacing: 10) {
                ToggleKnob(height: 22)
                Text(time).font(.werk(size: 15, weight: .medium)).monospacedDigit().foregroundStyle(ThingsColor.textPrimary)
                Spacer()
            }
        case .karmijn:
            HStack(alignment: .firstTextBaseline) {
                KarmijnLabel(text: "Loopt", color: ThingsColor.running, size: 9.5)
                Spacer()
                Text(time).font(.werkNumbers(size: 24)).foregroundStyle(ThingsColor.textPrimary)
            }
            .padding(.top, 7)
            .overlay(alignment: .top) { Rectangle().fill(ThemeParts.karmijn).frame(height: 1) }
        case .wandklok:
            // De middenas van de klok, en de seconden in goud zoals de gele wijzer.
            HStack(spacing: 7) {
                Circle().fill(ThingsColor.running).frame(width: 8, height: 8)
                Text("Loopt").font(.werk(size: 10.5)).foregroundStyle(ThingsColor.textSecondary)
                Spacer()
                ThemeParts.secondsTinted(Self.formatHMS(elapsed))
                    .font(.werk(size: 15, weight: .bold))
                    .kerning(-0.3)
                    .monospacedDigit()
                    .foregroundStyle(ThingsColor.textPrimary)
            }
        case .telemetrie:
            // "◆ LOOPT" zoals de status van een besturingsscherm, en een blokjesbalk die elk uur volloopt.
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 6) {
                    HUDDiamond(size: 7)
                    HUDLabel(text: "Loopt", color: ThingsColor.running)
                    Spacer()
                    Text(Self.formatHMS(elapsed))
                        .font(.werkNumbers(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(ThingsColor.textPrimary)
                }
                SegmentBar(fraction: elapsed.truncatingRemainder(dividingBy: 3600) / 3600, segments: 20, height: 6)
            }
        case .viertakt:
            // De looptijd groot en rood, met de toerenteller die elk uur volloopt.
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .lastTextBaseline) {
                    Text(time)
                        .font(.werkNumbers(size: 26, weight: .bold))
                        .kerning(-1)
                        .monospacedDigit()
                        .foregroundStyle(ThingsColor.running)
                    Spacer()
                    EngineLabel(text: "Loopt")
                }
                RevGauge(fraction: elapsed.truncatingRemainder(dividingBy: 3600) / 3600, height: 4)
            }
        case .puls:
            // Een gele ring die elk uur volloopt, de tijd groot en rond ernaast.
            HStack(spacing: 10) {
                PulsRing(fraction: elapsed.truncatingRemainder(dividingBy: 3600) / 3600, hue: Puls.geel, size: 34, lineWidth: 5)
                VStack(alignment: .leading, spacing: 0) {
                    PulsValue(value: Self.formatHMS(elapsed), size: 22, color: Puls.geel.big)
                    Text("LOOPT")
                        .font(.werkNumbers(size: 10.5, weight: .bold))
                        .tracking(0.2)
                        .foregroundStyle(Puls.geel.text)
                }
                Spacer(minLength: 0)
            }
        case .etiket:
            // "—— LOOPT" en de tijd groot in smalle kapitalen, onder een dunne lijn.
            HStack(alignment: .lastTextBaseline) {
                EtiketEyebrow(text: "Loopt", color: ThingsColor.running, line: 14)
                Spacer()
                Text(Self.formatHMS(elapsed))
                    .font(.werkPoster(size: 30))
                    .foregroundStyle(ThingsColor.running)
            }
            .padding(.top, 8)
            .overlay(alignment: .top) { Rectangle().fill(ThingsColor.separator).frame(height: 1) }
        case .diskette:
            // "Loopt" in kleine kapitalen en de tijd groot in de schreefletter, onder een dunne lijn.
            HStack(alignment: .firstTextBaseline) {
                DisketteLabel(text: "Loopt", color: ThingsColor.accent)
                Spacer()
                DisketteTime(text: time, size: 24, color: ThingsColor.running)
            }
            .padding(.top, 6)
            .overlay(alignment: .top) { Rectangle().fill(ThingsColor.separator).frame(height: 1) }
        case .glas, .standaard:
            HStack {
                Text("Loopt").font(.werk(size: 10.5)).foregroundStyle(ThingsColor.textSecondary)
                Spacer()
                // Met seconden, zoals de lopende regel in Tijd schrijven.
                Text(Self.formatHMS(elapsed)).font(.werk(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(ThingsColor.textPrimary)
            }
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func formatHMS(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }
}

/// Wandklok: een gele lijn onderaan de kaart die elke minuut volloopt, als een secondewijzer.
private struct SecondHandLine: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let second = Double(Calendar.current.component(.second, from: context.date))
            GeometryReader { geo in
                Rectangle()
                    .fill(ThingsColor.running)
                    .frame(width: geo.size.width * max(0.02, second / 60), height: 2)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous))
        .allowsHitTesting(false)
    }
}

extension View {
    func cardFont(_ kind: CardText) -> some View { modifier(CardFont(kind: kind)) }
}

/// Houdt bij welke kaart ter plekke bewerkt wordt (het board sleept dan geen kaart tijdens tekstselectie) en
/// welke kaart direct in bewerkmodus moet openen (net aangemaakt).
@MainActor
enum InlineEditing {
    static var cardID: UUID?
    static var pendingEditID: UUID?
}

/// Startknop voor de timer van een kaart.
struct TimerButton: View {
    var isRunning: Bool
    var action: () -> Void

    var body: some View {
        // Klantversie: geen tijd schrijven, dus geen timers op kaarten.
        if Klantversie.aan { EmptyView() } else if ThemeStore.shared.look == .glas { glass } else { plain }
    }

    /// Glas: helder met een blauw icoon; loopt de timer, dan oranje getint glas.
    private var glass: some View {
        GlassHost(material: isRunning ? .tinted(ThemeStore.shared.rgb(.running)) : .clear(tint: 0.6), height: 24, width: 24,
                  action: action) { _ in
            Image(systemName: isRunning ? "waveform" : "play.fill")
                .font(.werk(size: 9, weight: .bold))
                .foregroundStyle(isRunning ? Color.white : ThingsColor.accent)
        }
        .allowsHitTesting(!isRunning)
        .glassSurface(ThemeStore.shared.rgb(.card))
        .frame(width: ThingsMetrics.minTapTarget * 0.6, height: ThingsMetrics.minTapTarget * 0.6)
        .help(isRunning ? "Timer loopt" : "Start timer")
        .accessibilityLabel(isRunning ? "Timer loopt" : "Start timer")
    }

    private var plain: some View {
        Button(action: action) {
            Image(systemName: isRunning ? "waveform" : "play.fill")
                .font(.werk(size: 10, weight: .bold))
                .foregroundStyle(isRunning ? ThingsColor.onAccent : ThingsColor.accent)
                .frame(width: 22, height: 22)
                .background(Circle().fill(isRunning ? (ThemeStore.shared.look == .puls ? Puls.geel.solid : ThingsColor.running)
                                                    : ThingsColor.accent.opacity(0.12)))
                .frame(width: ThingsMetrics.minTapTarget * 0.6, height: ThingsMetrics.minTapTarget * 0.6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isRunning)
        .help(isRunning ? "Timer loopt" : "Start timer")
        .accessibilityLabel(isRunning ? "Timer loopt" : "Start timer")
    }
}

// MARK: - Subtaken per kaart

private struct SubtasksByCardKey: EnvironmentKey {
    static var defaultValue: [UUID: [Subtask]] { [:] }
}

extension EnvironmentValues {
    /// Alle subtaken, gegroepeerd per kaart (gezet door het hoofdvenster en de boardlijst op iOS).
    var subtasksByCard: [UUID: [Subtask]] {
        get { self[SubtasksByCardKey.self] }
        set { self[SubtasksByCardKey.self] = newValue }
    }
}

/// Houdt de subtaken per kaart bij uit één query en geeft ze door aan alle kaarten eronder.
struct SubtaskProvider: ViewModifier {
    @Query(sort: \Subtask.sortOrder) private var all: [Subtask]
    @State private var grouped: [UUID: [Subtask]] = [:]

    func body(content: Content) -> some View {
        content
            .environment(\.subtasksByCard, grouped)
            // Alleen bij toevoegen of verwijderen; afvinken werkt via het object zelf.
            .onChange(of: all, initial: true) { _, new in grouped = Dictionary(grouping: new, by: \.cardID) }
    }
}

extension View {
    func providingSubtasks() -> some View { modifier(SubtaskProvider()) }
}
