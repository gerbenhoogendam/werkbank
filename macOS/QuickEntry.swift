import AppKit
import KeyboardShortcuts
import SwiftData
import SwiftUI
import WerkbankCore

extension KeyboardShortcuts.Name {
    /// Globale sneltoets voor snelle invoer (standaard ⌥⌘T, aanpasbaar in Instellingen).
    static let quickEntry = Self("quickEntry", default: .init(.t, modifiers: [.option, .command]))
    /// Tweede sneltoets voor hetzelfde paneel (standaard F16, bijvoorbeeld op een extra toets of Stream Deck).
    static let quickEntryAlt = Self("quickEntryAlt", default: .init(.f16))
    /// Inspreken: ingedrukt houden, loslaten is klaar (standaard F17).
    static let dictate = Self("dictate", default: .init(.f17))
    /// Een verbetering voor een volgende build inspreken: ingedrukt houden, loslaten is klaar (standaard F18).
    static let dictateFeedback = Self("dictateFeedback", default: .init(.f18))
}

/// Losgehaald (met het greepje of ⌘O): het paneel blijft dan staan als je elders klikt, tot Esc, ✕ of schrijven.
@MainActor @Observable
final class QuickEntryState {
    var detached = false
}

/// Zwevend invoerpaneel in Spotlight-stijl, boven alle apps.
private final class QuickEntryPanel: NSPanel {
    var state: QuickEntryState?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { QuickEntryController.shared.hide() }

    /// Klikken buiten het paneel sluit het, behalve als het losgehaald is.
    override func resignKey() {
        super.resignKey()
        if state?.detached != true { orderOut(nil) }
    }

    /// ⌘O haalt het paneel los. Hier en niet als knop: het venster krijgt de toets vóór het menu, waar ⌘O de mail in
    /// een eigen venster opent.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "o" {
            state?.detached = true
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class QuickEntryController {
    static let shared = QuickEntryController()

    private var panel: QuickEntryPanel?
    private let state = QuickEntryState()
    private static let width: CGFloat = 580

    /// Losgehaald en ergens achter een ander venster: naar voren halen in plaats van sluiten.
    func toggle() {
        guard let panel, panel.isVisible else { return show() }
        if state.detached, !panel.isKeyWindow { panel.makeKeyAndOrderFront(nil) } else { hide() }
    }

    func hide() {
        panel?.orderOut(nil)
        state.detached = false
    }

    /// `dictation`: ingesproken (F17); Tijd schrijven staat dan al ingevuld. `task`: meteen op Taak (plusmenu).
    func show(dictation: DictatedTimeEntry? = nil, task: Bool = false) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        state.detached = false
        panel.state = state

        // Verse weergave bij elke keer, zodat de velden leeg zijn en direct focus krijgen.
        let root = QuickEntryView(dictation: dictation, startWithTask: task, state: state,
                                  onClose: { [weak self] in self?.hide() },
                                  onResize: { [weak self] height in self?.resize(to: height) })
            .environment(AppState.shared)
            .modelContainer(Persistence.container)
        panel.contentView = NSHostingView(rootView: root)

        let height: CGFloat = 360   // eerste schatting; de weergave meldt daarna de echte hoogte
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let top = visible.maxY - visible.height * 0.22
            panel.setFrame(NSRect(x: visible.midX - Self.width / 2, y: top - height, width: Self.width, height: height),
                           display: true)
        }
        panel.makeKeyAndOrderFront(nil)
    }

    /// Nieuwe hoogte met de bovenrand op zijn plek (het paneel groeit naar beneden).
    private func resize(to height: CGFloat) {
        guard let panel, height > 0, abs(panel.frame.height - height) > 0.5 else { return }
        var frame = panel.frame
        let top = frame.maxY
        frame.size.height = height
        frame.origin.y = top - height
        panel.setFrame(frame, display: true)
    }

    private func makePanel() -> QuickEntryPanel {
        let panel = QuickEntryPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 360),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        return panel
    }
}

