import AppKit
import CoreData
import SwiftData
import WerkbankCore

/// Alle snippets voor in de mail, op titel. Eén keer opgehaald (het zijn er weinig) en opnieuw na een eigen wijziging
/// of als iCloud iets binnenbrengt.
@MainActor
@Observable
final class MailSnippets {
    static let shared = MailSnippets()

    private(set) var all: [MailSnippet] = []
    /// De eerste afbeelding per snippet (voor het plaatje in de zoekresultaten en de lijst in Voorkeuren).
    @ObservationIgnored private var images: [UUID: (stamp: Date, image: NSImage?)] = [:]
    @ObservationIgnored private var observer: NSObjectProtocol?
    private var context: ModelContext { Persistence.container.mainContext }

    private init() {
        reload()
        observer = NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil,
                                                          queue: .main) { _ in
            MainActor.assumeIsolated { MailSnippets.shared.reload() }
        }
    }

    @discardableResult
    func add(title: String, text: NSAttributedString) -> MailSnippet {
        let stored = Self.storable(text)
        let snippet = MailSnippet(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                  content: Self.data(from: stored), plainText: Self.plain(stored))
        context.insert(snippet)
        try? context.save()
        reload()
        return snippet
    }

    func update(_ snippet: MailSnippet, title: String, text: NSAttributedString) {
        let stored = Self.storable(text)
        let data = Self.data(from: stored)
        guard snippet.title != title || snippet.content != data else { return }
        snippet.title = title
        snippet.content = data
        snippet.plainText = Self.plain(stored)
        snippet.updatedAt = .now
        try? context.save()
        reload()
    }

    func delete(_ snippet: MailSnippet) {
        context.delete(snippet)
        try? context.save()
        reload()
    }

    /// Op titel én inhoud (`SnippetSearch`).
    func search(_ query: String) -> [MailSnippet] {
        SnippetSearch.matches(query, titles: all.map(\.title), texts: all.map(\.plainText)).map { all[$0] }
    }

    func image(for snippet: MailSnippet) -> NSImage? {
        if let cached = images[snippet.id], cached.stamp == snippet.updatedAt { return cached.image }
        var found: NSImage?
        if let text = Self.attributed(snippet), text.containsAttachments(in: NSRange(location: 0, length: text.length)) {
            text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, stop in
                guard let attachment = value as? NSTextAttachment,
                      let data = attachment.fileWrapper?.regularFileContents, let image = NSImage(data: data) else { return }
                found = image
                stop.pointee = true
            }
        }
        images[snippet.id] = (snippet.updatedAt, found)
        return found
    }

    private func reload() {
        let fetched = (try? context.fetch(FetchDescriptor<MailSnippet>())) ?? []
        all = fetched.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    // MARK: Inhoud

    static func attributed(_ snippet: MailSnippet) -> NSAttributedString? {
        RichTextController.attributed(from: snippet.content)
    }

    /// Met afbeeldingen (RTFD) als die er zijn, anders gewone RTF.
    private static func data(from text: NSAttributedString) -> Data {
        let range = NSRange(location: 0, length: text.length)
        let data = text.containsAttachments(in: range) ? text.rtfd(from: range, documentAttributes: [:])
                                                       : text.rtf(from: range, documentAttributes: [:])
        return data ?? Data()
    }

    private static func plain(_ text: NSAttributedString) -> String {
        text.string.replacingOccurrences(of: "\u{FFFC}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Afbeeldingen als bestand in de tekst (wat uit een mail komt heeft soms alleen een plaatje, geen bestand), zodat
    /// ze in de RTFD meegaan; afbeeldingen die niet te lezen zijn vallen weg.
    private static func storable(_ text: NSAttributedString) -> NSAttributedString {
        let copy = NSMutableAttributedString(attributedString: text)
        let whole = NSRange(location: 0, length: copy.length)
        guard copy.containsAttachments(in: whole) else { return copy }
        var replacements: [(NSRange, NSTextAttachment?)] = []
        copy.enumerateAttribute(.attachment, in: whole) { value, range, _ in
            guard let attachment = value as? NSTextAttachment else { return }
            let data = attachment.fileWrapper?.regularFileContents
                ?? attachment.image?.tiffRepresentation
                ?? (attachment.attachmentCell as? NSCell)?.image?.tiffRepresentation
            let name = attachment.fileWrapper?.preferredFilename ?? "afbeelding.png"
            replacements.append((range, data.flatMap { InlineImages.attachment(data: $0, name: name, maxWidth: 600) }))
        }
        for (range, attachment) in replacements.reversed() {
            if let attachment {
                copy.addAttribute(.attachment, value: attachment, range: range)
            } else {
                copy.deleteCharacters(in: range)
            }
        }
        return copy
    }
}
