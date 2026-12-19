import AppKit
import SwiftUI

// MARK: - Toetsen

/// Pijltjes, Tab, ↩, ⌘↩, Esc en Backspace (in een leeg veld) terwijl het zoekveld of de zoekmodus open is. Via een
/// lokale monitor: een tekstveld slikt pijltjes en ↩ anders zelf in.
@MainActor
final class SearchKeys {
    static let shared = SearchKeys()
    private var monitor: Any?

    func update(active: Bool) {
        if active, monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                SearchKeys.handle(event) ? nil : event
            }
        } else if !active, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    /// Het tekstveld met de focus bevat precies de zoektekst: dan is het het zoekveld.
    private static func isTypingInSearch(_ store: SearchStore) -> Bool {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        return !store.text.isEmpty && editor.string == store.text
    }

    private static func handle(_ event: NSEvent) -> Bool {
        let store = SearchStore.shared
        // Alleen als je in het zoekveld typt (of de zoekmodus open is): elders blijven pijltjes en ↩ van wie ze zijn.
        guard store.modeOpen || store.fieldActive || isTypingInSearch(store) else { return false }
        let command = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 125: store.moveSelection(1); return true            // ↓
        case 126: store.moveSelection(-1); return true           // ↑
        case 48:                                                 // Tab: de klantsuggestie, anders volgend onderdeel (⇧Tab vorig)
            let shift = event.modifierFlags.contains(.shift)
            // Eerst een getypt "-woord": dat wordt een chip (net als met een spatie).
            if !shift, store.acceptExclusion() { store.focusField(); return true }
            if shift || !store.acceptSuggestion() { store.cycleSection(shift ? -1 : 1) }
            store.focusField()
            return true
        case 53: store.cancel(); return true                     // Esc
        case 36, 76:                                             // ↩ (na "-woord": eerst de chip)
            if !command, store.acceptExclusion() { return true }
            if command {
                store.mailOnly ? store.openInMailMode() : store.openMode()
            } else if let hit = store.selectedHit {
                // Met ↑↓ gekozen: die treffer openen.
                store.open(hit)
            } else if !store.modeOpen, store.isSearching {
                // Niets gekozen: gewoon zoeken op wat er staat (de zoekmodus met alle treffers).
                store.openMode()
            }
            return true
        case 49:                                                 // Spatie: na "-woord" een chip, na een klantnaam de klant
            return !command && (store.acceptExclusion() || store.acceptClient(prefixOnly: true))
        case 51:                                                 // Backspace: in een leeg veld het laatste min-woord, de soort, de klant
            guard store.text.isEmpty else { return false }
            if !store.excluded.isEmpty {
                store.excluded.removeLast()
            } else if store.mailOnly || store.filter != nil {
                store.mailOnly = false
                store.filter = nil
            } else if store.client != nil {
                store.client = nil
            } else {
                return false
            }
            return true
        default:
            return false
        }
    }
}

// MARK: - Glas

/// Glas: wit glas met een lichtrand (of getint, `tint`), in andere thema's een kaart met een dunne rand. Voor het
/// zoekveld en de knoppen van de mailmodus.
struct GlasSheen<S: InsettableShape>: View {
    let shape: S
    var raised = true
    var tint: Color? = nil
    /// Een knop: onder de muis iets lichter en hoger (vlakken waar je niet op klikt reageren niet).
    var interactive = false
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false

    var body: some View {
        // Onder de muis zwelt het glas iets op; wit glas wordt een tikje grijzer (lichter valt op wit papier weg).
        sheen
            .overlay(shape.fill(tint == nil && scheme != .dark ? Color.black.opacity(hovered ? 0.05 : 0) : Color.clear))
            .brightness(hovered && (tint != nil || scheme == .dark) ? 0.06 : 0)
            .scaleEffect(hovered ? 1.04 : 1)
            .hoverArea { inside in
                guard interactive else { return }
                withAnimation(.easeOut(duration: 0.15)) { hovered = inside }
            }
    }

