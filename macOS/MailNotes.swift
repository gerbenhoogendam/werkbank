import CoreData
import SwiftData
import SwiftUI

/// Alle aantekeningen bij mailgesprekken, per thread. Eén keer opgehaald (het zijn er weinig) en opnieuw na een eigen
/// wijziging of als iCloud iets binnenbrengt, zodat elke rij in de maillijst niet zelf hoeft te zoeken.
@MainActor
@Observable
final class MailNotes {
    static let shared = MailNotes()

    private(set) var byThread: [String: [MailNote]] = [:]
    @ObservationIgnored private var observer: NSObjectProtocol?
    private var context: ModelContext { Persistence.container.mainContext }

    private init() {
        reload()
        observer = NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil,
                                                          queue: .main) { _ in
            MainActor.assumeIsolated { MailNotes.shared.reload() }
        }
    }

    func notes(for threadID: String) -> [MailNote] { byThread[threadID] ?? [] }

    func add(_ text: String, threadID: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !threadID.isEmpty else { return }
        context.insert(MailNote(threadID: threadID, text: text, author: Self.initials))
        try? context.save()
        reload()
    }

    func delete(_ note: MailNote) {
        context.delete(note)
        try? context.save()
        reload()
    }

    private func reload() {
        let all = (try? context.fetch(FetchDescriptor<MailNote>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        // Alleen bij echt andere aantekeningen: elke iCloud-melding (van welk model ook) zou anders elke mailregel opnieuw
        // laten tekenen.
        let fresh = Dictionary(grouping: all, by: \.threadID)
        if fresh != byThread { byThread = fresh }
    }

    /// Initialen uit de volledige naam van de gebruiker op deze Mac ("GH").
    static let initials: String = {
        let letters = NSFullUserName().split(separator: " ").compactMap(\.first).prefix(2)
        return letters.isEmpty ? "" : String(letters).uppercased()
    }()

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nl_NL")
        f.dateFormat = "d MMM HH:mm"
        return f
    }()

    /// "GH 11 dec 09:47".
    static func stamp(author: String, date: Date) -> String {
        let when = formatter.string(from: date).replacingOccurrences(of: ".", with: "")
        return author.isEmpty ? when : author + " " + when
    }
}

/// De aantekeningen onder een mail: stempel en tekst. Inklapbaar (maillijst): alleen de laatste op één regel, met
/// "+2" om de rest te tonen.
struct MailNoteLines: View {
    let notes: [MailNote]
    var collapsible = true
    var size: CGFloat = 11
    @State private var expanded = false

    var body: some View {
        let collapsed = collapsible && !expanded
        let shown = collapsed ? Array(notes.suffix(1)) : notes
        VStack(alignment: .leading, spacing: 3) {
            ForEach(shown) { note in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.werk(size: size - 1.5))
                        .foregroundStyle(Color.fieldLabel)
                    Text(MailNotes.stamp(author: note.author, date: note.createdAt))
                        .font(.werk(size: size, weight: .semibold))
                        .foregroundStyle(Color.fieldLabel)
                        .fixedSize()
                    Text(note.text)
                        .font(.werk(size: size))
                        .foregroundStyle(ThingsColor.textSecondary)
                        .lineLimit(collapsed ? 1 : nil)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                    if collapsible, notes.count > 1, note.id == shown.last?.id { toggle }
                }
                .contextMenu {
                    Button("Verwijder aantekening") { MailNotes.shared.delete(note) }
                }
            }
        }
    }

    private var toggle: some View {
        Button { expanded.toggle() } label: {
            Group {
                if expanded {
                    Image(systemName: "chevron.up").font(.werk(size: 8, weight: .bold))
                } else {
                    Text("+\(notes.count - 1)").font(.werk(size: 10, weight: .semibold))
                }
            }
            .foregroundStyle(ThingsColor.textSecondary)
            .padding(.horizontal, 6)
            .frame(height: 16)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(ThingsColor.tagBackground))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "Aantekeningen inklappen" : "Alle \(notes.count) aantekeningen tonen")
    }
}

/// Een nieuwe aantekening typen: de stempel staat er al voor; Enter bewaart, Esc stopt.
struct MailNoteField: View {
    let threadID: String
    var size: CGFloat = 11
    let onDone: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(MailNotes.stamp(author: MailNotes.initials, date: .now))
                .font(.werk(size: size, weight: .semibold))
                .foregroundStyle(Color.fieldLabel)
                .fixedSize()
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.werk(size: size + 1))
                .focused($focused)
                .onSubmit(save)
                .onExitCommand(perform: onDone)
                .accessibilityLabel("Aantekening")
            Button(action: save) {
                Image(systemName: "checkmark")
                    .font(.werk(size: size - 1, weight: .bold))
                    .foregroundStyle(Color.fieldLabel)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .iconHover()
            .accessibilityLabel("Aantekening bewaren")
        }
        .padding(.leading, 8)
        .padding(.trailing, 3)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(ThingsColor.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.fieldLabel, lineWidth: 1.5))
        .onAppear { focused = true }
    }

    private func save() {
        MailNotes.shared.add(text, threadID: threadID)
        text = ""
        onDone()
    }
}
