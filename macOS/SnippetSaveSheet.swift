import AppKit
import SwiftUI
import WebKit

/// "Bewaar als snippet…" (rechtermuisknop op een selectie in een mail of in het opstelveld): titel geven en bewaren.
enum SnippetSaving {
    static let menuTitle = "Bewaar als snippet…"

    /// Als sheet over het venster waar de selectie in staat.
    @MainActor
    static func present(_ text: NSAttributedString, over window: NSWindow?) {
        let plain = text.string.replacingOccurrences(of: "\u{FFFC}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.length > 0, !plain.isEmpty || text.containsAttachments(in: NSRange(location: 0, length: text.length)) else {
            NSSound.beep()
            return
        }
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 360), styleMask: [.titled],
                             backing: .buffered, defer: false)
        let close: () -> Void = { [weak sheet] in
            guard let sheet else { return }
            if let parent = sheet.sheetParent { parent.endSheet(sheet) } else { sheet.close() }
        }
        sheet.contentViewController = NSHostingController(
            rootView: SnippetSaveView(text: text, title: suggestedTitle(plain), onDone: close))
        if let window = window ?? NSApp.keyWindow {
            window.beginSheet(sheet)
        } else {
            sheet.center()
            sheet.makeKeyAndOrderFront(nil)
        }
    }

    /// De eerste woorden van de selectie.
    static func suggestedTitle(_ plain: String) -> String {
        let words = plain.split(whereSeparator: \.isWhitespace).prefix(5).joined(separator: " ")
        return words.count > 40 ? String(words.prefix(40)) : words
    }

    /// De selectie in een mail (webweergave) als tekst met opmaak; afbeeldingen in de mail zelf (data-URL) gaan mee.
    @MainActor
    static func selection(in webView: WKWebView) async -> NSAttributedString? {
        let script = """
        (function () {
          var s = window.getSelection();
          if (!s || s.rangeCount === 0 || s.isCollapsed) { return ''; }
          var box = document.createElement('div');
          for (var i = 0; i < s.rangeCount; i++) { box.appendChild(s.getRangeAt(i).cloneContents()); }
          return box.innerHTML;
        })()
        """
        guard let html = try? await webView.evaluateJavaScript(script) as? String, !html.isEmpty,
              let data = ("<meta charset=\"utf-8\">" + html).data(using: .utf8) else { return nil }
        return NSAttributedString(html: data, options: [.documentType: NSAttributedString.DocumentType.html,
                                                        .characterEncoding: String.Encoding.utf8.rawValue],
                                  documentAttributes: nil)
    }

    /// Het menu-onderdeel, bovenaan het menu van de rechtermuisknop.
    static func addItem(to menu: NSMenu, target: AnyObject, action: Selector) {
        let item = NSMenuItem(title: menuTitle, action: action, keyEquivalent: "")
        item.target = target
        menu.insertItem(.separator(), at: 0)
        menu.insertItem(item, at: 0)
    }
}

private struct SnippetSaveView: View {
    let text: NSAttributedString
    @State var title: String
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("NIEUWE SNIPPET")
                .font(.werk(size: 13, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(ThingsColor.textPrimary)
            label("Titel")
                .padding(.top, 4)
            TextField("", text: $title)
                .textFieldStyle(.roundedBorder)
                .font(.werk(size: 13))
                .onSubmit(save)
            label("Inhoud")
                .padding(.top, 4)
            SnippetPreview(text: text)
                .frame(height: 170)
                .background(ThingsColor.mailPaper, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ThingsColor.separator))
            HStack {
                Spacer()
                Button("Annuleer", action: onDone)
                    .keyboardShortcut(.cancelAction)
                Button("Bewaar", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 6)
        }
        .padding(16)
        .frame(width: 460)
        .background(ThingsColor.backgroundContent)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.werk(size: 12, weight: .semibold))
            .foregroundStyle(Color.fieldLabel)
    }

    private func save() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        MailSnippets.shared.add(title: name, text: text)
        AppState.shared.announce("Snippet bewaard: \(name)")
        onDone()
    }
}

/// De inhoud van een snippet zoals hij in de mail komt (alleen lezen, scrolt als hij lang is).
struct SnippetPreview: NSViewRepresentable {
    let text: NSAttributedString

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        if let textView = scroll.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.drawsBackground = false
            textView.textContainerInset = NSSize(width: 6, height: 8)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView, let storage = textView.textStorage,
              !storage.isEqual(to: text) else { return }
        storage.setAttributedString(text)
        InlineImages.adopt(in: storage, maxWidth: 400)
    }
}
