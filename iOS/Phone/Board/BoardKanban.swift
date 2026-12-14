import SwiftData
import SwiftUI
import WerkbankCore

/// Het board als kolommen naast elkaar (horizontaal scrollen): per kolom een putje met compacte kaarten, de kop met
/// het aantal en de tijd. Lang indrukken opent het menu van de kaart (ook verplaatsen naar een andere kolom).
struct BoardKanban<MenuContent: View>: View {
    let columns: [BoardColumn]
    let grouped: [String: [TodoCard]]
    /// Geschreven en lopende minuten per kaart.
    let minutes: [UUID: Int]
    let running: Set<UUID>
    let onOpen: (TodoCard) -> Void
    /// "+" in de kop van een kolom: nieuwe taak in die kolom.
    let onAdd: (BoardColumn) -> Void
    /// De kolom die in beeld staat (voor de titel van het scherm en de plus).
    var current: Binding<String?> = .constant(nil)
    @ViewBuilder let menu: (TodoCard) -> MenuContent

    /// Hoeveel van de kolom links en rechts te zien blijft: genoeg om te weten dat hij er is.
    private static var peek: CGFloat { 18 }
    private static var gap: CGFloat { 10 }

    var body: some View {
        // De kolom waar je in zit vult bijna het scherm; de buren steken er net naast uit. Vegen klikt per kolom vast.
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Self.gap) {
                ForEach(columns) { column in
                    columnView(column, cards: grouped[column.id] ?? [])
                        .containerRelativeFrame(.horizontal) { width, _ in
                            // De breedte is al zonder de marges links en rechts. Liggend niet breder dan een telefoon
                            // staand: daar passen er dan twee naast elkaar.
                            // Glas: de kolom begint op de lijn van de kop; rechts steekt de volgende er net uit.
                            min(Ph.isGlas ? width - (Self.peek + Self.gap - PhSize.pad) : width, 420)
                        }
                }
            }
            .scrollTargetLayout()
            .padding(.bottom, 12)
        }
        .contentMargins(.horizontal, Ph.isGlas ? PhSize.pad : Self.peek + Self.gap, for: .scrollContent)
        .scrollPosition(id: current)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.never)
    }

    private func columnView(_ column: BoardColumn, cards: [TodoCard]) -> some View {
        VStack(spacing: Ph.isGlas ? 8 : 6) {
            // Glas: de naam van de kolom staat al groot boven het bord.
            if Ph.isGlas { Color.clear.frame(height: 4) } else { header(column, cards: cards) }
            ScrollView {
                LazyVStack(spacing: Ph.isGlas ? 8 : 6) {
                    if cards.isEmpty {
                        PhCaps(text: "Leeg", size: 10.5, color: Ph.ink3)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    ForEach(cards) { card in
                        BoardKanbanCard(card: card, minutes: minutes[card.id] ?? 0,
                                        isRunning: running.contains(card.id))
                            .onTapGesture { onOpen(card) }
                            .contextMenu { menu(card) }
                    }
                }
                .padding(.bottom, 8)
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, Ph.isGlas ? 12 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .phWell(radius: PhSize.card + 6)
    }

    private func header(_ column: BoardColumn, cards: [TodoCard]) -> some View {
        let total = cards.reduce(0) { $0 + (minutes[$1.id] ?? 0) }
        return HStack(spacing: 8) {
            Text(column.title.phCaps)
                .font(Ph.isGlas ? .geist(20, .semibold) : Ph.text(11.5, .semibold))
                .phTracking(1.6)
                .foregroundStyle(Ph.ink)
                .lineLimit(1)
            if Ph.isGlas {
                // Glas: het aantal klein en grijs naast de kop, zoals op de Mac.
                Text("\(cards.count)")
                    .font(.geist(15, .medium))
                    .foregroundStyle(Ph.ink2)
            } else {
                Text("\(cards.count)")
                    .font(Ph.poster(16))
                    .foregroundStyle(Ph.onBar)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 22, minHeight: 20)
                    .background(Ph.bar)
            }
            Spacer(minLength: 4)
            if total > 0 {
                Text(Billing.formatHM(TimeInterval(total * 60)))
                    .font(Ph.text(10.5, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Ph.ink2)
            }
            // Glas: toevoegen gaat met de grote plus rechtsonder.
            if !Ph.isGlas { Button {
                onAdd(column)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: Ph.isGlas ? 14 : 11, weight: .bold))
                    .foregroundStyle(Ph.ink)
                    .frame(width: Ph.isGlas ? 36 : 28, height: Ph.isGlas ? 36 : 28)
                    .background(PhRect(radius: 99).fill(Ph.card).shadow(color: Ph.shade.opacity(0.1), radius: 1, y: 1))
                    .contentShape(PhRect(radius: 99))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Taak toevoegen aan \(column.title)") }
        }
        .frame(height: Ph.isGlas ? 52 : 40)
        .padding(.horizontal, Ph.isGlas ? 4 : 0)
        .overlay(alignment: .bottom) { PhRect().fill(Ph.rule).frame(height: 2) }
    }
}

// MARK: - Compacte kaart

/// Een kaart in een kolom: titel (twee regels), klant, minuten en een envelop als hij uit een mail komt.
struct BoardKanbanCard: View {
    let card: TodoCard
    let minutes: Int
    let isRunning: Bool

    private var fromMail: Bool { card.mailThreadID != nil || card.senderLine != nil }

    private var edge: Color {
        if isRunning { return Ph.late }
        if card.isNew { return Ph.olive }
        return Ph.line
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Ph.isGlas ? 10 : 7) {
            HStack(alignment: .top, spacing: 6) {
                if isRunning {
                    PhRect()
                        .fill(Ph.late)
                        .frame(width: 7, height: 7)
                        .padding(.top, Ph.isGlas ? 7 : 5)
                        .accessibilityLabel("Tijd loopt")
                } else if Ph.isGlas, card.isNew {
                    Circle().fill(Ph.olive).frame(width: 7, height: 7).padding(.top, 7)
                        .accessibilityLabel("Nieuw")
                }
                Text(card.title.isEmpty ? "Nieuwe taak" : card.title)
                    .font(Ph.text(Ph.isGlas ? 16 : 13.5, .medium))
                    .foregroundStyle(Ph.ink)
                    .lineLimit(Ph.isGlas ? 3 : 2)
                    .multilineTextAlignment(.leading)
            }
            HStack(spacing: 6) {
                if let label = card.clientLabel, !label.isEmpty {
                    PhBoxTag(text: label, size: Ph.isGlas ? 11.5 : 10)
                        .lineLimit(1)
                }
                if minutes > 0 {
                    Text(Ph.isGlas ? "\(minutes) min" : "\(minutes) MIN")
                        .font(Ph.text(Ph.isGlas ? 11.5 : 10.5))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
                if fromMail {
                    Image(systemName: "envelope")
                        .font(.system(size: Ph.isGlas ? 12 : 10, weight: .medium))
                        .accessibilityLabel("Uit mail")
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Ph.ink2)
        }
        .padding(Ph.isGlas ? EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 14)
                           : EdgeInsets(top: 9, leading: 10, bottom: 9, trailing: 10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .phCard()
        .overlay(alignment: .leading) {
            // Glas heeft geen staafje (niets is daar smaller dan een rondje): een stip voor de titel.
            if !Ph.isGlas { PhRect().fill(edge).frame(width: 3) }
        }
        .contentShape(PhRect())
    }
}
