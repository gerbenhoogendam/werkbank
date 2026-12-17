import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import WerkbankCore

// MARK: - Geometrie-voorkeuren

private struct CardFrameKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

private struct ColumnFrameKey: PreferenceKey {
    static var defaultValue: [BoardColumn: CGRect] = [:]
    static func reduce(value: inout [BoardColumn: CGRect], nextValue: () -> [BoardColumn: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

private struct StackFrameKey: PreferenceKey {
    static var defaultValue: [BoardColumn: CGRect] = [:]
    static func reduce(value: inout [BoardColumn: CGRect], nextValue: () -> [BoardColumn: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Glas: hoeveel de kolomtitels samen kleiner moeten om allemaal te passen (de krapste kolom telt).
private struct TitleFitKey: PreferenceKey {
    static var defaultValue: CGFloat = 1
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}

private struct BoardFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

private enum ColumnItem: Identifiable {
    case card(TodoCard)
    case placeholder

    var id: String {
        switch self {
        case .card(let card): return card.id.uuidString
        case .placeholder:    return "placeholder"
        }
    }
}

// MARK: - Board

/// Kanban-board over de volle breedte. Standaard Inbox, Te doen, Bezig, Wacht op klant, Klaar; de kolommen zijn
/// aan te passen (hernoemen, toevoegen, verwijderen).
struct BoardView: View {
    @Environment(\.modelContext) private var context
    @Environment(DragCoordinator.self) private var drag
    @Environment(AppState.self) private var appState
    // Zonder het archief: afgeronde taken blijven in de database, maar horen niet op het board.
    @Query(filter: #Predicate<TodoCard> { $0.columnRaw != "done" }, sort: \TodoCard.sortOrder) private var cards: [TodoCard]
    @Query(sort: \ColumnRecord.sortOrder) private var columnRecords: [ColumnRecord]
    @Query(filter: #Predicate<TimeEntry> { $0.statusRaw == "running" }) private var running: [TimeEntry]

    @State private var editing: TodoCard?
    @State private var columnRequest: ColumnRequest?
    // Een kolom verplaatsen door aan de kolomkop te slepen.
    @State private var movingColumn: String?
    @State private var moveTranslation: CGFloat = 0
    @State private var moveTarget = 0
    /// Kolomframes bij het begin van het slepen: de kolommen schuiven pas na het loslaten.
    @State private var moveFrames: [String: CGRect] = [:]
    @GestureState private var columnGestureActive = false
    /// Kolom waar op dit moment een bestand/mail boven gehouden wordt.
    @State private var dropTargetColumn: BoardColumn?
    /// Kolom waar de muis boven hangt: in een thema verschijnen + en … dan pas.
    @State private var hoveredColumn: String?
    /// Glas: één maat voor alle kolomtitels, zodat een korte naam niet groter staat dan een lange.
    @State private var titleScale: CGFloat = 1
    @GestureState private var gestureActive = false

    private var runningTodoIDs: Set<UUID> { Set(running.compactMap(\.todoID)) }
    private var columns: [BoardColumn] { columnRecords.map(\.column) }

    private var look: ThemeLook { ThemeStore.shared.look }

    var body: some View {
        // De kaarten één keer over de kolommen verdelen (niet per kolom opnieuw filteren en sorteren).
        let columns = self.columns
        let grouped = BoardService.grouped(cards, into: columns)
        return HStack(alignment: .top, spacing: look == .drukproef || look == .karmijn ? 0 : (look == .principes ? 16 : (look == .glas ? 0 : 10))) {
            ForEach(Array(columns.enumerated()), id: \.element.id) { index, column in
                columnView(column, cards: grouped[column.id] ?? [], index: index, columns: columns)
                    .offset(x: movingColumn == column.id ? moveTranslation : 0)
                    .opacity(movingColumn == column.id ? 0.85 : 1)
                    .shadow(color: .black.opacity(movingColumn == column.id ? 0.18 : 0), radius: 10, y: 4)
                    .zIndex(movingColumn == column.id ? 1 : 0)
                    .overlay(alignment: insertionEdge(for: column) == .trailing ? .trailing : .leading) {
                        if insertionEdge(for: column) != nil {
                            Capsule()
                                .fill(ThingsColor.accent)
                                .frame(width: 3)
                                .offset(x: insertionEdge(for: column) == .trailing ? 6.5 : -6.5)
                                .allowsHitTesting(false)
                        }
                    }
            }
        }
        // Puls: de kolommen zijn zelf tegels, direct op het zwart.
        // Glas: alle kolommen samen zijn één paneel met één raster (zonder kolomvlakken).
        .padding(look == .drukproef || look == .karmijn ? 6 : (look == .puls || look == .glas ? 0 : 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Slepen van een mail afgebroken (Esc): geen kolom meer opgelicht.
        .onChange(of: MailDragState.shared.isDragging) { _, dragging in if !dragging { dropTargetColumn = nil } }
        // Tischsuper: één balk notenhoutfineer achter alle kolomkoppen, met een oranje rand eronder (de kast en de
        // schaal van de RT 20). Karmijn: een rode gloed linksboven.
        .background(alignment: .top) {
            if look == .tischsuper {
                VStack(spacing: 0) {
                    Veneer().frame(height: 47)
                    ThemeParts.orange.frame(height: 3)
                }
            } else if look == .karmijn {
                KarmijnGlow()
            }
        }
        .background {
            if look == .glas {
                GlasBoardPanel()
            } else {
                WindowGradient.inner(ThingsColor.boardBackground)
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: BoardFrameKey.self, value: geo.frame(in: .main))
            }
        )
        // Eén sleepgebaar voor het hele board (niet per kaart): het blijft bestaan terwijl kaarten
        // tijdens het slepen worden verwijderd, verplaatst en opnieuw opgebouwd.
        // Slepen start na ca. 5 px beweging; korter telt als klik.
        .gesture(
            DragGesture(minimumDistance: 5, coordinateSpace: .main)
                .updating($gestureActive) { _, state, _ in state = true }
                .onChanged { value in
                    if drag.phase == .idle {
                        // Tijdens tekst bewerken hoort een sleep bij de tekstselectie, niet bij de kaart.
                        guard InlineEditing.cardID == nil,
                              let card = card(at: value.startLocation),
                              let frame = drag.cardFrames[card.id] else { return }
                        drag.begin(card: card, frame: frame, pointer: value.startLocation, order: currentOrder())
                    }
                    drag.update(pointer: value.location)
                }
                .onEnded { value in drag.end(pointer: value.location) }
        )
        // Gebaar verdwenen zonder onEnded (focusverlies e.d.): kaart terugzetten, niet blijven hangen.
        .onChange(of: gestureActive) { _, active in
            guard !active else { return }
            // Een gewoon einde zet de fase eerst op .landing; pas als die na een korte wachttijd nog op
            // .dragging staat is het gebaar zonder onEnded verdwenen.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(120))
                if drag.phase == .dragging { drag.cancel() }
            }
        }
        .onPreferenceChange(CardFrameKey.self) { drag.cardFrames = $0 }
        .onPreferenceChange(ColumnFrameKey.self) { drag.columnFrames = $0 }
        .onPreferenceChange(StackFrameKey.self) { drag.stackFrames = $0 }
        .onPreferenceChange(BoardFrameKey.self) { drag.boardFrame = $0 }
        .onPreferenceChange(TitleFitKey.self) { titleScale = $0 }
        .animation(ThingsMotion.reorder, value: columns.map(\.id))
        // Kolom-sleepgebaar verdwenen zonder onEnded (focusverlies e.d.): terugzetten.
        .onChange(of: columnGestureActive) { _, active in
            guard !active else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(120))
                if movingColumn != nil && !columnGestureActive { resetColumnMove() }
            }
        }
        .onAppear {
            BoardService.ensureColumns(in: context)
            drag.onBoardDrop = { card, column, index in
                BoardService.move(card, to: column, index: index, undoable: true, in: context)
            }
        }
        // Ook na wijzigingen van buiten (iCloud): dubbele kolommen opruimen, zwevende kaarten onderbrengen.
        .onChange(of: columnRecords.count) { BoardService.ensureColumns(in: context) }
        .sheet(item: $editing) { TaskDetailView(card: $0) }
        // Een taak of subtaak gekozen in het zoeken: het venster van die kaart (ook als hij al is afgerond).
        .onChange(of: SearchStore.shared.cardToOpen) { _, id in
            guard let id else { return }
            SearchStore.shared.cardToOpen = nil
            editing = try? context.fetch(FetchDescriptor<TodoCard>(predicate: #Predicate { $0.id == id })).first
        }
        // Testmodus: `-openCardSheet YES` opent na het starten het venster van de eerste kaart (om te bekijken).
        .task {
            guard TestMode.isOn, UserDefaults.standard.bool(forKey: "openCardSheet") else { return }
            try? await Task.sleep(for: .seconds(1.5))
            editing = cards.first
        }
        .columnManagement($columnRequest)
    }

    // MARK: Kolom

    private func items(for column: BoardColumn, cards columnCards: [TodoCard]) -> [ColumnItem] {
        guard drag.isDragging, let target = drag.target, target.column == column else {
            return columnCards.map { .card($0) }
        }
        var result: [ColumnItem] = []
        var seen = 0
        var inserted = false
        for card in columnCards {
            if card.id == drag.card?.id { continue }   // wordt door DragOverlay getekend
            if seen == target.index && !inserted {
                result.append(.placeholder)
                inserted = true
            }
            result.append(.card(card))
            seen += 1
        }
        if !inserted { result.append(.placeholder) }
        return result
    }

    private func columnView(_ column: BoardColumn, cards columnCards: [TodoCard], index: Int,
                            columns: [BoardColumn]) -> some View {
        let columnItems = items(for: column, cards: columnCards)
        let isTarget = (drag.region == .board && drag.target?.column == column && drag.isDragging)
            || dropTargetColumn == column

        let themed = look != .standaard
        let showButtons = !themed || hoveredColumn == column.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                // Op het icoon klikken opent de keuze van icoon en kleur (in een thema via het menu).
                if !themed {
                    Button {
                        columnRequest = .icon(column.id)
                    } label: {
                        ColumnIcon(symbol: column.symbol, color: column.color)
                            .thingsFont(.heading)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .iconHover()
                    .buttonStyle(.plain)
                    .help("Icoon en kleur kiezen")
                    .accessibilityLabel("Icoon en kleur van \(column.title) kiezen")
                }

                Group {
                    if look == .glas {
                        // Glas: de koppen van de site (Geist 45, semibold, regelhoogte 72, spatiëring -1,8,
                        // oklch(0.205 0 0) = #171717), het aantal klein erachter.
                        // Alle kolommen krijgen dezelfde maat: die waarin de langste titel past (`TitleFitKey`).
                        let size = max(22, (45 * titleScale * 2).rounded(.down) / 2)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(column.title)
                                .font(.geist(size, .semibold))
                                .tracking(-1.8 * size / 45)
                                .foregroundStyle(Color.dynamic(light: 0x171717, dark: 0xF5F5F5))
                                .lineLimit(1)
                                .minimumScaleFactor(0.9)
                            Text("\(columnCards.count)")
                                .font(.geist(15, .medium))
                                .foregroundStyle(ThingsColor.textTertiary)
                                .monospacedDigit()
                            Spacer(minLength: 0)
                        }
                        .frame(height: 72)
                        .background {
                            // Volle breedte van de titel op 45 tegen de ruimte die de rij ervoor heeft.
                            GeometryReader { row in
                                let count = ("\(columnCards.count)" as NSString).size(withAttributes:
                                    [.font: NSFont(name: "Geist-Medium", size: 15) ?? .systemFont(ofSize: 15)]).width
                                Text(column.title)
                                    .font(.geist(45, .semibold))
                                    .tracking(-1.8)
                                    .fixedSize()
                                    .hidden()
                                    .background(GeometryReader { title in
                                        Color.clear.preference(key: TitleFitKey.self,
                                            value: min(1, (row.size.width - count - 10) / max(title.size.width, 1)))
                                    })
                            }
                        }
                    } else if themed {
                        HStack(spacing: 6) {
                            ThemedHeading(title: column.title, count: columnCards.count,
                                          highlight: columnCards.contains { runningTodoIDs.contains($0.id) },
                                          tint: Puls.columnHue(index).big,
                                          unit: columnCards.count == 1 ? "KAART" : "KAARTEN")
                                .darkScheme(look == .tischsuper)
                            // Diskette: de streepjes van een titelbalk vullen de kop tot aan de knopjes.
                            if look == .diskette { Pinstripes().padding(.leading, 3) } else { Spacer(minLength: 0) }
                        }
                    } else {
                        HStack(spacing: 6) {
                            Text(column.title)
                                .foregroundStyle(ThingsColor.textPrimary)
                            Spacer()
                            Text("\(columnCards.count)")
                                .foregroundStyle(ThingsColor.textSecondary)
                                .monospacedDigit()
                        }
                        .thingsFont(.heading)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(column.title), \(columnCards.count) kaarten")
                .contentShape(Rectangle())
                .gesture(columnMoveGesture(for: column))
                .help("Sleep om de kolom te verplaatsen")

                // Nieuwe kaart direct in deze kolom; de titel staat meteen in bewerkmodus.
                if look == .glas {
                    // Glas: een blauwe glazen knop (zo hoog als de knopjes op een kaart) die opbolt zodra de muis boven
                    // de kolom staat.
                    ZStack {
                        if showButtons {
                            GlassButton(icon: .add, material: .tinted(GlassPalette.blueRGB), size: .xs, width: 26) {
                                addCard(to: column)
                            }
                            // Glas heeft een vlak nodig (`GlassPointer`); zonder crashte de app bij de muis op een kolom.
                            .glassSurface(ThemeStore.shared.rgb(.column))
                            .accessibilityLabel("Nieuwe kaart in \(column.title)")
                            .transition(.scale(scale: 0.3).combined(with: .opacity))
                        }
                    }
                    .frame(width: 26, height: 26)
                    .animation(.spring(response: 0.32, dampingFraction: 0.6), value: showButtons)
                } else {
                    Button {
                        addCard(to: column)
                    } label: {
                        addLabel
                    }
                    .buttonStyle(.plain)
                    .opacity(showButtons ? 1 : 0)
                    .help("Nieuwe kaart in \(column.title)")
                    .accessibilityLabel("Nieuwe kaart in \(column.title)")
                }

                Menu {
                    Button("Naam wijzigen…") { columnRequest = .rename(column.id) }
                    Button("Icoon en kleur…") { columnRequest = .icon(column.id) }
                    Divider()
                    Button("Naar links") { moveColumn(column, by: -1) }
                        .disabled(columns.first == column)
                    Button("Naar rechts") { moveColumn(column, by: 1) }
                        .disabled(columns.last == column)
                    Divider()
                    Button("Kolom verwijderen…", role: .destructive) { columnRequest = .delete(column.id) }
                        .disabled(columnRecords.count <= 1)
                } label: {
                    // Het label ook op de inhoud: op het menu zelf viel het na een herteken terug op "More".
                    menuLabel.accessibilityLabel("Kolomopties voor \(column.title)")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .opacity(showButtons ? 1 : 0)
                .help("Kolom hernoemen of verwijderen")
                .accessibilityLabel("Kolomopties voor \(column.title)")
            }
            // Glas: de kolomnaam begint op de rand van de kaarten eronder.
            .padding(.horizontal, look == .principes || look == .drukproef || look == .karmijn ? 4 : (look == .glas ? 16 : 12))
            .padding(.top, look == .tischsuper ? 4 : (look == .puls ? 14 : (look == .glas ? 6 : 10)))
            .padding(.bottom, look == .tischsuper ? 14 : (look == .glas ? 0 : 6))
            .onHover { inside in
                if inside { hoveredColumn = column.id } else if hoveredColumn == column.id { hoveredColumn = nil }
            }

            if !themed {
                Rectangle().fill(ThingsColor.separator).frame(height: 1).padding(.horizontal, 12)
            }

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(columnItems) { item in
                        switch item {
                        case .card(let card):
                            cell(card, in: column)
                                .modifier(GlasSinkEffect(active: look == .glas))
                        case .placeholder:
                            RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous)
                                .strokeBorder(ThingsColor.accent.opacity(0.55),
                                              style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                .background(
                                    RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous)
                                        .fill(ThingsColor.accent.opacity(0.06))
                                )
                                .frame(height: drag.cardSize.height)
                                .padding(.bottom, DragCoordinator.cardSpacing)
                                .transition(.opacity)
                        }
                    }
                }
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: StackFrameKey.self, value: [column: geo.frame(in: .main)])
                    }
                )
                .animation(ThingsMotion.reorder, value: drag.target)
                .animation(ThingsMotion.reorder, value: columnItems.map(\.id))
                .padding(.horizontal, look == .principes || look == .drukproef || look == .karmijn ? 0 : (look == .tischsuper ? 8 : (look == .glas ? 16 : 10)))
                .padding(.top, look == .glas ? 10 : 8)
                .padding(.bottom, 4)
            }
            .scrollIndicators(.never)
            // Tischsuper: het kolomvlak begint onder de oranje balk.
            .background {
                if look == .tischsuper {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isTarget ? column.color.opacity(0.18) : ThingsColor.columnBackground)
                }
            }
        }
        .padding(.horizontal, look == .drukproef || look == .karmijn ? 14 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { ColumnSurface(isTarget: isTarget, targetColor: column.color, isFirst: columns.first == column) }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: ColumnFrameKey.self, value: [column: geo.frame(in: .main)])
            }
        )
        // Een mail (.eml, of een mail uit het Gmail-paneel) op een kolom slepen zet de kaart in die kolom.
        .onDrop(of: [.emailMessage, .fileURL, .gmailMessage], isTargeted: Binding(
            get: { dropTargetColumn == column },
            set: { targeted in
                if targeted { dropTargetColumn = column }
                else if dropTargetColumn == column { dropTargetColumn = nil }
            }
        )) { providers in
            if GmailDrop.accepts(providers) {
                return GmailDrop.handle(providers: providers, column: column, archive: false, context: context, appState: appState)
            }
            return MailImporter.handle(providers: providers, column: column, context: context, appState: appState)
        }
    }

