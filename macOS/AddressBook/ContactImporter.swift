import AppKit
import Contacts
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import Vision
import WerkbankCore

// MARK: - Bestanden lezen

/// Contacten uit een bestand: CSV/tekst, Excel (.xlsx), vCard, pdf (tekst, of een scan via tekstherkenning) en
/// afbeeldingen (tekstherkenning).
enum ContactFileReader {
    struct Unreadable: LocalizedError {
        let name: String
        var errorDescription: String? { "\(name) kan ik niet lezen" }
    }

    static let types: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .vCard, .pdf, .image,
                                  UTType(filenameExtension: "xlsx") ?? .data]

    nonisolated static func read(_ url: URL) throws -> [ABContact] {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        switch url.pathExtension.lowercased() {
        case "xlsx":
            return ContactImport.contacts(table: XLSXReader.rows(data))
        case "vcf":
            return try CNContactVCardSerialization.contacts(with: data)
                .map { ContactsIO.contact(from: $0, container: "", notes: false) }
        case "pdf":
            guard let pdf = PDFDocument(data: data) else { throw Unreadable(name: url.lastPathComponent) }
            let text = pdf.string ?? ""
            if text.trimmingCharacters(in: .whitespacesAndNewlines).count > 20 { return ContactImport.contacts(text: text) }
            // Een scan: elke pagina als afbeelding lezen.
            let pages = (0..<pdf.pageCount).compactMap { pdf.page(at: $0) }.compactMap(image(of:))
            return ContactImport.contacts(text: pages.map(recognize).joined(separator: "\n\n"))
        case "csv", "tsv", "txt":
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? ""
            return ContactImport.contacts(text: text)
        default:
            guard let image = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw Unreadable(name: url.lastPathComponent)
            }
            return ContactImport.contacts(text: recognize(image))
        }
    }

    private nonisolated static func image(of page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        return page.thumbnail(of: CGSize(width: bounds.width * 2, height: bounds.height * 2), for: .mediaBox)
            .cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// De tekst in een afbeelding, regel voor regel van boven naar onder. Staat er een tabel met een kop in (een
    /// schermafbeelding uit een ander systeem), dan komt elke cel onder zijn kolom, ook als er cellen leeg zijn
    /// (`ContactImport.aligned`). Anders komt wat op één hoogte staat met tabs op één regel en is een grote sprong omlaag
    /// een lege regel (een nieuw blok, zoals het volgende visitekaartje).
    /// shortcut: kolommen naast elkaar (twee kaartjes naast elkaar) lopen door elkaar; apart lezen als dat nodig blijkt.
    nonisolated static func recognize(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["nl-NL", "en-US"]
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let aspect = Double(image.height) / Double(max(image.width, 1))
        let found = (request.results ?? []).flatMap { observation -> [(box: CGRect, text: String)] in
            observation.topCandidates(1).first.map { pieces($0, box: observation.boundingBox, aspect: aspect) } ?? []
        }
        // Vision telt van onder naar boven.
        var rows: [[(box: CGRect, text: String)]] = []
        for item in found.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let first = rows.last?.first, abs(first.box.midY - item.box.midY) < item.box.height * 0.5 {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        let cells = rows.map { row in
            row.map { ContactImport.Cell(minX: $0.box.minX, maxX: $0.box.maxX, text: $0.text) }
        }
        if let table = ContactImport.aligned(cells) {
            return table.map { $0.joined(separator: "\t") }.joined(separator: "\n")
        }
        var text = ""
        var previous: CGRect?
        for row in rows {
            let box = row[0].box
            if let previous, previous.minY - box.maxY > box.height * 0.9 { text += "\n" }
            text += row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "\t") + "\n"
            previous = box
        }
        return text
    }

    /// Eén regel van Vision in stukken: woorden met een gat groter dan een letterhoogte ertussen zijn twee cellen (twee
    /// kolommen die Vision als één regel las). `aspect`: hoogte gedeeld door breedte van de afbeelding.
    private nonisolated static func pieces(_ candidate: VNRecognizedText, box: CGRect,
                                           aspect: Double) -> [(box: CGRect, text: String)] {
        let text = candidate.string
        let words = text.split(separator: " ").compactMap { word -> (range: Range<String.Index>, box: CGRect)? in
            let range = word.startIndex..<word.endIndex
            return (try? candidate.boundingBox(for: range))?.map { (range, $0.boundingBox) }
        }
        guard words.count > 1 else { return [(box, text)] }
        let gap = box.height * aspect * 0.8
        var result: [(box: CGRect, text: String)] = []
        var group = words[0]
        for word in words.dropFirst() {
            if word.box.minX - group.box.maxX > gap {
                result.append((group.box, String(text[group.range])))
                group = word
            } else {
                group = (group.range.lowerBound..<word.range.upperBound, group.box.union(word.box))
            }
        }
        result.append((group.box, String(text[group.range])))
        return result
    }
}

