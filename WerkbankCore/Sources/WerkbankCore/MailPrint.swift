import Foundation

/// Eén mail zoals hij op papier komt (ontwerp "Werkbank afdrukken" op het Design-canvas).
public struct MailPrintItem: Equatable {
    public var from: MailAddress
    /// Aan en Cc zoals ze in de kop staan ("Naam <adres>, …").
    public var to: String
    public var cc: String
    public var date: Date?
    /// De HTML van de mail (bij een gesprek alleen het nieuwe deel, zonder citaten).
    public var bodyHTML: String
    public var files: [(name: String, bytes: Int)]

    public init(from: MailAddress, to: String, cc: String, date: Date?, bodyHTML: String,
                files: [(name: String, bytes: Int)] = []) {
        self.from = from
        self.to = to
        self.cc = cc
        self.date = date
        self.bodyHTML = bodyHTML
        self.files = files
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.from == rhs.from && lhs.to == rhs.to && lhs.cc == rhs.cc && lhs.date == rhs.date
            && lhs.bodyHTML == rhs.bodyHTML && lhs.files.map(\.name) == rhs.files.map(\.name)
            && lhs.files.map(\.bytes) == rhs.files.map(\.bytes)
    }
}

/// HTML om een mail of een heel gesprek af te drukken: A4, Geist, inkt op wit. De paginavoet (afdrukdatum, n / N)
/// tekent de app zelf op elke pagina.
public enum MailPrintHTML {
    /// `head`: wat de app in `<head>` zet (beveiligingsregel, letters als data-URL).
    public static func single(_ mail: MailPrintItem, subject: String, head: String,
                              calendar: Calendar = .current) -> String {
        let name = displayName(mail.from)
        var meta = row("Aan", names(mail.to, full: true))
        if !mail.cc.isEmpty { meta += row("Cc", names(mail.cc, full: true)) }
        let address = mail.from.name == nil ? "" : "<span class=\"muted small\">\(escape(mail.from.address))</span>"
        let body = """
        <header>
          <div class="top">
            <div class="who">\(avatar(mail.from))<div class="stack"><span class="name">\(escape(name))</span>\(address)</div></div>
            <span class="mono muted">\(mail.date.map { escape(longDate($0, calendar: calendar)) } ?? "")</span>
          </div>
          <h1>\(escape(subject))</h1>
          <div class="meta">\(meta)</div>
        </header>
        <div class="rule"></div>
        <div class="body">\(mail.bodyHTML)</div>
        \(files(mail.files, labelled: true))
        """
        return document(body, head: head)
    }

    public static func thread(_ mails: [MailPrintItem], subject: String, head: String,
                              calendar: Calendar = .current) -> String {
        var people: [String] = []
        for mail in mails {
            for person in [displayName(mail.from)] + names(mail.to, full: false) + names(mail.cc, full: false)
            where !people.contains(person) {
                people.append(person)
            }
        }
        let dates = mails.compactMap(\.date)
        var summary = "Gesprek · \(mails.count) berichten"
        if let first = dates.min(), let last = dates.max() {
            summary += " · " + range(first, last, calendar: calendar)
        }
        let articles = mails.map { mail in
            var to = names(mail.to, full: false)
            if !mail.cc.isEmpty { to.append("cc " + names(mail.cc, full: false).joined(separator: ", ")) }
            return """
            <article>
              <div class="whole"><div class="top head">
                <div class="who">\(avatar(mail.from))<div class="stack"><span class="name">\(escape(displayName(mail.from)))</span>\
            <span class="muted small">aan \(escape(to.joined(separator: ", ")))</span></div></div>
                <span class="mono muted nowrap">\(mail.date.map { escape(shortDate($0, calendar: calendar)) } ?? "")</span>
              </div></div>
              <div class="indent">
                <div class="body">\(mail.bodyHTML)</div>
                \(files(mail.files, labelled: false))
              </div>
            </article>
            """
        }.joined(separator: "\n")
        let body = """
        <header class="stack gap10">
          <span class="mono label">\(escape(summary))</span>
          <h1>\(escape(subject))</h1>
          <span class="muted small13">\(escape(people.joined(separator: ", ")))</span>
        </header>
        <div class="rule thin"></div>
        \(articles)
        """
        return document(body, head: head)
    }