    /// Plusknop in de kolomkop, in de vorm van het thema.
    private func addCard(to column: BoardColumn) {
        let card = BoardService.addCard(title: "", column: column, in: context)
        InlineEditing.pendingEditID = card.id
    }

    @ViewBuilder private var addLabel: some View {
        switch look {
        case .wandklok:
            // Grafiet rondje met een witte plus, zoals de knop op het horlogeblad.
            Image(systemName: "plus")
                .font(.werk(size: 10, weight: .bold))
                .foregroundStyle(ThingsColor.cardBackground)
                .frame(width: 20, height: 20)
                .background(Circle().fill(ThemeParts.graphite))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        case .tischsuper:
            // Zwart rondje zoals de knoppen op het RT 20-blad.
            Image(systemName: "plus")
                .font(.werk(size: 9, weight: .heavy))
                .foregroundStyle(Color.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color(hex: 0x111111)))
                .contentShape(Rectangle())
        case .rekenmachine:
            CalcKey(label: "+", size: 22)
                .contentShape(Rectangle())
        case .telemetrie:
            // Een plus tussen zoekerhoekjes, zoals de knoppen onder de grafieken.
            Image(systemName: "plus")
                .font(.werk(size: 10, weight: .semibold))
                .foregroundStyle(ThingsColor.running)
                .frame(width: 20, height: 20)
                .overlay(CornerBrackets(length: 4).stroke(ThingsColor.textSecondary, lineWidth: 1))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        case .puls:
            PulsCircleIcon(symbol: "plus", size: 22)
                .contentShape(Rectangle())
        case .viertakt:
            // Een vierkant zwart knopje, zoals PAUSE en de cameraknoppen.
            Image(systemName: "plus")
                .font(.werk(size: 9, weight: .heavy))
                .foregroundStyle(ThingsColor.window)
                .frame(width: 20, height: 20)
                .background(Rectangle().fill(ThingsColor.textPrimary))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        case .etiket:
            EtiketKey(symbol: "plus", size: 22)
        case .diskette:
            // Het vierkante vakje van een venster, met een plus erin.
            DisketteKey(symbol: "plus", size: 18)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        default:
            Image(systemName: "plus")
                .font(.werk(size: 11, weight: .semibold))
                .foregroundStyle(ThingsColor.accent)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
    }

