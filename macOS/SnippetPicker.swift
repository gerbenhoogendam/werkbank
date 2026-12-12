import AppKit
import SwiftUI
import WerkbankCore

/// Snippets invoegen in het opstelveld: `/` en dan Tab. De `/` en wat je daarna typt blijven gewone tekst; zolang je
/// zoekt staat dat stuk in een limoen vakje (een tijdelijke kleur van de weergave, niet in de mail) en staan de
/// resultaten in een venstertje eronder. Pijltjes kiezen, Enter of Tab voegt in, Esc laat de tekst staan.
@MainActor
final class SnippetPicker {
    /// #D3FF1E, op verzoek van de eigenaar: het vakje en de treffers in de resultaten, in elk thema.
    static let lime = NSColor(srgbRed: 0xD3 / 255, green: 1, blue: 0x1E / 255, alpha: 1)

    private weak var textView: NSTextView?
    private weak var controller: RichTextController?
    /// Waar de `/` staat; `nil`: niet aan het zoeken.
    private var start: Int?
    private let model = SnippetResultsModel()
    private var panel: NSPanel?

    var isActive: Bool { start != nil }

    /// Een `/` getypt (aan het begin van een regel of na een spatie), of Tab direct erna: zoeken. `false`: geen `/`,
    /// of nog geen snippets; dan doet Tab wat hij anders doet.
    func begin(in textView: NSTextView, controller: RichTextController?) -> Bool {
        let selection = textView.selectedRange()
        let text = textView.string as NSString
        guard selection.length == 0, selection.location > 0, !MailSnippets.shared.all.isEmpty,
              text.character(at: selection.location - 1) == 0x2F else { return false }
        if selection.location > 1,
           let before = UnicodeScalar(text.character(at: selection.location - 2)),
           !CharacterSet.whitespacesAndNewlines.contains(before) { return false }
        self.textView = textView
        self.controller = controller
        start = selection.location - 1
        model.selected = 0
        refresh()
        return true
    }

    /// Na typen of een andere cursorplek: zoeken met de nieuwe tekst, of stoppen als de cursor uit het vakje is.
    func refresh() {
        guard let start, let textView else { return }
        let text = textView.string as NSString
        let selection = textView.selectedRange()
        guard start < text.length, text.character(at: start) == 0x2F, selection.length == 0,
              selection.location > start else { return end() }
        let query = text.substring(with: NSRange(location: start + 1, length: selection.location - start - 1))
        guard !query.contains(where: \.isNewline), query.count <= 40 else { return end() }
        paint(NSRange(location: start, length: selection.location - start))
        if model.query != query { model.selected = 0 }
        model.query = query
        model.results = MailSnippets.shared.search(query).map { snippet in
            SnippetResultsModel.Row(id: snippet.id, title: snippet.title,
                                    preview: SnippetSearch.excerpt(snippet.plainText, around: query),
                                    image: MailSnippets.shared.image(for: snippet),
                                    insert: { [weak self] in self?.insert(snippet) })
        }
        model.selected = min(model.selected, max(0, model.results.count - 1))
        showPanel()
    }

    func move(_ step: Int) {
        guard !model.results.isEmpty else { return }
        model.selected = (model.selected + step + model.results.count) % model.results.count
    }

    func insertSelected() {
        guard model.results.indices.contains(model.selected) else { return end() }
        model.results[model.selected].insert()
    }

    /// Stoppen met zoeken; de getypte tekst blijft staan.
    func end() {
        if let textView, let layout = textView.layoutManager {
            let whole = NSRange(location: 0, length: (textView.string as NSString).length)
            layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: whole)
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: whole)
        }
        start = nil
        if let panel {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
    }

    private func insert(_ snippet: MailSnippet) {
        guard let start, let textView, let text = MailSnippets.attributed(snippet) else { return end() }
        let end = textView.selectedRange().location
        self.end()
        controller?.insertSnippet(text, replacing: NSRange(location: start, length: max(0, end - start)))
        textView.window?.makeFirstResponder(textView)
    }

    /// Het vakje: limoen met inkt erop, zo hoog als de regel.
    private func paint(_ range: NSRange) {
        guard let layout = textView?.layoutManager else { return }
        let whole = NSRange(location: 0, length: (textView!.string as NSString).length)
        layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: whole)
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: whole)
        layout.addTemporaryAttributes([.backgroundColor: Self.lime, .foregroundColor: NSColor.black], forCharacterRange: range)
    }

    /// Het venstertje met resultaten onder het vakje (een eigen venster, zodat het niet binnen het opstelveld blijft).
    private func showPanel() {
        guard let start, let textView, let window = textView.window else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let anchor = textView.firstRect(forCharacterRange: NSRange(location: start, length: 0), actualRange: nil)
        panel.setFrameTopLeftPoint(NSPoint(x: anchor.minX - 8, y: anchor.minY))
        if panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
        panel.orderFront(nil)
    }

    /// Vast zo groot als acht resultaten; doorzichtig waar geen resultaten staan (klikken gaan daar door).
    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: SnippetResultsView.width + 16, height: 420),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.contentView = NSHostingView(rootView: SnippetResultsView(model: model))
        return panel
    }
}

@MainActor
@Observable
final class SnippetResultsModel {
    struct Row: Identifiable {
        let id: UUID
        let title: String
        let preview: String
        let image: NSImage?
        let insert: () -> Void
    }

    var query = ""
    var results: [Row] = []
    var selected = 0
}

/// De resultaten: titel en een regel inhoud, de treffer limoen; rechts een plaatje als de snippet een afbeelding heeft.
struct SnippetResultsView: View {
    let model: SnippetResultsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.results.isEmpty {
                Text("Niets gevonden")
                    .font(.werk(size: 12))
                    .foregroundStyle(ThingsColor.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            ForEach(Array(model.results.prefix(8).enumerated()), id: \.element.id) { index, row in
                Button(action: row.insert) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(marked(row.title))
                                .font(.werk(size: 13, weight: .semibold))
                                .foregroundStyle(ThingsColor.textPrimary)
                            Text(marked(row.preview))
                                .font(.werk(size: 11.5))
                                .foregroundStyle(ThingsColor.textSecondary)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if let image = row.image {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 44, height: 30)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(ThingsColor.separator))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background {
                        if index == model.selected {
                            RoundedRectangle(cornerRadius: 5)
                                .fill(ThingsColor.tagBackground)
                                .overlay(alignment: .leading) {
                                    Rectangle().fill(ThingsColor.textPrimary).frame(width: 3)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { if $0 { model.selected = index } }
            }
        }
        .padding(4)
        .frame(width: Self.width, alignment: .leading)
        .background(ThingsColor.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ThingsColor.separator))
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    static let width: CGFloat = 380

    /// De treffer van de zoektekst limoen gemarkeerd, met inkt erop.
    private func marked(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        if let hit = SnippetSearch.find(model.query, in: text),
           let lower = AttributedString.Index(hit.lowerBound, within: attributed),
           let upper = AttributedString.Index(hit.upperBound, within: attributed) {
            attributed[lower..<upper].backgroundColor = Color(nsColor: SnippetPicker.lime)
            attributed[lower..<upper].foregroundColor = .black
        }
        return attributed
    }
}