    // MARK: - Datums

    /// "di 15 dec 2026 · 09:42"
    public static func longDate(_ date: Date, calendar: Calendar = .current) -> String {
        format(date, "EEE d MMM yyyy · HH:mm", calendar: calendar)
    }

    /// "15 december 2026 om 09:42"
    static func fullDate(_ date: Date, calendar: Calendar = .current) -> String {
        format(date, "d MMMM yyyy 'om' HH:mm", calendar: calendar)
    }

    /// "za 12 dec · 16:20"
    public static func shortDate(_ date: Date, calendar: Calendar = .current) -> String {
        format(date, "EEE d MMM · HH:mm", calendar: calendar)
    }

    /// "12 – 16 dec 2026", "28 nov – 3 dec 2026", "30 dec 2026 – 2 jan 2027", of één dag.
    public static func range(_ first: Date, _ last: Date, calendar: Calendar = .current) -> String {
        let a = calendar.dateComponents([.year, .month, .day], from: first)
        let b = calendar.dateComponents([.year, .month, .day], from: last)
        if a == b { return format(first, "d MMM yyyy", calendar: calendar) }
        if a.year != b.year {
            return format(first, "d MMM yyyy", calendar: calendar) + " – " + format(last, "d MMM yyyy", calendar: calendar)
        }
        if a.month != b.month {
            return format(first, "d MMM", calendar: calendar) + " – " + format(last, "d MMM yyyy", calendar: calendar)
        }
        return "\(a.day ?? 0) – " + format(last, "d MMM yyyy", calendar: calendar)
    }

    private static func format(_ date: Date, _ pattern: String, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        // "dec." en "di.": zonder punt, zoals in de rest van Werkbank.
        return formatter.string(from: date).replacingOccurrences(of: ".", with: "")
    }

    // MARK: - Stukjes

    static func initials(_ address: MailAddress) -> String {
        let words = (address.name ?? "").split(whereSeparator: { $0 == " " || $0 == "-" }).filter { $0.first?.isLetter == true }
        if let first = words.first, let last = words.last, words.count >= 2 {
            return (String(first.prefix(1)) + String(last.prefix(1))).uppercased()
        }
        return String((words.first.map(String.init) ?? address.address).prefix(1)).uppercased()
    }

    private static func displayName(_ address: MailAddress) -> String {
        address.name.map(EMLParser.decodeEncodedWords) ?? address.address
    }

    /// `full`: "Naam <adres>"; anders alleen de naam (of het adres als er geen naam is).
    private static func names(_ header: String, full: Bool) -> [String] {
        MailAddress.parse(header).valid.map { address in
            guard let name = address.name.map(EMLParser.decodeEncodedWords), !name.isEmpty else { return address.address }
            return full ? "\(name) <\(address.address)>" : name
        }
    }

    private static func row(_ label: String, _ values: [String]) -> String {
        "<span class=\"mono label\">\(label)</span><span>\(escape(values.joined(separator: ", ")))</span>"
    }

    private static func avatar(_ address: MailAddress) -> String {
        "<div class=\"avatar\">\(escape(initials(address)))</div>"
    }

    private static func files(_ files: [(name: String, bytes: Int)], labelled: Bool) -> String {
        guard !files.isEmpty else { return "" }
        let size = ByteCountFormatter()
        size.countStyle = .file
        let chips = files.map { file in
            "<span class=\"file\">\(fileIcon)\(escape(file.name))<span class=\"muted\">"
                + escape(size.string(fromByteCount: Int64(file.bytes))) + "</span></span>"
        }.joined()
        let label = labelled ? "<span class=\"mono label\">Bijlagen</span>" : ""
        return "<section class=\"whole attachments\"><div class=\"stack gap10\">\(label)<div class=\"files\">\(chips)</div></div></section>"
    }