    @ViewBuilder private var menuLabel: some View {
        if look == .tischsuper {
            Image(systemName: "equal")
                .font(.werk(size: 9, weight: .heavy))
                .foregroundStyle(Color.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color(hex: 0x111111)))
                .contentShape(Rectangle())
        } else {
            Image(systemName: "ellipsis")
                .font(.werk(size: 11, weight: .semibold))
                .foregroundStyle(ThingsColor.textSecondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
    }

    // MARK: Kolom verplaatsen

    private func columnMoveGesture(for column: BoardColumn) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .main)
            .updating($columnGestureActive) { _, state, _ in state = true }
            .onChanged { value in
                if movingColumn == nil {
                    // Niet tijdens het slepen van een kaart of het bewerken van tekst.
                    guard !drag.isDragging, InlineEditing.cardID == nil else { return }
                    moveFrames = Dictionary(uniqueKeysWithValues: drag.columnFrames.map { ($0.key.id, $0.value) })
                    guard moveFrames[column.id] != nil else { return }
                    movingColumn = column.id
                }
                guard movingColumn == column.id else { return }
                moveTranslation = value.translation.width
                moveTarget = targetIndex(for: column)
            }
            .onEnded { _ in
                guard movingColumn == column.id else { return }
                let target = moveTarget
                withAnimation(ThingsMotion.reorder) {
                    BoardService.moveColumn(key: column.id, toIndex: target, in: context)
                    resetColumnMove()
                }
            }
    }

    /// Positie onder de overige kolommen, uit het midden van de gesleepte kolom en de oorspronkelijke middens.
    private func targetIndex(for column: BoardColumn) -> Int {
        guard let own = moveFrames[column.id] else { return 0 }
        let others = columns.filter { $0.id != column.id }.compactMap { moveFrames[$0.id]?.midX }
        return ColumnOrdering.insertionIndex(draggedMidX: Double(own.midX + moveTranslation),
                                             otherMidXs: others.map(Double.init))
    }

    private func resetColumnMove() {
        movingColumn = nil
        moveTranslation = 0
        moveTarget = 0
        moveFrames = [:]
    }

    /// Aan welke kant van `column` de invoegmarkering staat tijdens het verplaatsen van een andere kolom.
    private func insertionEdge(for column: BoardColumn) -> HorizontalEdge? {
        guard let moving = movingColumn, moving != column.id,
              let from = columns.firstIndex(where: { $0.id == moving }), moveTarget != from else { return nil }
        let others = columns.filter { $0.id != moving }
        if moveTarget < others.count { return others[moveTarget].id == column.id ? .leading : nil }
        return others.last?.id == column.id ? .trailing : nil
    }

    /// Eén plek opschuiven via het menu (voor wie niet kan slepen).
    private func moveColumn(_ column: BoardColumn, by offset: Int) {
        guard let index = columns.firstIndex(of: column) else { return }
        BoardService.moveColumn(key: column.id, toIndex: index + offset, in: context)
    }

    // MARK: Kaart

    private func cell(_ card: TodoCard, in column: BoardColumn) -> some View {
        BoardCardCell(
            card: card,
            isTimerRunning: runningTodoIDs.contains(card.id),
            runningEntry: running.first { $0.todoID == card.id },
            onStartTimer: { TimerService.startTimer(for: card, in: context) },
            onEdit: { editing = card },
            onDelete: { BoardService.delete(card, in: context) }
        )
    }

    /// De kaart onder een punt (in "main"-coördinaten), alleen binnen het zichtbare deel van zijn kolom.
    private func card(at point: CGPoint) -> TodoCard? {
        cards.first { card in
            guard let frame = drag.cardFrames[card.id], frame.contains(point),
                  let column = drag.columnFrames[card.column] else { return false }
            return column.contains(point)
        }
    }

    private func currentOrder() -> [BoardColumn: [UUID]] {
        let columns = self.columns
        let grouped = BoardService.grouped(cards, into: columns)
        return Dictionary(uniqueKeysWithValues: columns.map { column in
            (column, (grouped[column.id] ?? []).map(\.id))
        })
    }
}