private struct QuickEntryHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Snelle invoer (⌥⌘T): standaard tijd schrijven (klant, case, uitgevoerd, tijd); als tweede een nieuwe taak in de Inbox.
struct QuickEntryView: View {
    var dictation: DictatedTimeEntry?
    var startWithTask = false
    var state = QuickEntryState()
    let onClose: () -> Void
    let onResize: (CGFloat) -> Void

    private enum Mode: Hashable { case time, task }

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @State private var mode: Mode = .time
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Klantversie: alleen een taak (geen tijd schrijven).
            if !Klantversie.aan {
                HStack {
                    if ThemeStore.shared.look == .glas {
                        GlassTabs(options: [(Mode.time, "Tijd schrijven"), (Mode.task, "Taak")], selection: $mode, size: .md)
                            .fixedSize()
                            .glassSurface(ThemeStore.shared.rgb(.surface))
                    } else {
                        Picker("Soort", selection: $mode) {
                            Text("Tijd schrijven").tag(Mode.time)
                            Text("Taak").tag(Mode.task)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                    Spacer()
                    closeButton
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, mode == .time ? 6 : 0)
            }

            switch mode {
            case .time:
                SupportEntryView(autofocusClient: true, dictation: dictation, onFinished: onClose)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            case .task:
                taskField
            }
        }
        .frame(width: 580)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: ThemeStore.shared.look == .glas ? 22 : 14, style: .continuous)
                .fill(ThingsColor.backgroundContent)
        )
        .overlay(
            RoundedRectangle(cornerRadius: ThemeStore.shared.look == .glas ? 22 : 14, style: .continuous)
                .strokeBorder(ThingsColor.separator, lineWidth: 1)
        )
        .background(GeometryReader { geo in
            Color.clear.preference(key: QuickEntryHeightKey.self, value: geo.size.height)
        })
        .overlay(alignment: .top) {
            QuickEntryGrip { state.detached = true }
                .help("Slepen om los te halen (⌘O)")
        }
        .onPreferenceChange(QuickEntryHeightKey.self) { onResize($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { if startWithTask || Klantversie.aan { mode = .task } }
        .onChange(of: mode) { _, new in
            if new == .task {
                Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    focused = true
                }
            }
        }
        .onExitCommand(perform: onClose)
    }

    private var taskField: some View {
        HStack(spacing: 12) {
            Image(systemName: BoardColumn.inbox.symbol)
                .font(.werk(size: 20))
                .foregroundStyle(BoardColumn.inbox.color)
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.werk(size: 20))
                .foregroundStyle(ThingsColor.textPrimary)
                .focused($focused)
                .onSubmit(submit)
            // Klantversie: geen rij met tabbladen, dus het kruisje hier.
            if Klantversie.aan { closeButton }
        }
        .padding(.horizontal, 18)
        .frame(height: 64)
    }

    /// Losgehaald: een kruisje om te sluiten (het paneel gaat niet meer dicht als je ernaast klikt).
    @ViewBuilder private var closeButton: some View {
        if state.detached {
            ABRoundButton(systemImage: "xmark", size: 30, help: "Sluiten (esc)", action: onClose)
        }
    }

    /// Enter: nieuwe kaart bovenaan de Inbox. `#woord` wordt het klantlabel.
    private func submit() {
        guard BoardService.addQuickEntry(text, in: context) != nil else { return }
        appState.announce("Toegevoegd aan Inbox")
        text = ""
        onClose()
    }
}

/// Het greepje bovenaan het paneel: slepen haalt het los en zet het waar je wilt.
private struct QuickEntryGrip: View {
    let onDetach: () -> Void

    var body: some View {
        Capsule()
            .fill(ThingsColor.textSecondary.opacity(0.35))
            .frame(width: 36, height: 5)
            .frame(width: 96, height: 14)
            .overlay(GripArea(onDetach: onDetach))
            .accessibilityLabel("Loshalen")
    }

    private struct GripArea: NSViewRepresentable {
        let onDetach: () -> Void

        func makeNSView(context: Context) -> GripView { GripView() }

        func updateNSView(_ view: GripView, context: Context) { view.onDetach = onDetach }

        final class GripView: NSView {
            var onDetach: (() -> Void)?
            override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
            override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
            override func mouseDown(with event: NSEvent) {
                onDetach?()
                window?.performDrag(with: event)
            }
        }
    }
}