    private static let fileIcon = """
    <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="#6e6e73" stroke-width="1.8" \
    stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 \
    2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5"/></svg>
    """

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func document(_ body: String, head: String) -> String {
        """
        <!doctype html><html lang="nl"><head><meta charset="utf-8">
        <meta name="color-scheme" content="light">
        \(head)
        <style>
        html { color-scheme: light; -webkit-print-color-adjust: exact; }
        body { margin: 0; background: #fff; color: #1d1d1f; font: 15px/1.6 Geist, -apple-system, sans-serif;
               word-wrap: break-word; }
        .mono { font-family: "Geist Mono", ui-monospace, monospace; font-size: 12px; }
        .muted { color: #6e6e73; }
        .small { font-size: 12px; line-height: 1.4; }
        .small13 { font-size: 13px; line-height: 1.45; }
        .label { color: #1A6FD6; font-weight: 500; }
        .nowrap { white-space: nowrap; }
        .stack { display: flex; flex-direction: column; min-width: 0; }
        .gap10 { gap: 10px; }
        header { display: flex; flex-direction: column; gap: 20px; break-inside: avoid; }
        header.gap10 { gap: 10px; }
        h1 { margin: 0; font-size: 26px; line-height: 1.25; font-weight: 600; letter-spacing: -0.4px; text-wrap: balance; }
        .top { display: flex; justify-content: space-between; align-items: center; gap: 16px; }
        .who { display: flex; align-items: center; gap: 10px; }
        .name { font-size: 15px; font-weight: 600; line-height: 1.35; }
        .avatar { width: 36px; height: 36px; border-radius: 18px; background: #eef1f5; color: #3a3a3c; flex: none;
                  display: flex; align-items: center; justify-content: center; font-size: 13px; font-weight: 600; }
        .meta { display: grid; grid-template-columns: 44px minmax(0, 1fr); row-gap: 6px; column-gap: 12px;
                font-size: 13px; line-height: 1.45; }
        .meta .mono { line-height: 19px; }
        .rule { height: 1px; background: #d2d2d7; margin: 24px 0 28px; }
        .rule.thin { margin: 24px 0 8px; }
        .body { text-wrap: pretty; }
        .body > :first-child { margin-top: 0; }
        .body > :last-child { margin-bottom: 0; }
        .body pre.plain { white-space: pre-wrap; font: inherit; margin: 0; }
        .body img { max-width: 100%; height: auto; }
        .body table { max-width: 100%; }
        .body blockquote { margin: 8px 0; padding-left: 14px; border-left: 2px solid #c7c7cc; color: #6e6e73; }
        .attachments { margin-top: 24px; }
        .files { display: flex; flex-wrap: wrap; gap: 8px; }
        .file { display: inline-flex; align-items: center; gap: 8px; height: 30px; padding: 0 14px 0 10px;
                border: 1px solid #d2d2d7; border-radius: 15px; font-size: 12px; }
        /* Bij afdrukken snijdt WebKit dwars door flex- en gridblokken; een inline-block is één regel en gaat heel
           naar de volgende pagina. */
        .whole { display: inline-block; width: 100%; vertical-align: top; }
        article { padding: 20px 0; border-bottom: 1px solid #e5e5ea; }
        article:last-child { border-bottom: none; }
        .head { align-items: flex-start; }
        .head > .mono { padding-top: 3px; }
        .indent { padding-left: 50px; }
        .indent .body { margin-top: 10px; }
        article .attachments { margin-top: 10px; }
        </style></head><body>\(body)</body></html>
        """
    }
}