// MARK: - Kolomvlak

/// Het vlak achter een kolom, zoals het thema het tekent (Tischsuper tekent het onder de oranje balk zelf).
private struct ColumnSurface: View {
    let isTarget: Bool
    let targetColor: Color
    let isFirst: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let fill = isTarget ? targetColor.opacity(0.10) : ThingsColor.columnBackground
        switch ThemeStore.shared.look {
        case .standaard:
            RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous).fill(fill)
        case .glas:
            // Geen eigen vlak: het bord is één paneel (`GlasBoardPanel`); alleen een kolom waar iets boven hangt licht op.
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isTarget ? targetColor.opacity(0.10) : Color.clear)
                .padding(6)
        case .wandklok:
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(ThingsColor.separator.opacity(0.6), lineWidth: 1))
        case .sneeuwwitje:
            // Glas: licht, met een witte rand, een zachte schaduw en de glans van het deksel.
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(fill.opacity(0.75))
                .overlay(LidSheen().clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(scheme == .dark ? 0.08 : 0.85), lineWidth: 1))
                .shadow(color: ThingsColor.cardShadow, radius: 14, y: 6)
        case .rekenmachine:
            // Verzonken: een binnenschaduw langs de bovenrand.
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            shape.fill(fill)
                .overlay(shape.stroke(Color.black.opacity(scheme == .dark ? 0.55 : 0.18), lineWidth: 3)
                    .blur(radius: 2)
                    .offset(y: 1.5)
                    .mask(shape))
        case .tischsuper:
            Color.clear
        case .principes, .spark:
            RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous)
                .fill(isTarget ? targetColor.opacity(0.10) : Color.clear)
        case .telemetrie:
            // Een paneel met een afgesneden hoek en een haarlijn erom, zoals de vlakken van een besturingsscherm.
            let panel = ChamferedRect(cut: 14)
            panel.fill(fill)
                .overlay(panel.strokeBorder(isTarget ? ThingsColor.running : ThingsColor.separator, lineWidth: 1))
        case .puls:
            // Een tegel, zoals de vlakken van een dagoverzicht.
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(fill)
        case .viertakt:
            // Geen vlak: de witte kaarten liggen los op het studiogrijs.
            RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous)
                .fill(isTarget ? targetColor.opacity(0.10) : Color.clear)
        case .etiket:
            // Recht met een dunne rand.
            Rectangle().fill(fill)
                .overlay(Rectangle().strokeBorder(isTarget ? targetColor : ThingsColor.separator, lineWidth: 1))
        case .diskette:
            // Een platina vlak met een dunne rand, zoals de kast om het scherm.
            let panel = RoundedRectangle(cornerRadius: 8, style: .continuous)
            panel.fill(fill)
                .overlay(panel.strokeBorder(isTarget ? targetColor : ThingsColor.separator, lineWidth: 1))
        case .drukproef, .karmijn:
            // Geen vlak: een haarlijn tussen de kolommen.
            HStack(spacing: 0) {
                Rectangle().fill(ThingsColor.separator).frame(width: 1).opacity(isFirst ? 0 : 1)
                Rectangle().fill(isTarget ? targetColor.opacity(0.08) : Color.clear)
            }
        }
    }
}