// MARK: - Analyse

/// Eén persoon uit het bestand, naast wat er al in het adresboek staat.
struct ImportCandidate: Identifiable {
    enum Kind: Hashable { case new, fills, present }
    let id = UUID()
    let card: ABContact
    let existing: ABContact?
    let kind: Kind
    let summary: String
    /// Zonder bedrijf in het bestand: het domein waarvan het voorgestelde bedrijf komt (aan te passen bij het nakijken).
    var domain: String?

    /// Dezelfde persoon twee keer in het bestand gaat samen; daarna per persoon: nieuw, vult aan, of staat er al.
    /// Zonder bedrijf krijgt iemand het voorstel bij het domein van zijn mailadres (`companies`).
    @MainActor static func analyse(_ contacts: [ABContact], companies: [String: String]) -> [ImportCandidate] {
        let store = AddressBookStore.shared
        return ABMatch.groups(contacts).compactMap(ABMerge.merge).map { raw in
            let domain = raw.organization.isEmpty ? companyDomain(raw) : nil
            var card = raw
            if let domain, let name = companies[domain] { card.organization = name }
            // Koppelen met het voorstel: op naam alleen bij hetzelfde bedrijf (twee mensen samenvoegen is erger dan
            // een dubbele kaart).
            guard let existing = store.match(card) else {
                let parts = [raw.fullName.isEmpty ? "" : raw.organization, card.emails.first?.value ?? "",
                             card.phones.first?.value ?? ""].filter { !$0.isEmpty }
                return ImportCandidate(card: card, existing: nil, kind: .new, summary: parts.joined(separator: " · "),
                                       domain: domain)
            }
            let merged = merge(existing, card)
            let adds = SuggestionDetail.diff(existing, merged).contains { $0.state == .added }
            return ImportCandidate(card: card, existing: existing, kind: adds ? .fills : .present,
                                   summary: adds ? SuggestionDetail.summary(existing, merged) : existing.displayName,
                                   domain: domain)
        }
    }

    /// Het domein van het eerste zakelijke mailadres (geen gmail en dergelijke).
    nonisolated static func companyDomain(_ contact: ABContact) -> String? {
        contact.emails.lazy.compactMap { ClientNaming.domain(ofAddress: $0.value) }
            .map(ClientNaming.registrableDomain(of:))
            .first { !ClientNaming.freemailDomains.contains($0) }
    }

