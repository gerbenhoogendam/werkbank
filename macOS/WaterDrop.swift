import AppKit
import SwiftUI

/// Glas: een open mail die je archiveert zakt, net als een bewaard contactkaartje, door het water onderin het venster
/// (`Waterlanding`). Het leesvlak meldt waar het staat (`waterSinkable`); bij archiveren wordt het vastgelegd zoals het
/// was en valt die opname, terwijl eronder de volgende mail al staat.
@MainActor @Observable
final class WaterDrop {
    static let shared = WaterDrop()

    struct Drop: Identifiable {
        let id = UUID()
        let image: CGImage
        /// In `.global` (de inhoud van het venster, y omlaag).
        let frame: CGRect
        weak var window: NSWindow?
    }

    private(set) var drop: Drop?
    @ObservationIgnored private var places: [String: (frame: CGRect, window: NSWindow?)] = [:]

    /// Glas en geen "Verminder beweging".
    static var isOn: Bool {
        ThemeStore.shared.look == .glas && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func register(_ key: String, frame: CGRect, window: NSWindow?) { places[key] = (frame, window) }
    func unregister(_ key: String) { places[key] = nil }

    /// Legt vast wat er nu op die plek staat en laat het zakken.
    func sink(_ key: String) {
        guard Self.isOn, let place = places[key], let window = place.window,
              let image = Self.image(place.frame, in: window) else { return }
        drop = Drop(image: image, frame: place.frame, window: window)
    }

    func finished(_ id: UUID) { if drop?.id == id { drop = nil } }

    /// Een regel die uit de lijst gaat zakt als opname van het venster weg (`SinkAwayEffect`): de regels bevatten
    /// AppKit-onderdelen die SwiftUI niet in stroken kan tekenen.
    static func installRowSnapshot() {
        SinkAwayEffect.snapshot = { rect in
            guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let area = screenRect(rect, in: window),
                  let image = await DuoWindowFold.imageInBackground(of: window, screenRect: area) else { return nil }
            return Image(decorative: image, scale: window.backingScaleFactor)
        }
        // De eerste vensteropname van een proces kost ~70 ms (daarna <1 ms): één pixel vooraf, buiten de hoofdthread,
        // zodat het eerste archiveren of wegzakken geen beelden overslaat.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: \.isVisible) else { return }
            _ = await DuoWindowFold.imageInBackground(of: window,
                                                      screenRect: CGRect(x: window.frame.midX, y: window.frame.midY, width: 1, height: 1))
        }
    }

    /// `rect` in `.global` als afbeelding van het venster.
    static func image(_ rect: CGRect, in window: NSWindow) -> CGImage? {
        screenRect(rect, in: window).flatMap { DuoWindowFold.image(of: window, screenRect: $0) }
    }

    /// `rect` in `.global` als rechthoek op het scherm.
    static func screenRect(_ rect: CGRect, in window: NSWindow) -> CGRect? {
        guard let content = window.contentView, rect.width > 1, rect.height > 1 else { return nil }
        let local = content.isFlipped ? rect
            : CGRect(x: rect.minX, y: content.bounds.height - rect.maxY, width: rect.width, height: rect.height)
        return window.convertToScreen(content.convert(local, to: nil)).integral
    }
}

extension View {
    /// Dit vlak kan in het water zakken (`WaterDrop.sink(key)`).
    func waterSinkable(_ key: String) -> some View { modifier(WaterSinkable(key: key)) }
}

private struct WaterSinkable: ViewModifier {
    let key: String
    @State private var window: NSWindow?

    func body(content: Content) -> some View {
        content
            .background(WindowReader(window: $window).allowsHitTesting(false))
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                WaterDrop.shared.register(key, frame: frame, window: window)
            }
            .onChange(of: window) { _, window in
                if let frame = WaterDrop.shared.frame(key) { WaterDrop.shared.register(key, frame: frame, window: window) }
            }
            .onDisappear { WaterDrop.shared.unregister(key) }
    }
}

extension WaterDrop {
    fileprivate func frame(_ key: String) -> CGRect? { places[key]?.frame }
}

