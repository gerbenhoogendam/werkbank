import AppKit
import PDFKit
import WebKit
import WerkbankCore

/// Een mail of het hele gesprek afdrukken (⌘P, of Afdrukken… in het menu van een mail), met het gewone printvenster van
/// macOS (printer of PDF). Ontwerp: "Werkbank afdrukken" op het Design-canvas. WebKit zet de HTML op A4-pagina's
/// (`MailPrintHTML`); `MailPrintPages` toont die in het printvenster met onderaan op elke pagina de afdrukdatum en
/// "n / N", en in het printvenster kies je tussen deze mail en het hele gesprek.
@MainActor
enum MailPrint {
    private static var busy = false

    static func start(_ ref: MailRef) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await run(ref)
            } catch {
                AppState.shared.announce("Afdrukken mislukt: \(error.localizedDescription)")
            }
        }
    }

    private static func run(_ ref: MailRef) async throws {
        let gmail = GmailSession.shared
        let account = ref.account ?? gmail.account(for: ref.messageID)
        let thread = (try? await gmail.threadMessages(threadID: ref.threadID, account: account, peek: true)) ?? []
        let head = Self.head
        let renderer = MailPrintRenderer()

        let single = try await item(id: ref.messageID, date: thread.first { $0.id == ref.messageID }?.date, quotes: true)
        let singlePDF = try await renderer.pdf(MailPrintHTML.single(single.item, subject: single.subject, head: head))

        var threadPDF: PDFDocument?
        if thread.count > 1 {
            var items: [MailPrintItem] = []
            for message in thread {
                items.append(try await item(id: message.id, date: message.date, quotes: false).item)
            }
            let subject = thread.first.map { $0.subject.isEmpty ? single.subject : $0.subject } ?? single.subject
            threadPDF = try await renderer.pdf(MailPrintHTML.thread(items, subject: subject, head: head))
        }

        let stamp = "Afgedrukt " + MailPrintHTML.longDate(Date())
        let pages = MailPrintPages(document: singlePDF, stamp: stamp)
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.paperSize = MailPrintRenderer.a4
        info.orientation = .portrait
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        let operation = NSPrintOperation(view: pages, printInfo: info)
        operation.jobTitle = single.subject
        operation.printPanel.options = [.showsCopies, .showsPageRange, .showsPreview]
        if let threadPDF {
            let choice = MailPrintChoice(count: thread.count) { whole in
                pages.document = whole ? threadPDF : singlePDF
            }
            operation.printPanel.addAccessoryController(choice)
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
    }

    /// Eén mail uitgelezen voor op papier. `quotes`: met citaten (één mail) of alleen het nieuwe deel (gesprek).
    private static func item(id: String, date: Date?, quotes: Bool) async throws -> (item: MailPrintItem, subject: String) {
        let raw = try await GmailSession.shared.rawMessageData(id: id)
        return await Task.detached(priority: .userInitiated) {
            let content = MailContentParser.parse(raw)
            let body = quotes ? content.displayHTML
                              : QuoteSplitter.split(html: content.displayHTML, subject: content.subject).main
            let from = MailAddress.parse(content.from).valid.first ?? MailAddress(address: content.from)
            let item = MailPrintItem(from: from, to: content.to, cc: content.cc, date: date,
                                     bodyHTML: MailImageLoader.route(body),
                                     files: content.files.map { (name: $0.name, bytes: $0.data.count) })
            return (item, content.subject.isEmpty ? EMLParser.emptySubject : content.subject)
        }.value
    }

    /// Beveiligingsregel (geen scripts, afbeeldingen via `MailImageLoader`) en Geist als data-URL: WebKit draait in een
    /// eigen proces en ziet de letters van de app niet.
    private static let head: String = {
        let faces: [(file: String, family: String, weight: Int)] = [
            ("Geist-Regular", "Geist", 400), ("Geist-Medium", "Geist", 500), ("Geist-SemiBold", "Geist", 600),
            ("GeistMono-Regular", "Geist Mono", 400), ("GeistMono-Medium", "Geist Mono", 500),
        ]
        let css = faces.compactMap { face -> String? in
            guard let url = Bundle.main.url(forResource: face.file, withExtension: "ttf"),
                  let data = try? Data(contentsOf: url) else { return nil }
            return "@font-face { font-family: \"\(face.family)\"; font-weight: \(face.weight); "
                + "src: url(data:font/ttf;base64,\(data.base64EncodedString())); }"
        }.joined(separator: "\n")
        return """
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data: https: http: \
        \(MailImageLoader.scheme):; style-src 'unsafe-inline'; font-src data:">
        <style>\(css)</style>
        """
    }()
}

/// Zet HTML met WebKit op A4-pagina's en geeft de PDF terug. Een onzichtbaar venster is nodig: zonder venster blijft
/// afdrukken van een WKWebView hangen.
@MainActor
private final class MailPrintRenderer: NSObject, WKNavigationDelegate {
    static let a4 = NSSize(width: 595.28, height: 841.89)

