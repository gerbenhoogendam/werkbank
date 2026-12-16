import Foundation
import Observation
import SwiftUI
import UIKit
import WerkbankCore

/// De uitbak: een verstuurde mail wacht 2,5 seconde voordat hij echt weggaat. Tot dan staan rechtsonder (bij de duim)
/// Ongedaan maken en Gesprek archiveren; ongedaan maken opent het opstelscherm weer met dezelfde inhoud.
@MainActor
@Observable
final class PhoneOutbox {
    static let shared = PhoneOutbox()
    static let delay: TimeInterval = 2.5

    struct Pending: Identifiable {
        let id = UUID()
        let raw: Data
        let threadID: String?
        let account: String
        /// Wat er in het opstelscherm stond, om terug te zetten.
        let request: PhoneComposeRequest
        /// Naam of adres van de eerste ontvanger.
        let label: String
        let deadline: Date
    }

    private(set) var pending: Pending?
    /// Na ongedaan maken of een mislukte verzending: het opstelscherm weer open.
    var reopen: PhoneComposeRequest?
    /// Telt op na elke verstuurde mail (de lijst met concepten laadt dan opnieuw).
    private(set) var sentCount = 0
    /// Gesprek gearchiveerd vanuit de balk: een open gesprek met dit id sluit.
    private(set) var archivedThreadID: String?

    @ObservationIgnored private var timer: Task<Void, Never>?

    func enqueue(raw: Data, threadID: String?, account: String, request: PhoneComposeRequest, label: String) {
        if pending != nil { flush() }
        let item = Pending(raw: raw, threadID: threadID, account: account, request: request, label: label,
                           deadline: Date().addingTimeInterval(Self.delay))
        withAnimation(PhMotion.show) { pending = item }
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.delay))
            guard !Task.isCancelled else { return }
            await self?.deliver(item)
        }
    }

    func undo() {
        guard let item = pending else { return }
        timer?.cancel()
        timer = nil
        withAnimation(PhMotion.hide) { pending = nil }
        reopen = item.request
    }

    /// Gesprek archiveren vanuit de balk: de mail gaat meteen weg, daarna Gearchiveerd met ongedaan maken.
    func archiveThread() {
        guard let item = pending, let threadID = item.threadID else { return }
        let thread = (threadID: threadID, account: item.account)
        let starred: Set<String> = PhoneStars.shared.contains(threadID) ? [threadID] : []
        let detail = item.request.subject.isEmpty ? item.label : item.request.subject
        flush()
        archivedThreadID = threadID
        Task {
            guard await PhoneGmail.shared.archive([thread]) > 0 else {
                return AppState.shared.showToast("Archiveren mislukt")
            }
            PhoneUndo.shared.show("Gearchiveerd", detail: detail) {
                await PhoneGmail.shared.unarchive([thread], starred: starred)
            }
        }
    }

    /// Meteen versturen (een nieuwe mail in de uitbak, of de app gaat naar de achtergrond; het vinkje in de balk).
    func flush() {
        guard let item = pending else { return }
        timer?.cancel()
        timer = nil
        pending = nil
        // Ook als de app intussen naar de achtergrond gaat: even doorwerken tot de mail weg is.
        let background = UIApplication.shared.beginBackgroundTask(withName: "Versturen", expirationHandler: nil)
        Task {
            await deliver(item)
            UIApplication.shared.endBackgroundTask(background)
        }
    }

    private func deliver(_ item: Pending) async {
        if pending?.id == item.id {
            withAnimation(PhMotion.hide) { pending = nil }
        }
        let raw = MailComposer.replacingDate(in: item.raw, with: Date())
        do {
            try await PhoneGmail.shared.send(raw, threadID: item.threadID, account: item.account)
            if let draftID = item.request.draftID {
                await PhoneGmail.shared.deleteDraft(messageID: draftID, account: item.request.draftAccount ?? item.account)
            }
            sentCount += 1
        } catch {
            AppState.shared.showToast("Versturen mislukt")
            reopen = item.request
        }
    }
}

/// De balk boven de tabbalk: Verstuurd, de ontvanger, Ongedaan maken met de seconden en een lijn die krimpt.
struct PhoneOutboxBar: View {
    let pending: PhoneOutbox.Pending

    var body: some View {
        if Ph.isGlas { glas } else { etiket }
    }

