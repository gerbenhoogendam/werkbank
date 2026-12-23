import SwiftData
import SwiftUI
import WerkbankCore

/// Klanten bij mail: de klantenlijst (`ClientDirectory`, domein → klant) en anders de naam uit het domein.
@MainActor
enum PhoneClients {
    /// De klant uit de klantenlijst bij dit adres (volledig domein, dan het registreerbare domein); anders nil.
    static func knownClient(forAddress address: String) -> String? {
        guard let host = ClientNaming.domain(ofAddress: address) else { return nil }
        let map = ClientDirectory.shared.domainMap
        let registrable = ClientNaming.registrableDomain(of: host)
        guard let name = map[host] ?? map[registrable], !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return name
    }

    static func name(forAddress address: String, displayName: String?) -> String {
        ClientNaming.resolve(displayName: displayName, address: address, mapping: ClientDirectory.shared.domainMap)?.name
            ?? address
    }
}

/// Een klant: naam groot, uren deze maand, open taken op het board en alle mail van het domein in alle mailboxen,
/// per maand. `person`: alleen de mail van en naar dit ene adres, met de naam van de persoon.
struct PhoneClientView: View {
    let address: String
    let displayName: String?
    var person = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @Query private var cards: [TodoCard]
    @Query private var entries: [TimeEntry]
    private let gmail = PhoneGmail.shared

    @State private var mails: [PhoneMail] = []
    /// Er is meer mail van dit jaar dan opgehaald (hooguit 100 per mailbox).
    @State private var hasMore = false
    @State private var loading = true
    @State private var path: [PhoneMail] = []
    @State private var compose: PhoneComposeRequest?

    private var host: String { ClientNaming.domain(ofAddress: address) ?? "" }
    private var domain: String { ClientNaming.registrableDomain(of: host) }
    private var isFreemail: Bool { ClientNaming.freemailDomains.contains(domain) }
    private var byAddress: Bool { person || isFreemail }
    /// De klant (ook voor de timer); bij een persoon toont het scherm `title`.
    private var name: String { PhoneClients.name(forAddress: address, displayName: displayName) }
    private var title: String {
        guard person else { return name }
        let trimmed = displayName?.trimmingCharacters(in: .whitespaces) ?? ""
        return trimmed.isEmpty ? address : trimmed
    }
    private var query: String {
        byAddress ? "from:\(address) OR to:\(address)" : "from:@\(domain) OR to:@\(domain)"
    }

    private var isTiming: Bool {
        entries.contains { $0.status == .running && $0.client.caseInsensitiveCompare(name) == .orderedSame }
    }