    @ViewBuilder private var sheen: some View {
        if let tint, ThemeStore.shared.look == .glas {
            shape.fill(tint)
                .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .center)))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
                .shadow(color: tint.opacity(raised ? 0.35 : 0), radius: 8, y: 4)
        } else if ThemeStore.shared.look == .glas {
            let dark = scheme == .dark
            shape.fill(LinearGradient(colors: dark ? [.white.opacity(0.14), .white.opacity(0.06)] : [.white.opacity(0.95), .white.opacity(0.75)],
                                      startPoint: .top, endPoint: .bottom))
                .background(shape.fill(.ultraThinMaterial))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.25 : 1), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
                .overlay(shape.stroke(Color.black.opacity(dark ? 0.6 : 0.12), lineWidth: 0.5))
                .shadow(color: .black.opacity(raised ? (dark ? 0.5 : 0.16) : 0), radius: 10, y: 5)
        } else {
            shape.fill(ThingsColor.cardBackground)
                .overlay(shape.strokeBorder(ThingsColor.separator, lineWidth: 1))
                .shadow(color: ThingsColor.cardShadow.opacity(raised ? 1 : 0), radius: 8, y: 3)
        }
    }
}

/// Het tegeltje met het SF Symbol van een soort, in zijn tint.
struct SearchKindIcon: View {
    let kind: SearchKind
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(kind.tint)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(kind.tint.opacity(0.14)))
            .accessibilityHidden(true)
    }
}

// MARK: - Veld in de balk

/// Het zoekveld midden in de balk. Klikken en typen: de lijst eronder (`SearchDropdown`). Leeg met de muis erop
/// komen de soorten eruit als druppels; een druppel zoekt alleen in die soort.
struct ToolbarSearchField: View {
    @FocusState private var focused: Bool
    @State private var hover = false
    @State private var drops = false