    /// Per domein (zonder bedrijf in het bestand) een bedrijfsnaam, het vaakst voorkomende domein eerst: een klant of
    /// bedrijf uit het adresboek met dat domein of dezelfde letters, anders het domein in losse woorden.
    @MainActor static func companySuggestions(_ contacts: [ABContact]) -> [(domain: String, name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for contact in ABMatch.groups(contacts).compactMap(ABMerge.merge) where contact.organization.isEmpty {
            if let domain = companyDomain(contact) { counts[domain, default: 0] += 1 }
        }
        let directory = ClientDirectory.shared
        let known = directory.records.map(\.name) + directory.companies
        let byLetters = Dictionary(known.map { (letters($0), $0) }, uniquingKeysWith: { first, _ in first })
        return counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { domain, count in
            let label = String(domain.split(separator: ".").first ?? "")
            let name = directory.domainMap[domain] ?? byLetters[letters(label)]
                ?? ClientNaming.companyName(fromDomain: domain, isWord: isWord)
            return (domain, name, count)
        }
    }

    private static func letters(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// Een woord dat de Nederlandse of Engelse woordenlijst van macOS kent.
    @MainActor private static func isWord(_ word: String) -> Bool {
        ["nl", "en"].contains { language in
            NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: language, wrap: false,
                                                inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        }
    }

    @MainActor static func merge(_ existing: ABContact, _ card: ABContact) -> ABContact {
        var merged = ABMerge.merge(existing, with: card)
        if !AddressBookStore.shared.notesAvailable { merged.note = existing.note }
        return merged
    }
}

struct ImportBatch: Identifiable {
    let id = UUID()
    let name: String
    let candidates: [ImportCandidate]
    /// Voorgestelde bedrijven per domein, het vaakst voorkomende eerst.
    var companies: [(domain: String, name: String, count: Int)] = []
}

// MARK: - Dropzone

/// Onder in de lijst met adresboeken: een bestand erop laten vallen (of klikken om er een te kiezen), daarna zie je
/// per persoon wat er gebeurt en kies je wat erin gaat.
struct ABDropZone: View {
    @State private var targeted = false
    @State private var reading = false
    @State private var batch: ImportBatch?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button(action: choose) {
            VStack(spacing: 6) {
                Image(systemName: reading ? "hourglass" : "tray.and.arrow.down")
                    .font(.werk(size: 18, weight: .semibold))
                Text("Importeren").font(.werk(size: 13, weight: .semibold))
            }
            .foregroundStyle(targeted ? ThingsColor.accent : ThingsColor.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 84)
            .background(targeted ? ThingsColor.accent.opacity(0.08) : .clear, in: shape)
            .overlay {
                shape.strokeBorder(targeted ? ThingsColor.accent : ThingsColor.textSecondary.opacity(0.35),
                                   style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(reading)
        .dropDestination(for: URL.self) { urls, _ in
            read(urls)
            return !urls.isEmpty
        } isTargeted: { targeted = $0 }
        .sheet(item: $batch) { batch in
            ImportReview(batch: batch) { self.batch = nil }
        }
        .onAppear {
            // Testmodus: `-adresboekImport <pad>` leest dat bestand meteen in.
            if TestMode.isOn, let path = UserDefaults.standard.string(forKey: "adresboekImport") {
                read([URL(fileURLWithPath: path)])
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ContactFileReader.types
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        read(panel.urls)
    }

    private func read(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        reading = true
        let name = urls.count == 1 ? urls[0].lastPathComponent : "\(urls[0].lastPathComponent) en \(urls.count - 1) meer"
        Task {
            defer { reading = false }
            do {
                let contacts = try await Task.detached(priority: .userInitiated) {
                    try urls.flatMap(ContactFileReader.read)
                }.value
                guard !contacts.isEmpty else {
                    AppState.shared.announce("Geen contacten gevonden in \(name)", seconds: 4)
                    return
                }
                await ClientDirectory.shared.refresh()
                let companies = ImportCandidate.companySuggestions(contacts)
                let names = Dictionary(companies.map { ($0.domain, $0.name) }, uniquingKeysWith: { first, _ in first })
                batch = ImportBatch(name: name, candidates: ImportCandidate.analyse(contacts, companies: names),
                                    companies: companies)
            } catch {
                AppState.shared.announce(error.localizedDescription, seconds: 4)
            }
        }
    }
}

// MARK: - Nakijken

/// Per persoon uit het bestand: nieuw, vult aan (met wat erbij komt) of staat er al. Aangevinkt gaat erin.
private struct ImportReview: View {
    let batch: ImportBatch
    let onClose: () -> Void
    private let store = AddressBookStore.shared
    @State private var chosen: Set<UUID>
    @State private var filter: Filter = .all
    @State private var book: String?
    @State private var saving = false
    /// Domein → bedrijf, zoals voorgesteld of aangepast.
    @State private var companies: [String: String]

    enum Filter: Hashable { case all, new, fills, present }

    init(batch: ImportBatch, onClose: @escaping () -> Void) {
        self.batch = batch
        self.onClose = onClose
        _chosen = State(initialValue: Set(batch.candidates.filter { $0.kind != .present }.map(\.id)))
        _companies = State(initialValue: Dictionary(batch.companies.map { ($0.domain, $0.name) },
                                                    uniquingKeysWith: { first, _ in first }))
    }

    private func count(_ kind: ImportCandidate.Kind) -> Int { batch.candidates.filter { $0.kind == kind }.count }

    var body: some View {
        let shown = batch.candidates.filter { candidate in
            switch filter {
            case .all: true
            case .new: candidate.kind == .new
            case .fills: candidate.kind == .fills
            case .present: candidate.kind == .present
            }
        }
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text(batch.name)
                    .font(.werk(size: 22, weight: .bold))
                    .tracking(-0.6)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                ABRoundButton(systemImage: "xmark", help: "Sluiten", action: onClose)
            }
            HStack(spacing: 12) {
                ABSegment(options: [(Filter.all, "Alles \(batch.candidates.count)"), (.new, "Nieuw \(count(.new))"),
                                    (.fills, "Vult aan \(count(.fills))"), (.present, "Staat er al \(count(.present))")],
                          selection: $filter)
                    .fixedSize()
                Spacer(minLength: 0)
                if count(.new) > 0 {
                    ABLabel("Nieuw in")
                    ABBookPicker(selection: $book).frame(width: 240)
                }
            }
            if !batch.companies.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ABLabel("Bedrijf")
                    ForEach(batch.companies, id: \.domain) { company in
                        HStack(alignment: .top, spacing: 12) {
                            CompanyField(text: Binding(get: { companies[company.domain] ?? "" },
                                                       set: { companies[company.domain] = $0 }))
                                .frame(width: 320)
                            Text("\(company.domain) · \(company.count) \(company.count == 1 ? "persoon" : "personen")")
                                .font(.werk(size: 12.5))
                                .foregroundStyle(ThingsColor.textSecondary)
                                .frame(height: 30)
                        }
                    }
                }
            }
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(shown) { row($0) }
                }
            }
            .scrollIndicators(.never)
            HStack(spacing: 10) {
                Spacer()
                let all = Set(shown.map(\.id))
                ABGlassButton(title: all.isSubset(of: chosen) ? "Niets" : "Alles") {
                    if all.isSubset(of: chosen) { chosen.subtract(all) } else { chosen.formUnion(all) }
                }
                ABPrimaryButton(title: saving ? "Bezig…" : "\(chosen.count) verwerken", action: save)
                    .disabled(chosen.isEmpty || saving)
            }
        }
        .padding(24)
        .frame(width: 880, height: 660)
        .onAppear { book = store.defaultBook }
    }

