import AppKit
import SwiftUI
import WerkbankCore

/// Gesprekken in de maillijst openklikken (mailmodus en kolommen): per gesprek de mails uit Gmail (één lichte aanvraag,
/// eerst van schijf) en welke gesprekken open staan.
@MainActor
@Observable
final class MailThreadRowsStore {
    static let shared = MailThreadRowsStore()

    /// Per gesprek een eigen vakje (mails en open of dicht): een regel kijkt alleen naar zijn eigen gesprek, zodat een
    /// gesprek dat binnenkomt of openklapt niet elke zichtbare regel opnieuw laat tekenen.
    @Observable
    final class Thread {
        /// De mails, oudste eerst, zonder concepten.
        fileprivate(set) var messages: [GmailThreadMessage]?
        fileprivate(set) var isExpanded = false
    }

    @ObservationIgnored private var threads: [String: Thread] = [:]
    @ObservationIgnored private var fetchedAt: [String: Date] = [:]
    @ObservationIgnored private var loading: Set<String> = []
    private let gmail = GmailSession.shared

    private func thread(_ threadID: String) -> Thread {
        if let thread = threads[threadID] { return thread }
        let thread = Thread()
        threads[threadID] = thread
        return thread
    }

    /// Het aantal mails, als dat bekend is en er meer dan één is (anders valt er niets open te klikken).
    func count(_ threadID: String) -> Int? {
        guard let count = thread(threadID).messages?.count, count > 1 else { return nil }
        return count
    }

    func isOpen(_ threadID: String) -> Bool { thread(threadID).isExpanded && count(threadID) != nil }

    /// De mails onder de bovenste regel (`head`), nieuwste eerst; leeg als het gesprek dicht is.
    func earlier(_ threadID: String, head: String) -> [GmailThreadMessage] {
        isOpen(threadID) ? MailThreadRows.earlier(thread(threadID).messages ?? [], head: head) : []
    }

    func setOpen(_ isOpen: Bool, threadID: String) {
        let thread = thread(threadID)
        guard isOpen != thread.isExpanded, !isOpen || count(threadID) != nil else { return }
        withAnimation(isOpen ? Self.opening : Self.closing) { thread.isExpanded = isOpen }
    }

    func toggle(_ threadID: String) { setOpen(!thread(threadID).isExpanded, threadID: threadID) }

    /// Als een regel in beeld komt: hoeveel mails het gesprek heeft. Eerst wat op schijf staat, dan Gmail; opnieuw als
    /// de bovenste mail er nog niet in zit (er kwam iets bij) of na tien minuten.
    func load(threadID: String, head: String, account: String?) async {
        let thread = thread(threadID)
        let known = thread.messages
        if let known, known.contains(where: { $0.id == head }), let at = fetchedAt[threadID],
           Date().timeIntervalSince(at) < 600 { return }
        guard loading.insert(threadID).inserted else { return }
        defer { loading.remove(threadID) }
        if known == nil, let stored = await gmail.storedThread(threadID: threadID, account: account) {
            thread.messages = stored
        }
        // Bij snel scrollen komt een regel maar kort langs: dan hoeft Gmail er niets voor te doen.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        guard let fresh = try? await gmail.threadMessages(threadID: threadID, account: account, peek: true) else { return }
        fetchedAt[threadID] = Date()
        if fresh != thread.messages { thread.messages = fresh }
    }

    /// Openklappen met een veer, iets voorbij en terug; dichtklappen kort en zonder veer.
    static var opening: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.38, bounce: 0.15)
    }
    static let closing = Animation.easeOut(duration: 0.18)
}

/// Het aantal mails van een gesprek, onder het logo: klik om open of dicht te klappen. Open: in het accent, het pijltje
/// omhoog.
struct MailThreadCountButton: View {
    let count: Int
    let isOpen: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 1) {
                Text("\(count)").monospacedDigit()
                Image(systemName: "chevron.down")
                    .font(.werk(size: 7, weight: .heavy))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .font(.werk(size: 10.5, weight: .semibold))
            .foregroundStyle(isOpen ? ThingsColor.onAccent : ThingsColor.textSecondary)
            .frame(width: 30, height: 18)
            .background {
                Capsule().fill(isOpen ? ThingsColor.accent : ThingsColor.cardBackground.opacity(isHovering ? 1 : 0.85))
                    .shadow(color: isOpen ? ThingsColor.accent.opacity(0.35) : ThingsColor.cardShadow, radius: 1.5, y: 1)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(isOpen ? "Gesprek dichtklappen (←)" : "Gesprek openklappen (→)")
        .accessibilityLabel(isOpen ? "Gesprek dichtklappen, \(count) mails" : "Gesprek openklappen, \(count) mails")
    }
}