    var body: some View {
        @Bindable var store = SearchStore.shared
        HStack(spacing: 8) {
            SearchFieldRow(text: $store.text, focused: $focused, size: 13)
                .frame(width: focused || !store.text.isEmpty ? 440 : 300, height: 30)
                .background(GlasSheen(shape: Capsule(), raised: false, interactive: true))
                .contentShape(Capsule())
                .onTapGesture { focused = true }
            if drops && store.text.isEmpty && !focused {
                ForEach([SearchKind.task, .contact, .mail, .time]) { kind in
                    Button {
                        if kind == .mail { store.mailOnly = true } else { store.filter = kind }
                        focused = true
                    } label: {
                        Image(systemName: kind.symbol)
                            .font(.werk(size: 12, weight: .semibold))
                            .foregroundStyle(ThingsColor.textSecondary)
                            .frame(width: 28, height: 28)
                            .background(GlasSheen(shape: Circle(), raised: false, interactive: true))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Zoeken in \(kind.plural)")
                    .transition(.scale(scale: 0.3, anchor: .leading).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: focused)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: drops)
        .onHover { hover = $0 }
        .task(id: hover) {
            if hover {
                try? await Task.sleep(for: .seconds(1.2))
                if !Task.isCancelled { drops = true }
            } else {
                try? await Task.sleep(for: .seconds(0.6))
                if !Task.isCancelled { drops = false }
            }
        }
        .onChange(of: focused) { _, now in
            if now {
                store.fieldActive = true
            } else {
                // Even wachten: een klik in de lijst haalt de focus weg voordat hij aankomt.
                Task { try? await Task.sleep(for: .milliseconds(250)); if !focused { store.fieldActive = false } }
            }
        }
        .onChange(of: store.focusRequest) { _, _ in if !store.modeOpen { focused = true } }
        .onChange(of: store.fieldActive) { _, active in if !active { focused = false } }
    }
}

/// Vergrootglas, Mail-label en het tekstveld; gedeeld door de balk en de zoekmodus.
private struct SearchFieldRow: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let size: CGFloat

    var body: some View {
        let store = SearchStore.shared
        HStack(spacing: size * 0.6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(ThingsColor.textSecondary)
            if let client = store.client {
                HStack(spacing: 5) {
                    ClientLogo(name: client.name, size: size * 0.9)
                    Text(client.name).font(.werk(size: size * 0.9, weight: .semibold)).lineLimit(1)
                }
                .foregroundStyle(ThingsColor.textPrimary)
                .padding(.horizontal, 8)
                .frame(height: size * 1.6)
                .background(Capsule().fill(ThingsColor.accent.opacity(0.14)))
                .fixedSize()
            }
            if store.mailOnly || store.filter != nil {
                let kind = store.mailOnly ? SearchKind.mail : store.filter!
                HStack(spacing: 4) {
                    Image(systemName: kind.symbol).font(.system(size: size * 0.8, weight: .semibold))
                    Text(kind.plural).font(.werk(size: size * 0.9, weight: .semibold))
                }
                .foregroundStyle(kind.tint)
                .padding(.horizontal, 8)
                .frame(height: size * 1.6)
                .background(Capsule().fill(kind.tint.opacity(0.14)))
            }
            ForEach(store.excluded, id: \.self) { word in
                HStack(spacing: 4) {
                    (Text("zonder ").font(.werk(size: size * 0.9)) + Text(word).font(.werk(size: size * 0.9, weight: .semibold)))
                        .lineLimit(1)
                    Button { store.excluded.removeAll { $0 == word } } label: {
                        Image(systemName: "xmark").font(.system(size: size * 0.6, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .iconHover()
                    .accessibilityLabel("Zonder \(word) weghalen")
                }
                .foregroundStyle(ThingsColor.deadline)
                .padding(.horizontal, 8)
                .frame(height: size * 1.6)
                .background(Capsule().fill(ThingsColor.deadline.opacity(0.12)))
                .fixedSize()
            }
            TextField("Zoeken", text: $text)
                .textFieldStyle(.plain)
                .font(size > 16 ? .geist(size, .medium) : .werk(size: size))
                .focused(focused)
                .accessibilityLabel("Zoeken")
            // Eén kruisje wist alles: de tekst, de gekozen soort en Mail.
            if !text.isEmpty || store.mailOnly || store.filter != nil || store.client != nil || !store.excluded.isEmpty {
                Button { store.clear() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(ThingsColor.textTertiary)
                }
                .buttonStyle(.plain)
                .iconHover()
                .accessibilityLabel("Zoektekst wissen")
            }
        }
        .padding(.horizontal, size * 0.9)
    }
}

// MARK: - Lijst onder het veld

struct SearchDropdown: View {
    var body: some View {
        let store = SearchStore.shared
        let hits = Array(store.hits.prefix(8))
        VStack(alignment: .leading, spacing: 2) {
            ClientSuggestions()
            SearchChips(counts: false)
                .padding(.bottom, 4)
            if hits.isEmpty {
                Text(store.mailLoading ? "Zoeken…" : "Niets gevonden")
                    .font(.werk(size: 13))
                    .foregroundStyle(ThingsColor.textTertiary)
                    .padding(10)
            }
            ForEach(hits) { hit in
                SearchHitRow(hit: hit, selected: hit.id == (store.selection ?? store.hovered))
            }
            SearchKeyFooter()
        }
        .padding(8)
        .frame(width: 640, alignment: .leading)
        .background(GlasSheen(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)))
    }
}

/// Alles en de soorten; in de zoekmodus met aantallen. Met Mail alleen: geen chips.
private struct SearchChips: View {
    let counts: Bool

    var body: some View {
        @Bindable var store = SearchStore.shared
        if store.mailOnly {
            HStack(spacing: 6) {
                ForEach(SearchStore.MailDirection.allCases, id: \.self) { direction in
                    let (title, symbol): (String, String?) = switch direction {
                    case .all: ("Alles", nil)
                    case .from: ("Van", "arrow.down.left")
                    case .to: ("Naar", "arrow.up.right")
                    }
                    chip(title: title, symbol: symbol, on: store.mailDirection == direction) { store.mailDirection = direction }
                }
                // De mailboxen om in te zoeken (aan = erin zoeken); de laatste gaat niet uit.
                let mailboxes = GmailSession.shared.accounts
                if mailboxes.count > 1 {
                    Rectangle().fill(ThingsColor.separator).frame(width: 1, height: 16).padding(.horizontal, 4)
                    ForEach(mailboxes, id: \.self) { mailbox in
                        let on = !store.mailboxesOff.contains(mailbox)
                        chip(title: GmailSession.shared.displayName(mailbox), symbol: on ? "checkmark" : nil, on: on) {
                            if on {
                                if store.mailboxesOff.count < mailboxes.count - 1 { store.mailboxesOff.insert(mailbox) }
                            } else {
                                store.mailboxesOff.remove(mailbox)
                            }
                        }
                    }
                }
            }
        } else {
            // Past het niet (smal veld, alle soorten), dan zonder iconen.
            ViewThatFits(in: .horizontal) {
                kindChips(symbols: true)
                kindChips(symbols: false)
            }
        }
    }

    private func kindChips(symbols: Bool) -> some View {
        let store = SearchStore.shared
        return HStack(spacing: 6) {
            chip(title: counts ? "Alles \(store.totalCount)" : "Alles", symbol: nil, on: store.filter == nil) {
                store.filter = nil
            }
            // Klantversie: geen tijd schrijven en geen tijdlijn, dus die filters niet.
            ForEach(SearchKind.allCases.filter { !Klantversie.aan || ($0 != .time && $0 != .timeline) }) { kind in
                let n = store.count(kind)
                if !counts || n > 0 {
                    chip(title: counts ? "\(kind.plural) \(n)" : kind.plural, symbol: symbols ? kind.symbol : nil,
                         on: store.filter == kind) {
                        if kind == .mail { store.mailOnly = true } else { store.filter = store.filter == kind ? nil : kind }
                    }
                }
            }
        }
    }

    private func chip(title: String, symbol: String?, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
                Text(title).font(.werk(size: 12, weight: .medium)).monospacedDigit()
            }
            .foregroundStyle(on ? ThingsColor.onAccent : ThingsColor.textSecondary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .fixedSize()
            .background(Capsule().fill(on ? ThingsColor.accent : ThingsColor.textPrimary.opacity(0.05)))
            .overlay(Capsule().strokeBorder(on ? Color.clear : ThingsColor.separator, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }
}

/// Klanten bij het eerste woord: Tab of een spatie neemt de eerste, klikken een andere.
private struct ClientSuggestions: View {
    var big = false

    var body: some View {
        let store = SearchStore.shared
        let colleagues = store.colleagueSuggestions
        let list = store.clientSuggestions
        if !list.isEmpty || !colleagues.isEmpty {
            HStack(spacing: 6) {
                ForEach(Array(colleagues.enumerated()), id: \.element) { index, address in
                    Button {
                        store.text = address
                        store.focusField()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "person.crop.circle").font(.werk(size: big ? 15 : 13))
                            Text(address).font(.werk(size: big ? 14 : 12.5, weight: .semibold)).lineLimit(1)
                        }
                        .foregroundStyle(ThingsColor.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: big ? 32 : 26)
                        .fixedSize()
                        .background(Capsule().fill(index == 0 ? ThingsColor.accent.opacity(0.14) : ThingsColor.textPrimary.opacity(0.05)))
                        .overlay(Capsule().strokeBorder(index == 0 ? ThingsColor.accent.opacity(0.6) : ThingsColor.separator,
                                                        lineWidth: index == 0 ? 1 : 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Collega \(address)")
                }
                ForEach(Array(list.enumerated()), id: \.element) { index, record in
                    Button {
                        store.text = ""
                        store.client = record
                        store.focusField()
                    } label: {
                        HStack(spacing: 6) {
                            ClientLogo(name: record.name, size: big ? 18 : 15)
                            Text(record.name).font(.werk(size: big ? 14 : 12.5, weight: .semibold)).lineLimit(1)
                        }
                        .foregroundStyle(ThingsColor.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: big ? 32 : 26)
                        .fixedSize()
                        .background(Capsule().fill((colleagues.isEmpty && index == 0) ? ThingsColor.accent.opacity(0.14) : ThingsColor.textPrimary.opacity(0.05)))
                        .overlay(Capsule().strokeBorder((colleagues.isEmpty && index == 0) ? ThingsColor.accent.opacity(0.6) : ThingsColor.separator,
                                                        lineWidth: (colleagues.isEmpty && index == 0) ? 1 : 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Klant \(record.name)")
                }
            }
            .padding(.bottom, big ? 0 : 6)
        }
    }
}

private struct SearchHitRow: View {
    let hit: SearchHit
    let selected: Bool
    var compact = false

    var body: some View {
        Button { SearchStore.shared.open(hit) } label: {
            HStack(spacing: 11) {
                if !compact { SearchKindIcon(kind: hit.kind) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(hit.title)
                        .font(.werk(size: 13.5, weight: .medium))
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(1)
                    if !hit.detail.isEmpty {
                        Text(hit.detail)
                            .font(.werk(size: 12))
                            .foregroundStyle(ThingsColor.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text(hit.trailing ?? (compact ? "" : hit.kind.singular))
                    .font(.werk(size: 12))
                    .foregroundStyle(ThingsColor.textTertiary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(selected ? ThingsColor.accent.opacity(0.12) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            let store = SearchStore.shared
            if inside { store.hovered = hit.id } else if store.hovered == hit.id { store.hovered = nil }
        }
        .accessibilityLabel("\(hit.kind.singular): \(hit.title), \(hit.detail)")
    }
}

private struct SearchKeyFooter: View {
    var big = false

    var body: some View {
        let store = SearchStore.shared
        HStack(spacing: 6) {
            Spacer()
            key("⇥", !store.colleagueSuggestions.isEmpty ? "Collega" : store.clientSuggestions.isEmpty ? "Volgend onderdeel" : "Klant") {
                if !store.acceptSuggestion() { store.cycleSection(1) }
                store.focusField()
            }
            if let hit = store.selectedHit {
                key("↩", "Openen") { store.open(hit) }
            } else if !big {
                key("↩", "Zoeken") { store.openMode() }
            }
            if !big {
                key("⌘↩", store.mailOnly ? "In de mailmodus" : "Alles in de zoekmodus") {
                    store.mailOnly ? store.openInMailMode() : store.openMode()
                }
            }
            if big { key("esc", "Terug") { store.cancel() } }
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
    }

    /// Een toets met wat hij doet; ook aan te klikken (hetzelfde als de toets), met een waas onder de muis.
    private func key(_ k: String, _ label: String, action: @escaping () -> Void) -> some View {
        SearchKeyButton(key: k, label: label, action: action)
    }
}

private struct SearchKeyButton: View {
    let key: String
    let label: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(key)
                    .font(.geistMono(11, .medium))
                    .padding(.horizontal, 5)
                    .frame(height: 18)
                    .background(RoundedRectangle(cornerRadius: 5).fill(ThingsColor.textPrimary.opacity(hover ? 0.1 : 0.06)))
                Text(label).font(.werk(size: 12))
            }
            .foregroundStyle(hover ? ThingsColor.textPrimary : ThingsColor.textSecondary)
            .padding(.leading, 4)
            .padding(.trailing, 9)
            .frame(height: 26)
            .background(Capsule().fill(ThingsColor.textPrimary.opacity(hover ? 0.07 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(.easeOut(duration: 0.12)) { hover = inside } }
    }
}

// MARK: - Zoekmodus

/// Over het hele venster: matglas, het veld groot bovenin, de treffers in secties over de volle breedte.
struct SearchModeView: View {
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var store = SearchStore.shared
        let hits = store.hits
        let selected = store.selection ?? store.hovered
        ZStack(alignment: .top) {
            Rectangle().fill(.regularMaterial)
                .overlay(ThingsColor.backgroundContent.opacity(0.35))
                .ignoresSafeArea()
                .onTapGesture { store.closeMode() }
            VStack(spacing: 16) {
                SearchFieldRow(text: $store.text, focused: $focused, size: 22)
                    .frame(width: 760, height: 56)
                    .background(GlasSheen(shape: Capsule()))
                ClientSuggestions(big: true)
                if store.isSearching { SearchChips(counts: true) }
                ScrollView {
                    if store.mailOnly || store.filter != nil {
                        let kind = store.mailOnly ? SearchKind.mail : store.filter!
                        // Mail: alles, en onderaan zoekt Gmail verder.
                        section(kind, hits: hits, selected: selected, limit: kind == .mail || kind == .event ? .max : 60)
                            .frame(maxWidth: 820)
                    } else {
                        // Alleen soorten met treffers, om en om over drie kolommen: geen gaten.
                        let kinds: [SearchKind] = [.contact, .task, .mail, .time, .subtask, .event, .timeline].filter { kind in
                            hits.contains { $0.kind == kind } || (kind == .mail && store.mailLoading)
                        }
                        HStack(alignment: .top, spacing: 22) {
                            ForEach(0..<3, id: \.self) { index in
                                column(kinds.enumerated().filter { $0.offset % 3 == index }.map(\.element),
                                       hits: hits, selected: selected)
                            }
                        }
                    }
                }
                // Ruimte binnen de scrollweergave, anders snijdt die de schaduwen van de kaarten recht af.
                .contentMargins(.horizontal, 24, for: .scrollContent)
                .contentMargins(.bottom, 24, for: .scrollContent)
                .padding(.horizontal, -24)
                .scrollIndicators(.never)
                SearchKeyFooter(big: true)
                    .frame(maxWidth: 760)
                    .padding(.bottom, 14)
            }
            .padding(.top, 36)
            .padding(.horizontal, 40)
        }
        .onAppear { focused = true }
        .onChange(of: store.focusRequest) { _, _ in focused = true }
        .transition(.opacity.combined(with: .scale(scale: 1.02)))
    }

    private func column(_ kinds: [SearchKind], hits: [SearchHit], selected: String?) -> some View {
        VStack(spacing: 22) {
            ForEach(kinds) { kind in
                section(kind, hits: hits, selected: selected, limit: 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func section(_ kind: SearchKind, hits: [SearchHit], selected: String?, limit: Int) -> some View {
        let list = hits.filter { $0.kind == kind }
        // Gmail heeft er nog meer: het aantal is dan een ondergrens.
        let more = kind == .mail && SearchStore.shared.mailHasMore
        let count = "\(list.count)" + (more ? "+" : "")
        // Lui: afspraken en mail kunnen honderden rijen zijn.
        return LazyVStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 9) {
                SearchKindIcon(kind: kind, size: 30)
                Text(kind == .time ? "Tijd schrijven" : kind.plural)
                    .font(.geist(22, .semibold))
                    .tracking(-0.7)
                    .foregroundStyle(ThingsColor.textPrimary)
                Text(count).font(.werk(size: 13)).foregroundStyle(ThingsColor.textTertiary)
                Spacer()
                if list.count > limit || (more && limit < .max) {
                    Button("Alle \(count)") {
                        if kind == .mail { SearchStore.shared.mailOnly = true } else { SearchStore.shared.filter = kind }
                    }
                    .buttonStyle(.plain)
                    .font(.werk(size: 12, weight: .medium))
                    .foregroundStyle(ThingsColor.accent)
                }
            }
            .padding(.bottom, 4)
            if list.isEmpty {
                Text(kind == .mail && SearchStore.shared.mailLoading ? "Zoeken…" : "Niets gevonden")
                    .font(.werk(size: 13)).foregroundStyle(ThingsColor.textTertiary).padding(.horizontal, 10)
            }
            ForEach(list.prefix(limit)) { hit in
                SearchHitRow(hit: hit, selected: hit.id == selected, compact: true)
            }
            // Onderaan de hele lijst: de volgende bladzijde van Gmail, zodra deze regel in beeld komt.
            if more, limit == .max {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Zoeken…").font(.werk(size: 13)).foregroundStyle(ThingsColor.textTertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .onAppear { SearchStore.shared.loadMoreMail() }
                .id(list.count)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlasSheen(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
    }
}

// MARK: - In het hoofdvenster

/// De lijst onder het veld in de balk, en de zoekmodus over het hele venster.
struct SearchOverlay: View {
    var body: some View {
        let store = SearchStore.shared
        // Zodra er tekst staat (de focus in de werkbalk van macOS is niet altijd te volgen).
        let dropdown = store.isSearching && !store.modeOpen
        ZStack(alignment: .top) {
            if dropdown {
                SearchDropdown()
                    .padding(.top, 6)
                    .transition(.asymmetric(insertion: .scale(scale: 0.96, anchor: .top).combined(with: .opacity),
                                            removal: .opacity))
            }
            if store.modeOpen {
                SearchModeView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: dropdown)
        .animation(.easeOut(duration: 0.2), value: store.modeOpen)
        .onChange(of: store.fieldActive || store.modeOpen || store.isSearching, initial: true) { _, active in
            SearchKeys.shared.update(active: active)
        }
    }
}
