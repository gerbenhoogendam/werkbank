import SwiftUI
import WerkbankCore

/// Zoeken op criteria in één of meer mailboxen tegelijk. Een resultaat klapt open als voorbeeld; Openen schuift de mail
/// als kaart omhoog (omlaag vegen brengt je terug bij de resultaten).
struct PhoneSearchView: View {
    @Environment(\.dismiss) private var dismiss
    private let gmail = PhoneGmail.shared
    private let stars = PhoneStars.shared

    enum Period: String, CaseIterable { case week, month, year, all, range }

    @State private var words = ""
    @State private var boxes: Set<String> = []
    @State private var fromText = ""
    @State private var toText = ""
    @State private var subjectText = ""
    @State private var notText = ""
    @State private var period: Period = .month
    /// Bij een eigen reeks: de eerste en de laatste dag.
    @State private var rangeStart = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var rangeEnd = Date()
    @State private var openReel: String?
    @State private var unread = false
    @State private var attachment = false
    @State private var starred = false

    @State private var results: [PhoneMail]?
    @State private var searching = false
    /// Verder laden onderaan de resultaten: de zoekvraag en per mailbox waar het verder gaat.
    @State private var searched = ""
    @State private var nextPages: [String: String] = [:]
    @State private var loadingMore = false
    @State private var previewID: String?
    @State private var opened: PhoneMail?
    @AppStorage("phone.search.recent") private var recentRaw = ""

    private var recent: [String] { recentRaw.split(separator: "\n").map(String.init) }

    var body: some View {
        VStack(spacing: 0) {
            PhHeader(eyebrow: results == nil ? "In \(boxes.count) \(boxes.count == 1 ? "mailbox" : "mailboxen")"
                                              : "\(results?.count ?? 0) resultaten",
                     title: "Zoeken", size: 48) {
                // Glas: sluiten staat onderin als kruisje.
                if !Ph.isGlas {
                    Button(Ph.caps("KLAAR")) { dismiss() }
                        .font(Ph.text(12, .semibold))
                        .phTracking(1.6)
                        .foregroundStyle(Ph.ink)
                        .frame(height: 44)
                }
            }
            .padding(.top, 18)
            .padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    searchField
                    if let results {
                        resultsList(results)
                    } else {
                        criteria
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            if Ph.isGlas {
                // Glas: kruisje links; rechts wissen (of terug naar de criteria) en de blauwe zoekknop.
                PhSheetBar(closeIcon: "checkmark", closeLabel: "Klaar",
                           actionIcon: results == nil ? "magnifyingglass" : nil, actionLabel: "Zoek",
                           enabled: !boxes.isEmpty && !searching, close: { dismiss() },
                           action: { Task { await search() } }) {
                    if results == nil {
                        Button { reset() } label: { Image(systemName: "arrow.counterclockwise") }
                            .buttonStyle(PhIconButtonStyle(size: 48))
                            .accessibilityLabel("Wis")
                    } else {
                        Button { results = nil } label: { Image(systemName: "slider.horizontal.3") }
                            .buttonStyle(PhIconButtonStyle(size: 48))
                            .accessibilityLabel("Criteria")
                    }
                }
            } else if results == nil {
                HStack(spacing: 8) {
                    Button(Ph.caps("WIS")) { reset() }
                        .buttonStyle(PhSecondaryStyle(height: 52))
                        .frame(width: 80)
                    Button {
                        Task { await search() }
                    } label: {
                        if searching { ProgressView().tint(Ph.ink) } else { Text(Ph.caps("ZOEK")) }
                    }
                    .buttonStyle(PhPrimaryStyle())
                    .disabled(boxes.isEmpty || searching)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .overlay(alignment: .top) { PhRect().fill(Ph.rule).frame(height: 2) }
            }
        }
        .phScreen()
        .onAppear { if boxes.isEmpty { boxes = Set(gmail.accounts) } }
        .sheet(item: $opened) { mail in
            PhoneThreadView(mail: mail)
                .presentationBackground { PhPaper() }
                .presentationDragIndicator(.visible)
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold))
            TextField(Ph.isGlas ? "" : "Met de woorden", text: $words)
                .font(Ph.text(17))
                .submitLabel(.search)
                .onSubmit { Task { await search() } }
                .accessibilityLabel("Zoekwoorden")
            if results != nil, !Ph.isGlas {
                Button(Ph.caps("CRITERIA")) { results = nil }
                    .font(Ph.text(11, .semibold))
                    .phTracking(1.2)
                    .foregroundStyle(Ph.ink2)
            }
        }
        .foregroundStyle(Ph.ink)
        .padding(.horizontal, Ph.isGlas ? 20 : 14)
        .frame(height: Ph.isGlas ? 56 : 50)
        .background {
            if Ph.isGlas {
                Capsule().fill(Ph.card).shadow(color: Ph.shade.opacity(0.06), radius: 6, y: 4)
            } else {
                PhRect().fill(Ph.card.shadow(.inner(color: Ph.shade.opacity(0.08), radius: 1.5, y: 2)))
            }
        }
        .overlay(PhRect().strokeBorder(Ph.isGlas ? .clear : Ph.rule, lineWidth: 2))
        .phTapFocus()
    }

