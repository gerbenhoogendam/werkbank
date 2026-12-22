import Observation
import SwiftUI

/// Ongedaan maken na archiveren of afronden, 2,5 seconde (zoals na versturen): in Glas een rond knopje rechtsonder, in
/// Etiket een balk boven de tabbalk.
@MainActor
@Observable
final class PhoneUndo {
    static let shared = PhoneUndo()
    static let delay: TimeInterval = 2.5

    struct Item: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let icon: String
        let deadline: Date
        let undo: @MainActor () async -> Void
    }

    private(set) var pending: Item?
    /// Er staat een mail open in Mail (`MailHome`): dan staat rechtsonder zijn archiveerknop.
    var mailOpen = false
    @ObservationIgnored private var timer: Task<Void, Never>?

    func show(_ title: String, detail: String = "", icon: String = "archivebox",
              undo: @escaping @MainActor () async -> Void) {
        let item = Item(title: title, detail: detail, icon: icon, deadline: Date().addingTimeInterval(Self.delay),
                        undo: undo)
        withAnimation(PhMotion.show) { pending = item }
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.delay))
            guard !Task.isCancelled, self?.pending?.id == item.id else { return }
            withAnimation(PhMotion.hide) { self?.pending = nil }
        }
    }

    func undo() {
        guard let item = pending else { return }
        timer?.cancel()
        withAnimation(PhMotion.hide) { pending = nil }
        Task { await item.undo() }
    }
}

/// Glas: hetzelfde rondje als na versturen (`PhoneOutboxBar`). Etiket: een balk met wat er gebeurde, waarover, en
/// ONGEDAAN MAKEN met de seconden.
struct PhoneUndoBar: View {
    let item: PhoneUndo.Item

    var body: some View {
        if Ph.isGlas { glas } else { etiket }
    }

    private var glas: some View {
        Button { PhoneUndo.shared.undo() } label: {
            Image(systemName: "arrow.uturn.backward").font(.system(size: 21, weight: .semibold))
        }
        .buttonStyle(PhOutboxGlassStyle())
        .overlay { PhCountdownRing(deadline: item.deadline, total: PhoneUndo.delay).id(item.id) }
        .accessibilityLabel("\(item.title), ongedaan maken")
    }

    private var etiket: some View {
        // Eén keer per seconde (het getal); de lijn krimpt via Core Animation: elk beeld opnieuw tekenen nam de
        // hoofdthread in beslag terwijl je na een handeling door de lijst wilt.
        TimelineView(.periodic(from: item.deadline.addingTimeInterval(-PhoneUndo.delay), by: 1)) { timeline in
            let left = max(0, item.deadline.timeIntervalSince(timeline.date))
            VStack(spacing: 0) {
                HStack(spacing: 11) {
                    Image(systemName: item.icon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Ph.onAccent)
                        .frame(width: 30, height: 30)
                        .background(PhRect(radius: 99).fill(Ph.lime))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(Ph.text(14, .semibold)).foregroundStyle(Ph.onBar)
                        if !item.detail.isEmpty {
                            Text(item.detail).font(Ph.text(12)).foregroundStyle(Color(hex: 0xB5B5AC)).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Button {
                        PhoneUndo.shared.undo()
                    } label: {
                        HStack(spacing: 8) {
                            Text(Ph.caps("ONGEDAAN MAKEN")).phTracking(1.4)
                            Text("\(Int(left.rounded(.up)))").monospacedDigit()
                        }
                        .font(Ph.text(11, .semibold))
                        .foregroundStyle(Ph.onAccent)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        // De schaduw op het vlak, niet op de tekst (anders staat de tekst er dubbel).
                        .background(PhRect(radius: 99).fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                            .shadow(color: .black.opacity(0.6), radius: 0, y: 2))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, 12)
                .padding(.trailing, 10)
                .padding(.vertical, 10)
                PhCountdownLine(deadline: item.deadline, total: PhoneUndo.delay).id(item.id)
            }
            // Schaduw op het vlak, niet op de inhoud: anders staat alle tekst er 2 pt lager nog eens.
            .clipShape(PhRect(radius: 22))
            .background(PhRect(radius: 22).fill(Ph.bar)
                .shadow(color: .black.opacity(0.5), radius: 0, y: 2)
                .shadow(color: Ph.shade.opacity(0.32), radius: 12, y: 10))
        }
    }
}

/// De lijn onder Ongedaan maken die tot `deadline` krimpt. Core Animation speelt het af, niet SwiftUI per beeld.
struct PhCountdownLine: View {
    let deadline: Date
    let total: TimeInterval
    @State private var gone = false

    var body: some View {
        let left = max(0, deadline.timeIntervalSinceNow)
        ZStack(alignment: .leading) {
            PhRect().fill(Color(hex: 0x3A3A36))
            PhRect().fill(Ph.lime)
                .scaleEffect(x: gone ? 0 : left / total, anchor: .leading)
        }
        .frame(height: 3)
        .accessibilityHidden(true)
        .onAppear { withAnimation(.linear(duration: left)) { gone = true } }
    }
}

/// Glas: de tijd die nog rest als een ring die leegloopt, om de knop van 58 op de plek van de grote knop rechtsonder.
struct PhCountdownRing: View {
    let deadline: Date
    let total: TimeInterval

    var body: some View {
        // Per beeld uit de klok, zodat geen andere animatie (het verschijnen) de ring meeneemt.
        TimelineView(.animation) { context in
            Circle()
                .trim(from: 0, to: max(0, deadline.timeIntervalSince(context.date)) / total)
                .stroke(Ph.lime, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        // Net buiten de knop van 58, zoals de witte rand om de datum in de agenda.
        .frame(width: 66, height: 66)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