    private let window: NSWindow
    private let web: WKWebView
    private var loaded: CheckedContinuation<Void, Error>?
    private var printed: CheckedContinuation<Bool, Never>?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.setURLSchemeHandler(MailImageLoader(), forURLScheme: MailImageLoader.scheme)
        web = WKWebView(frame: NSRect(origin: .zero, size: Self.a4), configuration: configuration)
        window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: Self.a4.width, height: Self.a4.height),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        super.init()
        window.contentView = web
        web.navigationDelegate = self
    }

    func pdf(_ html: String) async throws -> PDFDocument {
        try await withCheckedThrowingContinuation { continuation in
            loaded = continuation
            web.loadHTMLString(html, baseURL: nil)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mail-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let info = NSPrintInfo()
        info.paperSize = Self.a4
        // Marges van het ontwerp (64, 72 en 48 px); onderaan ruimte voor de voet die `MailPrintPages` tekent.
        info.topMargin = 48
        info.leftMargin = 54
        info.rightMargin = 54
        info.bottomMargin = 72
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        let operation = web.printOperation(with: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.view?.frame = web.bounds
        let ok = await withCheckedContinuation { continuation in
            printed = continuation
            operation.runModal(for: window, delegate: self,
                               didRun: #selector(printOperationDidRun(_:success:contextInfo:)), contextInfo: nil)
        }
        guard ok, let document = PDFDocument(url: url), document.pageCount > 0 else { throw GmailError.invalidResponse }
        return document
    }

    @objc private func printOperationDidRun(_ operation: NSPrintOperation, success: Bool,
                                            contextInfo: UnsafeMutableRawPointer?) {
        printed?.resume(returning: success)
        printed = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded?.resume()
        loaded = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: error)
        loaded = nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // Alleen onze eigen HTML; links volgen hoort niet bij afdrukken.
        decisionHandler(action.navigationType == .other ? .allow : .cancel)
    }
}

/// De pagina's in het printvenster: de PDF van WebKit, met onderaan op elke pagina een lijntje, de afdrukdatum en
/// "n / N" (Geist Mono 9 pt, zoals in het ontwerp).
private final class MailPrintPages: NSView {
    var document: PDFDocument {
        didSet { resize() }
    }
    private let stamp: String
    private var pageSize: NSSize { document.page(at: 0)?.bounds(for: .mediaBox).size ?? MailPrintRenderer.a4 }

    init(document: PDFDocument, stamp: String) {
        self.document = document
        self.stamp = stamp
        super.init(frame: .zero)
        resize()
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    private func resize() {
        setFrameSize(NSSize(width: pageSize.width, height: pageSize.height * CGFloat(max(document.pageCount, 1))))
        needsDisplay = true
    }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: max(document.pageCount, 1))
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        NSRect(x: 0, y: CGFloat(page - 1) * pageSize.height, width: pageSize.width, height: pageSize.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let count = document.pageCount
        for index in 0..<count {
            let rect = rectForPage(index + 1)
            guard rect.intersects(dirtyRect), let page = document.page(at: index) else { continue }
            NSColor.white.setFill()
            rect.fill()
            context.saveGState()
            context.translateBy(x: rect.minX, y: rect.maxY)
            context.scaleBy(x: 1, y: -1)
            page.draw(with: .mediaBox, to: context)
            context.restoreGState()
            footer(in: rect, page: index + 1, of: count)
        }
    }

    private func footer(in rect: NSRect, page: Int, of count: Int) {
        let side: CGFloat = 54
        let lineY = rect.maxY - 48
        NSColor(srgbRed: 0xE5 / 255, green: 0xE5 / 255, blue: 0xEA / 255, alpha: 1).setFill()
        NSRect(x: rect.minX + side, y: lineY, width: rect.width - side * 2, height: 0.75).fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont(name: "GeistMono-Regular", size: 9) ?? .monospacedSystemFont(ofSize: 9, weight: .regular),
            .foregroundColor: NSColor(srgbRed: 0x6E / 255, green: 0x6E / 255, blue: 0x73 / 255, alpha: 1),
        ]
        let y = lineY + 9
        (stamp as NSString).draw(at: NSPoint(x: rect.minX + side, y: y), withAttributes: attributes)
        let number = "\(page) / \(count)" as NSString
        let width = number.size(withAttributes: attributes).width
        number.draw(at: NSPoint(x: rect.maxX - side - width, y: y), withAttributes: attributes)
    }
}

/// In het printvenster: deze mail of het hele gesprek. Het voorbeeld past zich meteen aan.
private final class MailPrintChoice: NSViewController, NSPrintPanelAccessorizing {
    @objc dynamic var wholeThread = false
    private let count: Int
    private let onChange: (Bool) -> Void
    private var single: NSButton!
    private var whole: NSButton!

    init(count: Int, onChange: @escaping (Bool) -> Void) {
        self.count = count
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
        title = "Mail"
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        single = NSButton(radioButtonWithTitle: "Deze mail", target: self, action: #selector(picked(_:)))
        whole = NSButton(radioButtonWithTitle: "Hele gesprek (\(count))", target: self, action: #selector(picked(_:)))
        single.state = .on
        let label = NSTextField(labelWithString: "Afdrukken:")
        label.alignment = .right
        let radios = NSStackView(views: [single, whole])
        radios.orientation = .vertical
        radios.alignment = .leading
        radios.spacing = 6
        let row = NSStackView(views: [label, radios])
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        view = row
    }

    @objc private func picked(_ sender: NSButton) {
        let now = sender === whole
        guard now != wholeThread else { return }
        onChange(now)
        wholeThread = now
    }

    func localizedSummaryItems() -> [[NSPrintPanel.AccessorySummaryKey: String]] {
        [[.itemName: "Afdrukken", .itemDescription: wholeThread ? "Hele gesprek" : "Deze mail"]]
    }

    func keyPathsForValuesAffectingPreview() -> Set<String> { ["wholeThread"] }
}