    // MARK: Criteria

    private var criteria: some View {
        VStack(alignment: .leading, spacing: 12) {
            PhCaps(text: "Mailboxen")
            if Ph.isGlas {
                // Glas: hetzelfde spoor als boven de maillijst. Tikken kiest één mailbox, vasthouden zet er een bij of
                // haalt hem weg; het icoon rechts is alle mailboxen.
                PhSegmented(items: gmail.accounts.map { .init(value: $0, title: gmail.displayName($0)) }
                                + [.init(value: "", title: "Alle mailboxen", icon: "tray.2")],
                            selection: Binding(get: { boxes.count == 1 ? (boxes.first ?? "") : "" },
                                               set: { boxes = $0.isEmpty ? Set(gmail.accounts) : [$0] }),
                            isOn: { value in
                                let all = boxes.count == gmail.accounts.count
                                return value.isEmpty ? all : (!all && boxes.contains(value))
                            },
                            onLongPress: { value in
                                guard !value.isEmpty else { boxes = Set(gmail.accounts); return }
                                if boxes.count == gmail.accounts.count { boxes = [value] }
                                else if boxes.contains(value) { if boxes.count > 1 { boxes.remove(value) } }
                                else { boxes.insert(value) }
                            })
            } else {
            PhFlow(spacing: 6) {
                ForEach(gmail.accounts, id: \.self) { account in
                    PhChip(title: gmail.displayName(account), isOn: boxes.contains(account), plain: true) {
                        if boxes.contains(account) { boxes.remove(account) } else { boxes.insert(account) }
                    }
                }
            }
            }
            VStack(spacing: 0) {
                PhFieldRow(label: "Van") { TextField("", text: $fromText).textInputAutocapitalization(.never) }
                PhFieldRow(label: "Aan") { TextField("", text: $toText).textInputAutocapitalization(.never) }
                PhFieldRow(label: "Onderwerp") { TextField("", text: $subjectText) }
                PhFieldRow(label: "Niet") { TextField("", text: $notText) }
                VStack(alignment: .leading, spacing: 8) {
                    if Ph.isGlas { PhFieldLabel(text: "Periode") } else { PhCaps(text: "Periode") }
                    PhSegmented(items: [.init(value: Period.week, title: "7 dgn"), .init(value: .month, title: "30 dgn"),
                                        .init(value: .year, title: "Jaar"), .init(value: .all, title: "Alles"),
                                        .init(value: .range, title: "Van–tot")],
                                selection: $period, height: Ph.isGlas ? 40 : 34)
                }
                .padding(.vertical, 14)
                .padding(.horizontal, Ph.isGlas ? 20 : 14)
                if period == .range {
                    PhReelRow(label: "Van", selection: $rangeStart, mode: .date, open: $openReel)
                    PhReelRow(label: "Tot", selection: $rangeEnd, mode: .date, open: $openReel)
                }
            }
            .font(Ph.text(15))
            .foregroundStyle(Ph.ink)
            .phFieldCard()
            HStack(spacing: 6) {
                PhChip(title: "Ongelezen", isOn: unread) { unread.toggle() }
                PhChip(title: "Bijlage", isOn: attachment) { attachment.toggle() }
                PhChip(title: "Met ster", isOn: starred) { starred.toggle() }
            }
            if !recent.isEmpty {
                PhCaps(text: "Recent").padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(recent, id: \.self) { query in
                        Button {
                            words = query
                            Task { await search() }
                        } label: {
                            HStack {
                                Image(systemName: "clock.arrow.circlepath").foregroundStyle(Ph.ink2)
                                Text(query).foregroundStyle(Ph.ink)
                                Spacer()
                            }
                            .font(Ph.text(14))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .overlay(alignment: .bottom) { PhRect().fill(Ph.hair).frame(height: 1) }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .phCard()
            }
        }
    }

    // MARK: Resultaten

    private func resultsList(_ list: [PhoneMail]) -> some View {
        // Lazy: het laadpunt onderaan telt pas als het in beeld komt.
        LazyVStack(spacing: 8) {
            if list.isEmpty {
                Text("0").font(Ph.poster(80)).foregroundStyle(Ph.ink).frame(maxWidth: .infinity)
            }
            ForEach(list) { mail in
                let isOpen = previewID == mail.id
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { previewID = isOpen ? nil : mail.id }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(mail.item.senderDisplay).font(Ph.text(14.5, .semibold)).lineLimit(1)
                                PhBoxTag(text: gmail.displayName(mail.account))
                                Spacer()
                                Text(PhoneMailSettings.timeText(mail.item.date)).font(Ph.text(12.5)).foregroundStyle(Ph.ink2)
                            }
                            highlighted(mail.item.subject).font(Ph.text(14)).lineLimit(1)
                        }
                        .foregroundStyle(Ph.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    if isOpen {
                        VStack(alignment: .leading, spacing: 10) {
                            highlighted(mail.item.snippet).font(Ph.mail(14)).foregroundStyle(Ph.ink)
                            if Ph.isGlas {
                                Button { opened = mail } label: { Image(systemName: "arrow.up.right") }
                                    .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                                    .accessibilityLabel("Openen")
                            } else {
                            Button(Ph.caps("OPENEN")) { opened = mail }
                                .buttonStyle(PhInkStyle(height: 38))
                                .frame(width: 120)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .phWell(Ph.isDark ? Ph.card : Color(hex: 0xFBFBF8))
                    }
                }
                .modifier(PhResultCard(isOpen: isOpen))
            }
            // Onderaan: de volgende bladzijde van Gmail, zodra dit in beeld komt; na elke bladzijde opnieuw.
            if !nextPages.isEmpty {
                ProgressView().tint(Ph.ink).opacity(loadingMore ? 1 : 0)
                    .padding(.vertical, 8)
                    .onAppear { Task { await loadMore() } }
                    .id(nextPages)
            }
        }
    }

    /// De zoekwoorden gemarkeerd (limoen achter inkt).
    private func highlighted(_ text: String) -> Text {
        let terms = words.split(separator: " ").map { $0.lowercased() }.filter { $0.count > 1 }
        guard !terms.isEmpty else { return Text(text) }
        var attributed = AttributedString(text)
        let lower = text.lowercased()
        for term in terms {
            var searchStart = lower.startIndex
            while let range = lower.range(of: term, range: searchStart..<lower.endIndex) {
                if let low = AttributedString.Index(range.lowerBound, within: attributed),
                   let high = AttributedString.Index(range.upperBound, within: attributed) {
                    attributed[low..<high].backgroundColor = Ph.lime
                }
                searchStart = range.upperBound
            }
        }
        return Text(attributed)
    }

    // MARK: Zoeken

    private var query: String {
        var parts: [String] = []
        let trimmed = words.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { parts.append(trimmed) }
        if !fromText.isEmpty { parts.append("from:(\(fromText))") }
        if !toText.isEmpty { parts.append("to:(\(toText))") }
        if !subjectText.isEmpty { parts.append("subject:(\(subjectText))") }
        for word in notText.split(separator: " ") { parts.append("-\(word)") }
        switch period {
        case .week: parts.append("newer_than:7d")
        case .month: parts.append("newer_than:30d")
        case .year: parts.append("newer_than:1y")
        case .all: break
        case .range: parts += MailSearchForm.rangeTerms(from: rangeStart, through: rangeEnd)
        }
        if unread { parts.append("is:unread") }
        if attachment { parts.append("has:attachment") }
        return parts.joined(separator: " ")
    }

    private func search() async {
        guard !boxes.isEmpty else { return }
        searching = true
        defer { searching = false }
        let chosen = gmail.accounts.filter { boxes.contains($0) }
        let page = await gmail.searchPage(query, from: chosen.map { ($0, nil) })
        var found = page.results.map { PhoneMail(item: $0.item, account: $0.account) }
        if starred { found = found.filter { stars.contains($0.item.threadID) } }
        searched = query
        nextPages = page.next
        results = found
        previewID = found.first?.id
        let trimmed = words.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            recentRaw = ([trimmed] + recent.filter { $0 != trimmed }).prefix(8).joined(separator: "\n")
        }
    }

    /// Onderaan de resultaten: de volgende bladzijde uit elke mailbox die nog meer heeft.
    private func loadMore() async {
        guard !loadingMore, !nextPages.isEmpty, results != nil else { return }
        loadingMore = true
        defer { loadingMore = false }
        let page = await gmail.searchPage(searched, from: nextPages.map { ($0.key, $0.value) })
        guard let current = results else { return }   // intussen terug naar de zoekvelden
        var found = page.results.map { PhoneMail(item: $0.item, account: $0.account) }
        if starred { found = found.filter { stars.contains($0.item.threadID) } }
        // Een gesprek dat al in de lijst staat (met een nieuwere mail) niet nog eens.
        let known = Set(current.map { $0.account + "/" + $0.item.threadID })
        found = found.filter { !known.contains($0.account + "/" + $0.item.threadID) }
        nextPages = page.next
        results = (current + found).sorted { ($0.item.date ?? .distantPast) > ($1.item.date ?? .distantPast) }
    }

    private func reset() {
        words = ""; fromText = ""; toText = ""; subjectText = ""; notText = ""
        period = .month; unread = false; attachment = false; starred = false
        boxes = Set(gmail.accounts)
        results = nil
    }
}

private struct PhResultCard: ViewModifier {
    let isOpen: Bool

    func body(content: Content) -> some View {
        if isOpen { content.phRaisedCard() } else { content.phCard() }
    }
}
