import AppKit
import SwiftUI

/// Agenda groot of klein (de knop in de agendakop). Eerst groeit of krimpt de agenda zelf, zonder afspraken: het raster
/// (lijnen, uren, dagen) beweegt mee. Daarna schieten de afspraken in één snelle regen van achteren op hun plek
/// (`landFromBehind`). Met de afspraken erin rekende elk beeld de hele agenda opnieuw door (45–130 ms per beeld, 18 dec);
/// een uitgerekte afbeelding gaf wazige, opgeblazen of platgedrukte letters (20 dec).
@MainActor @Observable final class AgendaResize {
    static let shared = AgendaResize()

    /// Tijdens het groeien of krimpen: geen afspraken in de agenda.
    private(set) var resizing = false
    /// Net na het groeien: afspraken die nu verschijnen, schieten van achteren op hun plek.
    private(set) var landing = false

    private static let grow = Animation.spring(response: 0.3, dampingFraction: 0.86)

    func toggle() {
        let store = EventDetailStore.shared
        guard !resizing else { return }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            store.enlarged.toggle()
            return
        }
        // Eerst de afspraken weg (een zwaar beeld, ~60 ms), dan pas groeien: anders begint de beweging met een sprong.
        resizing = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(20))
            withAnimation(Self.grow, completionCriteria: .logicallyComplete) {
                store.enlarged.toggle()
            } completion: {
                self.landing = true
                self.resizing = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(500))
                    self.landing = false
                }
            }
        }
    }
}

/// Een afspraak die verschijnt terwijl de agenda net gegroeid of gekrompen is: van ver weg (klein, onzichtbaar) heel snel
/// naar voren, op zijn plek. Bovenaan iets eerder dan onderaan.
private struct LandFromBehind: ViewModifier {
    /// Plaats van boven (0) naar onder (1), en de kolom.
    let depth: Double
    let column: Int
    @State private var landed: Bool

    init(depth: Double, column: Int) {
        self.depth = depth
        self.column = column
        _landed = State(initialValue: !AgendaResize.shared.landing)
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(landed ? 1 : 0.5)
            .opacity(landed ? 1 : 0)
            .onAppear {
                guard !landed else { return }
                let delay = min(1, max(0, depth)) * 0.09 + Double(column) * 0.012
                withAnimation(.spring(response: 0.2, dampingFraction: 0.72).delay(delay)) { landed = true }
            }
    }
}

extension View {
    func landFromBehind(depth: Double, column: Int) -> some View {
        modifier(LandFromBehind(depth: depth, column: column))
    }
}