    private func row(_ candidate: ImportCandidate) -> some View {
        let on = Binding(get: { chosen.contains(candidate.id) }, set: { now in
            if now { chosen.insert(candidate.id) } else { chosen.remove(candidate.id) }
        })
        return HStack(spacing: 12) {
            ABAvatar(contact: candidate.card, size: 34, fill: ThingsColor.backgroundContent)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(candidate.card.displayName).font(.werk(size: 14, weight: .semibold))
                        .foregroundStyle(ThingsColor.textPrimary)
                    switch candidate.kind {
                    case .new: ABBadge(text: "Nieuw")
                    case .fills: ABBadge(text: "Vult aan", blue: true)
                    case .present: ABBadge(text: "Staat er al", white: true)
                    }
                }
                Text(candidate.summary).font(.werk(size: 12.5)).foregroundStyle(ThingsColor.textSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            ABCheck(isOn: on)
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
        .background(ThingsColor.backgroundSidebar, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { on.wrappedValue.toggle() }
    }

    private func save() {
        guard let target = book ?? store.defaultBook else { return }
        saving = true
        var merges: [String: ABContact] = [:]
        var created: [ABContact] = []
        for candidate in batch.candidates where chosen.contains(candidate.id) {
            var card = candidate.card
            if let domain = candidate.domain {
                card.organization = companies[domain]?.trimmingCharacters(in: .whitespaces) ?? ""
            }
            if let existing = candidate.existing {
                // Twee personen uit het bestand bij dezelfde kaart: beide erin.
                merges[existing.id] = ImportCandidate.merge(merges[existing.id] ?? existing, card)
            } else {
                var new = card
                new.container = target
                created.append(new)
            }
        }
        Task {
            do {
                try await store.apply(created.map { .create($0) } + merges.values.map { .update($0) })
                AppState.shared.announce("\(created.count) toegevoegd, \(merges.count) aangevuld")
                onClose()
            } catch {
                AppState.shared.announce("Importeren mislukt: \(error.localizedDescription)", seconds: 4)
                saving = false
            }
        }
    }
}

// MARK: - VoIP

/// Wat je ziet (alle contacten, of het gekozen adresboek) als import voor het VoIP-telefoonboek, in Downloads.
@MainActor
enum VoIPExportAction {
    /// Regel 10: eerst het huidige VoIP-adresboek kiezen (de export van het platform); wat daarin staat, komt er niet
    /// opnieuw in.
    static func runBesideCurrentBook(_ contacts: [ABContact]) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ContactFileReader.types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let book = try await Task.detached(priority: .userInitiated) { try ContactFileReader.read(url) }.value
                let existing = Set(book.flatMap(VoIPExport.numbers(of:)))
                guard !existing.isEmpty else {
                    AppState.shared.announce("Geen nummers gevonden in \(url.lastPathComponent)", seconds: 4)
                    return
                }
                run(contacts, existing: existing)
            } catch {
                AppState.shared.announce(error.localizedDescription, seconds: 4)
            }
        }
    }

    static func run(_ contacts: [ABContact], existing: Set<String> = []) {
        let result = VoIPExport.make(contacts, existing: existing)
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?
            .resolvingSymlinksInPath() else { return }
        do {
            let csv = try write(result.csv, name: "nieuwe_contacten", in: downloads)
            _ = try write(result.skipped, name: "niet_geplaatste_contacten", in: downloads)
            NSWorkspace.shared.activateFileViewerSelecting([csv])
            let known = result.reasons[VoIPExport.knownReason] ?? 0
            let skipped = result.reasons.values.reduce(0, +) - known
            AppState.shared.announce(existing.isEmpty
                ? "VoIP: \(result.people) personen, \(result.companies) bedrijven, \(skipped) niet geplaatst"
                : "VoIP: \(result.people + result.companies) nieuw, \(known) al in VoIP, \(skipped) niet geplaatst",
                seconds: 4)
        } catch {
            AppState.shared.announce("Exporteren mislukt: \(error.localizedDescription)", seconds: 4)
        }
    }

    /// Nooit een bestaand bestand overschrijven: dan "nieuwe_contacten 2.csv".
    private static func write(_ text: String, name: String, in folder: URL) throws -> URL {
        var url = folder.appendingPathComponent("\(name).csv")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) \(number).csv")
            number += 1
        }
        try Data(text.utf8).write(to: url, options: .withoutOverwriting)
        return url
    }
}