// MARK: - Kaartcel met sleepgebaar

private struct BoardCardCell: View {
    let card: TodoCard
    let isTimerRunning: Bool
    let runningEntry: TimeEntry?
    let onStartTimer: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(DragCoordinator.self) private var drag
    @Environment(AppState.self) private var appState
    @State private var popScale: CGFloat = 1
    @State private var highlight = false

    var body: some View {
        CardView(card: card, isTimerRunning: isTimerRunning, runningEntry: runningEntry, isEditable: true,
                 onStartTimer: {
                     onStartTimer()
                     appState.showToast("Timer gestart: \(card.title)")
                 },
                 onOpen: onEdit)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: CardFrameKey.self, value: [card.id: geo.frame(in: .main)])
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: ThingsMetrics.cardRadius, style: .continuous)
                .fill(ThingsColor.accent.opacity(highlight ? 0.22 : 0))
                .allowsHitTesting(false)
        )
        .scaleEffect(popScale)
        .padding(.bottom, DragCoordinator.cardSpacing)
        .transition(.asymmetric(insertion: insertion, removal: .opacity))
        .contextMenu {
            Button("Openen…", action: onEdit)
            Button("Afronden") {
                BoardService.complete(card, in: context)
                appState.showToast("\"\(card.title)\" afgerond")
            }
            Button("Verwijderen", role: .destructive, action: onDelete)
        }
        .onChange(of: drag.popID) { _, new in
            if new == card.id { runPop() }
        }
        .onAppear {
            if drag.popID == card.id { runPop() }
            // Nieuwe kaart (snelle invoer of mail): korte highlight na het inschuiven.
            if Date().timeIntervalSince(card.createdAt) < 1.5 {
                highlight = true
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(80))
                    withAnimation(.easeOut(duration: 1.0)) { highlight = false }
                }
            }
        }
    }

    /// Glas: een kaart van het plusje (die meteen in bewerkmodus opent) bolt op uit de hoek van de knop.
    private var insertion: AnyTransition {
        guard ThemeStore.shared.look == .glas, InlineEditing.pendingEditID == card.id else {
            return .move(edge: .top).combined(with: .opacity)
        }
        return .scale(scale: 0.2, anchor: .topTrailing).combined(with: .opacity)
            .animation(.spring(response: 0.45, dampingFraction: 0.62))
    }

    /// Kleine "pop" na het neerzetten: schaal 1,03 → 0,97 → 1.
    private func runPop() {
        Task { @MainActor in
            withAnimation(.easeOut(duration: 0.08)) { popScale = 1.03 }
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.easeInOut(duration: 0.08)) { popScale = 0.97 }
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.spring(response: 0.2, dampingFraction: 0.6)) { popScale = 1 }
            if drag.popID == card.id { drag.popID = nil }
        }
    }
}