    private var openCards: [TodoCard] {
        let key = name.lowercased()
        let needle = (byAddress ? address : domain).lowercased()
        return cards.filter { card in
            guard card.completedAt == nil, card.columnRaw != BoardColumn.doneID else { return false }
            if !person, let label = card.clientLabel, label.lowercased() == key { return true }
            if !needle.isEmpty, let sender = card.senderLine, sender.lowercased().contains(needle) { return true }
            return false
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    private var monthSeconds: TimeInterval {
        entries.filter { entry in
            entry.client.caseInsensitiveCompare(name) == .orderedSame
                && Calendar.current.isDate(entry.createdAt, equalTo: Date(), toGranularity: .month)
        }
        .reduce(0) { $0 + $1.elapsed() }
    }

    private var thisYear: [PhoneMail] {
        mails.filter { mail in
            guard let date = mail.item.date else { return false }
            return Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
        }
    }

    /// De gevonden mails zijn een kopie: wat intussen gelezen is, weet de inbox.
    private func isUnread(_ mail: PhoneMail) -> Bool {
        mail.item.isUnread && gmail.inbox[mail.account]?.first { $0.threadID == mail.item.threadID }?.isUnread != false
    }

    private struct MonthGroup: Identifiable {
        let id: Date
        let mails: [PhoneMail]
    }

    /// De mails per maand, nieuwste maand eerst.
    private var months: [MonthGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: mails) { mail -> Date in
            let date = mail.item.date ?? .distantPast
            return calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
        }
        return grouped.keys.sorted(by: >).map { key in
            MonthGroup(id: key, mails: (grouped[key] ?? []).sorted { ($0.item.date ?? .distantPast) > ($1.item.date ?? .distantPast) })
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if !Ph.isGlas { topBar }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Ph.isGlas ? PhSize.gap : 10,
                               pinnedViews: Ph.isGlas ? [] : [.sectionHeaders]) {
                        VStack(alignment: .leading, spacing: 5) {
                            // Waar de mail hieronder op gezocht is.
                            let source = byAddress ? address : "@\(domain)"
                            if source != title { PhEyebrow(text: source) }
                            Text(title.phCaps)
                                .font(Ph.poster(48))
                                .tracking(Ph.isGlas ? -48 * 0.032 : 0)
                                .foregroundStyle(Ph.ink)
                                .lineLimit(2)
                                .minimumScaleFactor(0.6)
                        }
                        .padding(.horizontal, Ph.isGlas ? 0 : 4)
                        .padding(.top, Ph.isGlas ? 18 : 0)
                        .padding(.bottom, Ph.isGlas ? 4 : 0)
                        if !Ph.isGlas { buttons }
                        figures
                        if !openCards.isEmpty { tasks }
                        if !Ph.isGlas { PhCaps(text: "Mail").padding(.top, 4) }
                        if loading && mails.isEmpty {
                            ProgressView().tint(Ph.ink).frame(maxWidth: .infinity, minHeight: 80)
                        } else if mails.isEmpty {
                            Text("0").font(Ph.poster(80)).foregroundStyle(Ph.ink).frame(maxWidth: .infinity)
                        }
                        ForEach(months) { month in
                            Section {
                                VStack(spacing: 0) {
                                    ForEach(month.mails) { mail in
                                        NavigationLink(value: mail) {
                                            row(mail.item.date, mail.item.subject.isEmpty ? "(geen onderwerp)" : mail.item.subject,
                                                tag: gmail.displayName(mail.account), isUnread: isUnread(mail))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .phFieldCard()
                            } header: {
                                monthHeader(month.id, count: month.mails.count)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
            }
            // Glas: de knoppen zweven bij de duim; de lijst loopt eronder door.
            .safeAreaInset(edge: .bottom, spacing: 0) { if Ph.isGlas { bottomBar } }
            .phScreen()
            .toolbar(.hidden, for: .navigationBar)
            .background(PhSwipeBack())
            .navigationDestination(for: PhoneMail.self) { mail in
                PhoneThreadView(mail: mail, inSheet: true)
            }
        }
        .task { await load() }
        .phFlipCover(item: $compose) { request in
            PhoneComposeView(request: request)
        }
    }

    // MARK: Onderdelen

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 14, weight: .bold))
                    PhCaps(text: "Afzender", size: 12, color: Ph.ink)
                }
                .frame(height: 44)
            }
            .buttonStyle(.plain)
            .padding(.leading, 12)
            Spacer()
        }
        .foregroundStyle(Ph.ink)
        .padding(.top, 8)
    }

    private var bottomBar: some View {
        PhSheetBar(closeLabel: "Sluit", actionIcon: "square.and.pencil", actionLabel: "Nieuwe mail",
                   close: { dismiss() }, action: newMail) {
            // Oranje: er loopt al tijd voor deze klant (de melding daarover valt achter dit scherm).
            if isTiming {
                Button {} label: { Image(systemName: "play.fill") }
                    .buttonStyle(PhActionCircleStyle(accent: true))
                    .disabled(true)
                    .accessibilityLabel("Tijd loopt")
            } else {
                Button(action: startTimer) { Image(systemName: "play.fill") }
                    .buttonStyle(PhIconButtonStyle(size: 48))
                    .accessibilityLabel("Start tijd")
            }
        }
    }

    private func newMail() {
        compose = PhoneComposeRequest(mode: .new, account: mails.first?.account, to: address)
    }

    private func startTimer() {
        TimerService.startSupport(client: name, caseTitle: mails.first?.item.subject ?? name, in: context)
        appState.showToast("Tijd loopt · \(name)")
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            Button(Ph.caps("NIEUWE MAIL"), action: newMail)
                .buttonStyle(PhPrimaryStyle(height: 42))
            Button(action: startTimer) {
                Label(Ph.caps("TIJD"), systemImage: "play.fill")
            }
            .buttonStyle(PhSecondaryStyle(height: 42))
            // Vaste breedte: met layoutPriority nam NIEUWE MAIL (maxWidth .infinity) alle ruimte en bleef dit een streepje.
            .frame(width: 104)
        }
    }

    private var figures: some View {
        let monthName = Self.monthFormatter("MMM").string(from: Date()).replacingOccurrences(of: ".", with: "")
        let unread = thisYear.filter(isUnread).count
        let late = openCards.filter { card in
            guard let since = card.waitingSince else { return false }
            return PhoneMailSettings.days(since: since) > 6
        }.count
        return HStack(alignment: .top, spacing: Ph.isGlas ? PhSize.gap : 6) {
            figure("Uren \(monthName)", value: Self.hours(monthSeconds), note: nil, noteColor: Ph.olive)
            figure("Open taken", value: "\(openCards.count)", note: late > 0 ? "\(late) te laat" : nil, noteColor: Ph.urgent)
            figure("Mails \(Calendar.current.component(.year, from: Date()))", value: "\(thisYear.count)\(hasMore ? "+" : "")",
                   note: unread > 0 ? "\(unread) ongelezen" : nil, noteColor: Ph.olive)
        }
        // Alle drie zo hoog als de hoogste.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func figure(_ title: String, value: String, note: String?, noteColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            PhCaps(text: title, size: 10)
            Text(value).font(Ph.poster(30)).foregroundStyle(Ph.ink)
            if let note { PhCaps(text: note, size: 10, color: noteColor) }
        }
        .padding(.horizontal, Ph.isGlas ? 16 : 10)
        .padding(.vertical, Ph.isGlas ? 14 : 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .phCard(radius: 24)
    }

    private var tasks: some View {
        let titles = Dictionary(BoardService.columns(in: context).map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        return VStack(alignment: .leading, spacing: PhSize.gap) {
            PhCaps(text: "Open taken").padding(.top, Ph.isGlas ? PhSize.gap : 0)
            VStack(spacing: 0) {
                ForEach(openCards) { card in
                    row(card.createdAt, card.title, tag: titles[card.columnRaw] ?? card.columnRaw)
                }
            }
            .phFieldCard()
        }
    }

    @ViewBuilder private func monthHeader(_ month: Date, count: Int) -> some View {
        let name = Self.monthFormatter("MMMM yyyy").string(from: month)
        if Ph.isGlas {
            HStack {
                PhCaps(text: "Mail \(name)")
                Spacer()
                PhCaps(text: "\(count)", color: Ph.ink3)
            }
            .padding(.top, PhSize.gap)
        } else {
            HStack {
                Text(name.phCaps)
                    .font(Ph.text(10, .semibold))
                    .phTracking(1.6)
                    .foregroundStyle(Ph.tag)
                Spacer()
                Text("\(count)").font(Ph.text(10, .semibold)).foregroundStyle(Ph.ink3)
            }
            .padding(.horizontal, 12)
            .frame(height: 26)
            .phWell(Ph.band)
            .background(Ph.paper)
        }
    }

    /// Een taak of een mail op één regel: datum, titel en rechts waar hij staat. Ongelezen: een stip in de kantlijn.
    private func row(_ date: Date?, _ title: String, tag: String, isUnread: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(date.map { StarredMail.dayMonth($0) } ?? "")
                .font(Ph.text(12.5))
                .monospacedDigit()
                .foregroundStyle(Ph.ink2)
                .frame(width: 40, alignment: .leading)
            Text(title)
                .font(Ph.text(PhSize.body, isUnread ? .semibold : .regular))
                .foregroundStyle(Ph.ink)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            PhBoxTag(text: tag)
        }
        .padding(.horizontal, 20)
        .overlay(alignment: .leading) {
            if isUnread { Circle().fill(Ph.olive).frame(width: 6, height: 6).padding(.leading, 8).accessibilityLabel("Ongelezen") }
        }
        .frame(minHeight: PhSize.row)
        .contentShape(Rectangle())
        .phRowLine()
    }

    // MARK: Laden

    private func load() async {
        loading = true
        defer { loading = false }
        if ClientDirectory.shared.domainMap.isEmpty { await ClientDirectory.shared.refresh() }
        guard !host.isEmpty else { return }
        let found = await gmail.searchPage(query, from: gmail.accounts.map { ($0, nil) }, max: 100)
        mails = found.results.map { PhoneMail(item: $0.item, account: $0.account) }
        hasMore = found.next.keys.contains { account in thisYear.filter { $0.account == account }.count >= 100 }
    }

    static func hours(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }

    private static func monthFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.dateFormat = format
        return formatter
    }
}