// MARK: - Raster

/// Het hele adresboek (wat je ziet) als raster om in te typen, met zoeken en vervangen. Wijzigingen blijven in het
/// geheugen (`AddressBookNavigation.gridDrafts`) tot je ze bewaart; ⌘Z zet bewaarde wijzigingen terug.
struct ContactsGrid: View {
    let contacts: [ABContact]
    @Bindable private var nav = AddressBookNavigation.shared
    private let store = AddressBookStore.shared
    @State private var find = ""
    @State private var replacement = ""
    @State private var column: Int?
    @State private var saving = false
    /// Net vervangen: blijft staan, ook al past het niet meer op de zoektekst.
    @State private var replaced: Set<String> = []

    static let columns: [(title: String, path: WritableKeyPath<ContactCard, String>, width: CGFloat)] = [
        ("Voornaam", \.givenName, 130), ("Achternaam", \.familyName, 150), ("Bedrijf", \.organization, 190),
        ("Functie", \.jobTitle, 150), ("E-mail", \.email, 230), ("Telefoon", \.workPhone, 140),
        ("Mobiel", \.mobilePhone, 140), ("Website", \.website, 190), ("Straat", \.street, 190),
        ("Postcode", \.postalCode, 90), ("Plaats", \.city, 130), ("Land", \.country, 110),
    ]

    private var paths: [WritableKeyPath<ContactCard, String>] {
        column.map { [Self.columns[$0].path] } ?? Self.columns.map(\.path)
    }

    private func value(_ contact: ABContact) -> ContactCard { nav.gridDrafts[contact.id] ?? ContactFields.card(from: contact) }

    private func matches(_ card: ContactCard) -> Bool {
        find.isEmpty || paths.contains { card[keyPath: $0].localizedCaseInsensitiveContains(find) }
    }