// MARK: - Zwevende kaart

/// De gesleepte kaart, boven alle panelen getekend.
struct DragOverlay: View {
    @Environment(DragCoordinator.self) private var drag

    private var landingAnimation: Animation? {
        guard drag.phase == .landing else { return nil }
        // Naar de agenda: kleiner wordend erin; naar het board: licht doorverend naar de placeholder.
        return drag.region == .agenda ? .easeIn(duration: 0.2) : .spring(response: 0.22, dampingFraction: 0.72)
    }

    var body: some View {
        if drag.isDragging, let card = drag.card {
            CardView(card: card)
                .frame(width: drag.cardSize.width)
                .shadow(color: .black.opacity(0.28), radius: 16, x: 0, y: 10)
                .scaleEffect(drag.overlayScale)
                .animation(.easeOut(duration: 0.15), value: drag.overlayScale)
                .rotationEffect(.degrees(drag.tilt))
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: drag.tilt)
                .opacity(drag.overlayOpacity)
                .animation(.easeIn(duration: 0.2), value: drag.overlayOpacity)
                .offset(x: drag.overlayOrigin.x, y: drag.overlayOrigin.y)
                // Tijdens het slepen volgt de kaart de cursor exact; alleen bij het landen animeren.
                .animation(landingAnimation, value: drag.overlayOrigin)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Glas: het hele bord als één paneel (mat glas boven een verloop of afbeelding) met één raster, en onderaan een zachte
/// schaduw: de rand waar kaarten onder wegzakken.
private struct GlasBoardPanel: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { g in
            WindowGradient.paneBackground(ThingsColor.columnBackground)
                .overlay { GlassSpanGrid(size: g.size, color: GlassPalette(dark: scheme == .dark).gridLine) }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(scheme == .dark ? 0.3 : 0.07)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 28)
                }
        }
        .allowsHitTesting(false)
    }
}

/// Glas: een kaart die de onderrand van het bord raakt, zakt erin weg: kleiner, vager en dieper naarmate hij verder
/// onder de rand ligt.
private struct GlasSinkEffect: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.visualEffect { effect, proxy in
                let frame = proxy.frame(in: .scrollView)
                let visible = proxy.bounds(of: .scrollView)?.height ?? .infinity
                // 0 zolang de kaart boven de rand blijft, 1 als hij er (bijna) helemaal onder zit.
                let depth = min(1, max(0, (frame.maxY - visible + 8) / max(1, frame.height)))
                return effect
                    .scaleEffect(1 - 0.06 * depth, anchor: .top)
                    .offset(y: 6 * depth)
                    .brightness(-0.06 * depth)
                    .opacity(1 - 0.35 * depth)
            }
        } else {
            content
        }
    }
}