/// Een gesprek in de lijst: de regel van de bovenste mail (`head`) en, als het gesprek open staat, de andere mails
/// eronder op een draadlijn, samen op een witte kaart.
struct MailThreadBlock<Head: View>: View {
    let item: GmailMailItem
    /// De aangeklikte mail onder de bovenste regel (nil: geen).
    var chosen: String?
    /// Klik op een mail eronder.
    let onPick: (GmailThreadMessage) -> Void
    @ViewBuilder let head: Head

    private let rows = MailThreadRowsStore.shared
    @AppStorage(SettingsKey.mailLogos) private var showLogos = true

    /// Waar de tekst van de regel begint en waar de draadlijn loopt (midden van het logo of de ongelezen-stip).
    private var textX: CGFloat { showLogos ? 12 + 30 + 10 : 12 + 13 }
    private var lineX: CGFloat { showLogos ? 12 + 15 : 12 + 3.5 }

    var body: some View {
        let isOpen = rows.isOpen(item.threadID)
        let earlier = rows.earlier(item.threadID, head: item.id)
        VStack(alignment: .leading, spacing: 2) {
            head
            ForEach(Array(earlier.enumerated()), id: \.element.id) { index, mail in
                MailThreadEarlierRow(mail: mail, isChosen: chosen == mail.id, textX: textX, lineX: lineX,
                                     onPick: { onPick(mail) })
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: -6))
                            .animation(MailThreadRowsStore.opening.delay(0.04 + Double(index) * 0.035)),
                        removal: .opacity.animation(.easeOut(duration: 0.1))))
            }
        }
        .padding(.bottom, isOpen ? 8 : 0)
        .background {
            if isOpen {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(ThingsColor.cardBackground.opacity(0.78))
                    .padding(.horizontal, 6)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topLeading) {
            // De draad: van onder het getal tot de laatste mail (alleen met logo's: dan staat het getal eronder).
            if isOpen, showLogos {
                GeometryReader { geometry in
                    Capsule()
                        .fill(ThingsColor.textPrimary.opacity(0.14))
                        .frame(width: 1.5, height: max(0, geometry.size.height - 64 - 23))
                        .offset(x: lineX - 0.75, y: 64)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .task(id: item.id) {
            await rows.load(threadID: item.threadID, head: item.id, account: GmailSession.shared.account(for: item.id))
        }
    }
}

/// Een mail onder de bovenste regel van een open gesprek: afzender (of "Aan: …" bij je eigen mail), het begin van de
/// tekst en de datum, met een stip op de draadlijn (oranje als hij ongelezen is).
private struct MailThreadEarlierRow: View {
    let mail: GmailThreadMessage
    let isChosen: Bool
    let textX: CGFloat
    let lineX: CGFloat
    let onPick: () -> Void
    @State private var isHovering = false

    private var who: String {
        guard mail.isSent else {
            let sender = MailAddress.parse(mail.from).valid.first
            return sender.map { $0.name ?? $0.address } ?? mail.from
        }
        let own = GmailSession.shared.ownAddresses
        let others = MailAddress.parse(mail.to + "," + mail.cc).valid.filter { !own.contains($0.address.lowercased()) }
        guard let first = others.first else { return "Aan: \(mail.to)" }
        MailActivityStore.shared.loadIfNeeded()
        let name = first.name ?? MailActivityStore.shared.names[first.address.lowercased()] ?? first.address
        return "Aan: " + name + (others.count > 1 ? " +\(others.count - 1)" : "")
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(who)
                .font(.werk(size: 12.5, weight: mail.isUnread ? .semibold : .medium))
                .foregroundStyle(ThingsColor.textPrimary)
                .lineLimit(1)
                .frame(width: 124, alignment: .leading)
            Text(mail.snippet)
                .font(.werk(size: 12))
                .foregroundStyle(ThingsColor.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(GmailRow.dateText(mail.date))
                .thingsFont(.metadata)
                .foregroundStyle(ThingsColor.textSecondary)
        }
        .padding(.leading, 6)
        .padding(.trailing, 10)
        .frame(height: 30)
        .background {
            Capsule().fill(isChosen ? ThingsColor.selection : (isHovering ? ThingsColor.selection.opacity(0.5) : Color.clear))
        }
        .overlay(alignment: .leading) {
            Circle()
                .fill(mail.isUnread ? MailLook.unreadDot : ThingsColor.cardBackground)
                .overlay { if !mail.isUnread { Circle().strokeBorder(ThingsColor.textPrimary.opacity(0.24), lineWidth: 1.5) } }
                .frame(width: 7, height: 7)
                .offset(x: lineX - 3.5 - (textX - 6))
        }
        .padding(.leading, textX - 6)
        .padding(.trailing, 12)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onPick)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}