    var body: some View {
        // Zonder zoektekst niets doorrekenen: dit loopt bij elke letter in een cel.
        let rows = find.isEmpty ? contacts : contacts.filter { replaced.contains($0.id) || matches(value($0)) }
        VStack(spacing: 10) {
            toolbar(rows)
                .onChange(of: find) { replaced = [] }
                .onChange(of: column) { replaced = [] }
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(rows) { row($0) }
                    } header: {
                        header
                    }
                }
            }
            .abPanel(white: true)
        }
    }

    private func toolbar(_ rows: [ABContact]) -> some View {
        HStack(spacing: 10) {
            field("Zoeken", text: $find)
            field("Vervang door", text: $replacement)
            Menu {
                Button("Alle velden") { column = nil }
                ForEach(Self.columns.indices, id: \.self) { index in
                    Button(Self.columns[index].title) { column = index }
                }
            } label: {
                Text(column.map { Self.columns[$0].title } ?? "Alle velden").font(.werk(size: 13, weight: .semibold))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(height: 34)
            .abGlass(Capsule())
            ABGlassButton(title: "Vervang", leading: "arrow.2.squarepath") { replaceAll(rows) }
                .disabled(find.isEmpty)
            Text("\(rows.count.formatted(.number.locale(Locale(identifier: "nl_NL")))) rijen")
                .font(.werk(size: 13)).foregroundStyle(ThingsColor.textSecondary)
            Spacer(minLength: 0)
            if !nav.gridDrafts.isEmpty {
                ABRoundButton(systemImage: "arrow.uturn.backward", help: "Wijzigingen weggooien") { nav.gridDrafts = [:] }
                ABPrimaryButton(title: saving ? "Bezig…" : "\(nav.gridDrafts.count) bewaren", action: save)
                    .disabled(saving)
            }
        }
    }

    private func field(_ label: String, text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            ABLabel(label)
            TextField("", text: text).textFieldStyle(.plain).font(.werk(size: 13))
        }
        .padding(.horizontal, 14)
        .frame(width: 240, height: 34)
        .abGlass(Capsule())
    }

    private var header: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 18)
            ForEach(Self.columns.indices, id: \.self) { index in
                ABLabel(Self.columns[index].title)
                    .padding(.horizontal, 8)
                    .frame(width: Self.columns[index].width, height: 34, alignment: .leading)
            }
        }
        .background(ThingsColor.mailPaper)
        .overlay(alignment: .bottom) { Rectangle().fill(ThingsColor.separator).frame(height: 1) }
    }

    private func row(_ contact: ABContact) -> some View {
        HStack(spacing: 0) {
            Circle().fill(nav.gridDrafts[contact.id] == nil ? .clear : ThingsColor.accent)
                .frame(width: 6, height: 6)
                .frame(width: 18)
            ForEach(Self.columns.indices, id: \.self) { index in
                let path = Self.columns[index].path
                TextField("", text: Binding(get: { value(contact)[keyPath: path] }, set: { text in
                    var card = value(contact)
                    card[keyPath: path] = text
                    nav.gridDrafts[contact.id] = card == ContactFields.card(from: contact) ? nil : card
                }))
                .textFieldStyle(.plain)
                .font(.werk(size: 13))
                .foregroundStyle(ThingsColor.textPrimary)
                .padding(.horizontal, 8)
                .frame(width: Self.columns[index].width, height: 30, alignment: .leading)
                .overlay(alignment: .trailing) { Rectangle().fill(ThingsColor.separator).frame(width: 1) }
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(ThingsColor.separator).frame(height: 1) }
    }

    private func replaceAll(_ rows: [ABContact]) {
        var changed = 0
        for contact in rows {
            var card = value(contact)
            for path in paths {
                card[keyPath: path] = card[keyPath: path].replacingOccurrences(of: find, with: replacement,
                                                                               options: .caseInsensitive)
            }
            if card != value(contact) {
                changed += 1
                replaced.insert(contact.id)
            }
            nav.gridDrafts[contact.id] = card == ContactFields.card(from: contact) ? nil : card
        }
        AppState.shared.announce("\(changed) rijen aangepast, nog niet bewaard")
    }

    private func save() {
        saving = true
        let byID = Dictionary(store.contacts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let old = nav.gridDrafts.keys.compactMap { byID[$0] }
        let new = old.compactMap { contact in nav.gridDrafts[contact.id].map { ContactFields.apply($0, to: contact) } }
        Task {
            defer { saving = false }
            do {
                try await store.apply(new.map { .update($0) })
                nav.gridDrafts = [:]
                UndoCenter.shared.record("Contacten bewerken", undo: {
                    Task { try? await AddressBookStore.shared.apply(old.map { .update($0) }) }
                }, redo: {
                    Task { try? await AddressBookStore.shared.apply(new.map { .update($0) }) }
                })
                AppState.shared.announce("\(new.count) contacten bewaard")
            } catch {
                AppState.shared.announce("Bewaren mislukt: \(error.localizedDescription)", seconds: 4)
            }
        }
    }
}
