import AppKit
import SwiftUI

/// Voorkeuren › Mail › Snippets: hoeveel er zijn en de knop naar het venster Snippets (te smal om hier te bewerken).
struct SnippetsSection: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section("Snippets") {
            HStack {
                Text("\(MailSnippets.shared.all.count) snippets")
                Spacer()
                Button("Bewerk snippets…") { openWindow(id: "snippets") }
            }
        }
    }
}

/// Het venster Snippets: links de lijst (op titel), rechts titel en inhoud, met dezelfde opmaak als het opstelveld
/// (afbeeldingen plakken of erop loslaten). Bewaart vanzelf terwijl je typt.
struct SnippetsEditor: View {
    private let store = MailSnippets.shared
    @State private var selection: UUID?
    @State private var title = ""
    @State private var bodyText = ""
    @State private var rich = RichTextController()
    /// Iets veranderd (tekst of opmaak): even later bewaren.
    @State private var edits = 0

    var body: some View {
        Group {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    List(selection: $selection) {
                        ForEach(store.all) { snippet in
                            HStack {
                                Text(snippet.title.isEmpty ? " " : snippet.title)
                                    .lineLimit(1)
                                Spacer()
                                if store.image(for: snippet) != nil {
                                    Image(systemName: "photo")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tag(snippet.id)
                        }
                    }
                    .listStyle(.plain)
                    Divider()
                    HStack(spacing: 0) {
                        Button { add() } label: { Image(systemName: "plus").frame(width: 24, height: 20) }
                            .accessibilityLabel("Snippet toevoegen")
                        Divider().frame(height: 16)
                        Button { remove() } label: { Image(systemName: "minus").frame(width: 24, height: 20) }
                            .accessibilityLabel("Snippet verwijderen")
                            .disabled(selected == nil)
                        Spacer()
                    }
                    .buttonStyle(.borderless)
                    .padding(4)
                }
                .frame(width: 220)
                Divider()
                if selected != nil {
                    editor
                } else {
                    Color.clear
                }
            }
        }
        .background(ThingsColor.backgroundContent)
        .onChange(of: selection) { old, _ in
            save(id: old)
            load()
        }
        .task(id: edits) {
            guard edits > 0 else { return }
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            save(id: selection)
        }
        .onDisappear { save(id: selection) }
    }

    private var selected: MailSnippet? { store.all.first { $0.id == selection } }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 6) {
            label("Titel")
            TextField("", text: $title)
                .textFieldStyle(.roundedBorder)
                .onChange(of: title) { _, _ in edits += 1 }
            label("Inhoud")
                .padding(.top, 4)
            VStack(spacing: 0) {
                RichTextToolbar(controller: rich)
                Divider()
                ScrollView {
                    ReplyTextView(text: $bodyText, controller: rich, onTab: { false }, onTyped: { edits += 1 })
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
            }
            .background(ThingsColor.mailPaper, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.3)))
        }
        .padding(12)
        // Een andere snippet: een nieuw tekstvak (geen ongedaan maken over snippets heen).
        .id(selection)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.werk(size: 12, weight: .semibold))
            .foregroundStyle(Color.fieldLabel)
    }

    private func load() {
        guard let snippet = selected else { return }
        title = snippet.title
        let text = MailSnippets.attributed(snippet) ?? NSAttributedString()
        bodyText = text.string
        rich = RichTextController()
        if let data = snippet.content.isEmpty ? nil : snippet.content { rich.load(rtf: data, text: text.string) }
        edits = 0
    }

    private func save(id: UUID?) {
        // Bij het wisselen van snippet staat de vorige nog in het tekstvak: die wordt hier bewaard.
        guard let id, let snippet = store.all.first(where: { $0.id == id }),
              let storage = rich.textView?.textStorage else { return }
        store.update(snippet, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                     text: NSAttributedString(attributedString: storage))
    }

    private func add() {
        save(id: selection)
        let snippet = store.add(title: "Nieuwe snippet", text: NSAttributedString())
        selection = snippet.id
    }

    private func remove() {
        guard let snippet = selected else { return }
        selection = nil
        store.delete(snippet)
    }
}