    /// Glas: op de plek van de grote knop rechtsonder (de pen, de plus) een glazen rondje met het ongedaan-icoon en
    /// een oranje ring die in 2,5 s leegloopt; bij een antwoord ernaast Gesprek archiveren, even groot.
    private var glas: some View {
        HStack(spacing: 10) {
            if pending.threadID != nil {
                Button { PhoneOutbox.shared.archiveThread() } label: {
                    Image(systemName: "archivebox").font(.system(size: 21, weight: .medium))
                }
                .buttonStyle(PhOutboxGlassStyle())
                .accessibilityLabel("Gesprek archiveren")
            }
            Button { PhoneOutbox.shared.undo() } label: {
                Image(systemName: "arrow.uturn.backward").font(.system(size: 21, weight: .semibold))
            }
            .buttonStyle(PhOutboxGlassStyle())
            .overlay { PhCountdownRing(deadline: pending.deadline, total: PhoneOutbox.delay).id(pending.id) }
            .accessibilityLabel("Versturen ongedaan maken")
        }
    }

    private var etiket: some View {
        // Eén keer per seconde (het getal); de lijn krimpt via Core Animation. Zes seconden lang elk beeld opnieuw
        // tekenen nam de hoofdthread in beslag terwijl je na een handeling door de lijst wilt.
        TimelineView(.periodic(from: pending.deadline.addingTimeInterval(-PhoneOutbox.delay), by: 1)) { timeline in
            let left = max(0, pending.deadline.timeIntervalSince(timeline.date))
            VStack(spacing: 0) {
                // Vinkje: melding dicht (de mail gaat meteen weg); dan even breed Ongedaan maken en Gesprek archiveren.
                HStack(spacing: 8) {
                    Button { PhoneOutbox.shared.flush() } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Ph.onAccent)
                            .frame(width: 40, height: 40)
                            .background(PhRect(radius: 99).fill(Ph.lime))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Verstuurd, melding sluiten")
                    Button { PhoneOutbox.shared.undo() } label: {
                        PhBarButtonLabel(text: "Ongedaan maken", count: Int(left.rounded(.up)), filled: true)
                    }
                    .buttonStyle(.plain)
                    if pending.threadID != nil {
                        Button { PhoneOutbox.shared.archiveThread() } label: {
                            PhBarButtonLabel(text: "Gesprek archiveren", filled: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                PhCountdownLine(deadline: pending.deadline, total: PhoneOutbox.delay).id(pending.id)
            }
            // Schaduw op het vlak, niet op de inhoud: anders staat alle tekst er 2 pt lager nog eens.
            .clipShape(PhRect(radius: 22))
            .background(PhRect(radius: 22).fill(Ph.isGlas ? Color(hex: 0x1C1D21) : Ph.bar)
                .shadow(color: .black.opacity(Ph.isGlas ? 0 : 0.5), radius: 0, y: 2)
                .shadow(color: Ph.shade.opacity(0.32), radius: 12, y: 10))
        }
    }
}

/// Een knop in een donkere balk, even breed als zijn buren: limoen (de hoofdhandeling) of met een lichte rand. De schaduw
/// hoort bij het vlak, niet bij de tekst (anders staat de tekst er dubbel).
struct PhBarButtonLabel: View {
    let text: String
    var count: Int? = nil
    let filled: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(text.phCaps).phTracking(1.1)
            if let count { Text("\(count)").monospacedDigit() }
        }
        .font(Ph.text(10.5, .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .foregroundStyle(filled ? (Ph.isGlas ? Color(hex: 0x141416) : Ph.onAccent) : Ph.onBar)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 40)
        .background {
            if filled && Ph.isGlas {
                Capsule().fill(.white)
            } else if filled {
                PhRect().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                    .shadow(color: .black.opacity(0.6), radius: 0, y: 2)
            } else {
                PhRect(radius: 99).strokeBorder(Ph.onBar.opacity(0.5), lineWidth: 1)
            }
        }
        .contentShape(PhRect())
    }
}

/// Een glazen rondje zo groot als de grote knop rechtsonder (`PhFabStyle`, 58), over een papieren ondergrond zodat de
/// knop eronder niet doorschemert.
struct PhOutboxGlassStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Ph.ink)
            .frame(width: 58, height: 58)
            .background { glass }
            .scaleEffect(configuration.isPressed ? 1.08 : 1)
            .animation(PhMotion.press, value: configuration.isPressed)
            .contentShape(Circle())
    }

    @ViewBuilder private var glass: some View {
        if #available(iOS 26, *) {
            Circle().fill(Ph.paper)
                .glassEffect(.regular.interactive(), in: Circle())
                .shadow(color: Ph.shade.opacity(0.16), radius: 10, y: 6)
        } else {
            Circle().fill(Ph.paper).overlay(PhGlass())
        }
    }
}