/// De laag over het venster waarin de opname valt, met de golf (in elk Zwoegbank-venster; alleen dat van de opname
/// tekent).
struct WaterDropOverlay: View {
    @State private var drop = WaterDrop.shared
    @State private var window: NSWindow?
    @State private var origin: CGPoint = .zero
    @State private var size: CGSize = .zero
    @State private var running: (id: UUID, image: CGImage, landing: Waterlanding)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let running {
                TimelineView(.animation) { _ in
                    let landing = running.landing
                    let t = CACurrentMediaTime() - landing.start
                    ZStack(alignment: .topLeading) {
                        Watergolf(landing: landing, t: t)
                        let boven = landing.oppervlak - landing.kaart.minY
                        Image(decorative: running.image, scale: window?.backingScaleFactor ?? 2)
                            .resizable()
                            .frame(width: landing.kaart.width, height: landing.kaart.height)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
                            .offset(x: landing.kaart.minX, y: landing.kaart.minY + landing.dy(t))
                            // Het masker staat vast in het venster: wat onder het oppervlak komt is weg.
                            .mask(alignment: .topLeading) {
                                VStack(spacing: 0) {
                                    Rectangle().frame(height: max(0, boven + 80 * landing.k - 3))
                                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                        .frame(height: 3)
                                }
                                .frame(width: size.width)
                                .offset(y: landing.kaart.minY - 80 * landing.k)
                            }
                    }
                }
            }
        }
        .background(WindowReader(window: $window))
        .allowsHitTesting(false)
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
            origin = frame.origin
            if running != nil, frame.size != size { running = nil }
            size = frame.size
        }
        .onChange(of: drop.drop?.id) { _, _ in start() }
    }

    private func start() {
        guard let new = drop.drop, let window, new.window === window else { return }
        let kaart = new.frame.offsetBy(dx: -origin.x, dy: -origin.y)
        let origin = origin
        guard let landing = Waterlanding(kaart: kaart, in: size, start: CACurrentMediaTime(), opname: { rect in
            WaterDrop.image(rect.offsetBy(dx: origin.x, dy: origin.y), in: window)
        }) else { return }
        running = (new.id, new.image, landing)
        MailSounds.play(MailSounds.splash, hittingWaterAfter: landing.contact)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(landing.einde))
            if running?.id == new.id { running = nil }
            WaterDrop.shared.finished(new.id)
        }
    }
}

// MARK: - Poef in de lijst

/// Een `ForEach` waarin van een regel die verdwijnt eerst de letters wegzakken, waarna de rest omhoog schiet en de regel
/// erboven indeukt (`ListRemoval`; het Mail-paneel en Mail in kolommen; de mailmodus doet het in zijn store). Verdwijnen er meer dan drie tegelijk (een
/// andere mailbox, verversen), dan gewoon meteen.
struct PoofForEach<Item: Identifiable & Equatable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row
    @State private var shown: [Item]?
    @State private var sinking: Set<Item.ID> = []
    @State private var dented: Item.ID?
    @State private var generation = 0

    init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.row = row
    }

    var body: some View {
        ForEach(shown ?? items) { item in
            row(item)
                .modifier(SinkAwayEffect(active: sinking.contains(item.id)))
                .modifier(DentEffect(active: dented == item.id))
        }
        .onChange(of: items) { old, new in
            let ids = Set(new.map(\.id))
            let current = shown ?? old
            let gone = current.enumerated().filter { !ids.contains($0.element.id) }
            guard WaterDrop.isOn, !gone.isEmpty, gone.count <= 3 else {
                shown = nil
                sinking = []
                return
            }
            // De verdwenen regels blijven staan tot hun letters weggezakt zijn.
            var merged = new
            for (index, item) in gone { merged.insert(item, at: min(index, merged.count)) }
            shown = merged
            let above = gone[0].offset > 0 ? current[gone[0].offset - 1].id : nil
            // Zakt de open mail al in het water, dan klinkt alleen de plons.
            let audible = WaterDrop.shared.drop == nil
            generation += 1
            let mine = generation
            Task { @MainActor in
                await ListRemoval.run(plop: { if audible { MailSounds.play(MailSounds.poof) } },
                                      start: { sinking.formUnion(gone.map(\.element.id)) },
                                      remove: { if mine == generation { shown = nil } },
                                      dent: { dented = $0 ? above : nil })
                if mine == generation { sinking = [] }
            }
        }
    }
}
