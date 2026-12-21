import AppKit
import Observation
import SwiftUI
import WerkbankCore

/// Opmaak in het opstelveld (`ReplyTextView`): de werkbalk (`RichTextToolbar`) stuurt dit aan, en bij versturen levert
/// het de HTML (`RichHTML`). Opsommingen en nummering zijn eigen alinea's met een teken ("•" of "1.") en een tab
/// ervoor, gemarkeerd met `listKey`; Return zet de lijst voort, Return op een lege regel of Backspace aan het begin
/// stopt hem.
@MainActor
@Observable
final class RichTextController {
    enum ListKind: String {
        case bullet, number
    }

    /// Wat de cursor of selectie nu heeft, voor de werkbalk.
    struct State: Equatable {
        var isBold = false
        var isItalic = false
        var isUnderline = false
        var isStrikethrough = false
        var list: ListKind?
        var family = RichTextController.defaultFamily
        var size: CGFloat = RichTextController.defaultSize
        var lineHeight: CGFloat = RichTextController.lineHeight
    }

    nonisolated static let defaultFamily = "Helvetica"
    nonisolated static let defaultSize: CGFloat = 13
    nonisolated static let listKey = NSAttributedString.Key("werkbank.list")
    /// Inspringen per stap, en de ruimte voor het lijstteken.
    nonisolated static let indentStep: CGFloat = 30
    nonisolated static let markerWidth: CGFloat = 20

    nonisolated static var defaultFont: NSFont {
        NSFont(name: defaultFamily, size: defaultSize) ?? .systemFont(ofSize: defaultSize)
    }

    nonisolated static var defaultAttributes: [NSAttributedString.Key: Any] {
        [.font: defaultFont, .foregroundColor: NSColor.textColor, .paragraphStyle: paragraphStyle(level: 0, list: false)]
    }

    /// Regelafstand als veelvoud van de gewone (1 = zoals de letter hem geeft). Geldt voor de hele mail; de laatste
    /// keuze in de werkbalk is de standaard voor de volgende mail.
    nonisolated static let lineHeightKey = "mail.lineHeight"
    nonisolated static let lineHeights: [CGFloat] = [1, 1.25, 1.5, 1.75, 2]
    nonisolated static var lineHeight: CGFloat {
        let stored = UserDefaults.standard.double(forKey: lineHeightKey)
        return stored > 0 ? stored : 1.5
    }

    private(set) var state = State()
    /// ⌘K in het tekstvak: de werkbalk opent het linkveld.
    private(set) var linkRequest = 0
    @ObservationIgnored weak var textView: NSTextView?
    /// Opmaak die geladen wordt zodra het tekstvak er is (losgehaald opstelvenster).
    @ObservationIgnored var pendingRTF: Data?
    @ObservationIgnored private var renumberScheduled = false

    func attach(_ textView: NSTextView) {
        self.textView = textView
        if let pendingRTF, let rich = Self.attributed(from: pendingRTF), rich.string == textView.string,
           let storage = textView.textStorage {
            storage.setAttributedString(rich)
            InlineImages.adopt(in: storage, maxWidth: 600)
        }
        pendingRTF = nil
        refreshState()
    }

    /// Tekst met opmaak terugzetten (losgehaald opstelvenster). `text`: dezelfde tekst zonder opmaak, zodat het
    /// tekstvak hem niet daarna nog eens zonder opmaak neerzet.
    func load(rtf: Data, text: String) {
        guard let textView, let storage = textView.textStorage else {
            pendingRTF = rtf
            return
        }
        guard let rich = Self.attributed(from: rtf), rich.string == text else { return }
        storage.setAttributedString(rich)
        InlineImages.adopt(in: storage, maxWidth: InlineImageCell.maximumWidth(in: textView))
        refreshState()
    }

    func requestLink() {
        linkRequest += 1
    }

    /// Klik onder de tekst: cursor achteraan.
    func focusEnd() {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
    }

    // MARK: Tekens

    func toggleBold() {
        let bold = !state.isBold
        change { $0[.font] = Self.font($0[.font] as? NSFont, bold: bold) }
    }

    func toggleItalic() {
        let italic = !state.isItalic
        change { $0[.font] = Self.font($0[.font] as? NSFont, italic: italic) }
    }

    func toggleUnderline() {
        let on = !state.isUnderline
        change { $0[.underlineStyle] = on ? NSUnderlineStyle.single.rawValue : nil }
    }

    func toggleStrikethrough() {
        let on = !state.isStrikethrough
        change { $0[.strikethroughStyle] = on ? NSUnderlineStyle.single.rawValue : nil }
    }

    func setFamily(_ family: String) {
        change { $0[.font] = Self.font($0[.font] as? NSFont, family: family) }
    }

    func setSize(_ size: CGFloat) {
        change { $0[.font] = Self.font($0[.font] as? NSFont, size: size) }
    }

    /// nil: de standaardkleur.
    func setColor(_ color: NSColor?) {
        change { $0[.foregroundColor] = color ?? NSColor.textColor }
    }

    /// nil: geen markering.
    func setHighlight(_ color: NSColor?) {
        change { $0[.backgroundColor] = color }
    }

    /// De link onder de cursor of in de selectie.
    var currentLink: String? {
        guard let textView, let storage = textView.textStorage, storage.length > 0 else { return nil }
        let location = min(textView.selectedRange().location, storage.length - 1)
        switch storage.attribute(.link, at: location, effectiveRange: nil) {
        case let url as URL: return url.absoluteString
        case let text as String: return text
        default: return nil
        }
    }

    /// Link op de selectie; zonder selectie komt het adres zelf als link in de tekst. Leeg: link weghalen.
    func setLink(_ address: String) {
        guard let textView, let storage = textView.textStorage else { return }
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = URL(string: trimmed.contains("://") || trimmed.hasPrefix("mailto:") ? trimmed : "https://" + trimmed)
        let selection = textView.selectedRange()
        if selection.length == 0 {
            guard !trimmed.isEmpty, let url else { return }
            var attributes = textView.typingAttributes
            attributes[.link] = url
            replace(selection, with: NSAttributedString(string: trimmed, attributes: attributes))
            textView.typingAttributes.removeValue(forKey: .link)
            return
        }
        guard textView.shouldChangeText(in: selection, replacementString: nil) else { return }
        storage.beginEditing()
        if trimmed.isEmpty || url == nil {
            storage.removeAttribute(.link, range: selection)
        } else if let url {
            storage.addAttribute(.link, value: url, range: selection)
        }
        storage.endEditing()
        textView.didChangeText()
        refreshState()
    }

    /// Regelafstand voor de hele mail (en de volgende mails). Alinea's met een vaste regelhoogte (geplakt) blijven.
    func setLineHeight(_ multiple: CGFloat) {
        UserDefaults.standard.set(Double(multiple), forKey: Self.lineHeightKey)
        guard let textView, let storage = textView.textStorage else { return }
        let whole = NSRange(location: 0, length: storage.length)
        if storage.length > 0, textView.shouldChangeText(in: whole, replacementString: nil) {
            storage.beginEditing()
            var location = 0
            let string = storage.string as NSString
            while location < string.length {
                let paragraph = string.paragraphRange(for: NSRange(location: location, length: 0))
                location = NSMaxRange(paragraph)
                let style = storage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil)
                    as? NSParagraphStyle ?? .default
                guard style.minimumLineHeight == 0, style.maximumLineHeight == 0,
                      let updated = style.mutableCopy() as? NSMutableParagraphStyle else { continue }
                updated.lineHeightMultiple = multiple
                storage.addAttribute(.paragraphStyle, value: updated, range: paragraph)
            }
            storage.endEditing()
            textView.didChangeText()
        }
        let style = (textView.typingAttributes[.paragraphStyle] as? NSParagraphStyle ?? .default)
            .mutableCopy() as? NSMutableParagraphStyle
        style?.lineHeightMultiple = multiple
        textView.typingAttributes[.paragraphStyle] = style
        refreshState()
    }

    /// Lettertype, stijl, kleuren en links terug naar standaard (lijsten en inspringen blijven).
    func clearFormatting() {
        change { attributes in
            attributes[.font] = Self.defaultFont
            attributes[.foregroundColor] = NSColor.textColor
            for key in [NSAttributedString.Key.underlineStyle, .strikethroughStyle, .backgroundColor, .link] {
                attributes[key] = nil
            }
        }
    }

    /// Past de tekenopmaak aan in de selectie, of zonder selectie in wat je hierna typt. ⌘Z draait het terug.
    private func change(_ transform: (inout [NSAttributedString.Key: Any]) -> Void) {
        guard let textView, let storage = textView.textStorage else { return }
        let ranges = textView.selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        if ranges.isEmpty {
            var attributes = textView.typingAttributes
            transform(&attributes)
            textView.typingAttributes = attributes
        } else {
            guard textView.shouldChangeText(inRanges: ranges.map { NSValue(range: $0) }, replacementStrings: nil)
            else { return }
            storage.beginEditing()
            for range in ranges {
                storage.enumerateAttributes(in: range) { attributes, run, _ in
                    var updated = attributes
                    transform(&updated)
                    storage.setAttributes(updated, range: run)
                }
            }
            storage.endEditing()
            textView.didChangeText()
        }
        refreshState()
    }

    private static func font(_ font: NSFont?, bold: Bool? = nil, italic: Bool? = nil, family: String? = nil,
                             size: CGFloat? = nil) -> NSFont {
        let manager = NSFontManager.shared
        var font = font ?? defaultFont
        if let family { font = manager.convert(font, toFamily: family) }
        if let size { font = manager.convert(font, toSize: size) }
        if let bold {
            font = bold ? manager.convert(font, toHaveTrait: .boldFontMask)
                : manager.convert(font, toNotHaveTrait: .boldFontMask)
        }
        if let italic {
            font = italic ? manager.convert(font, toHaveTrait: .italicFontMask)
                : manager.convert(font, toNotHaveTrait: .italicFontMask)
        }
        return font
    }

    // MARK: Alinea's

    func toggleList(_ kind: ListKind) {
        guard let textView else { return }
        let paragraphs = selectedParagraphs()
        guard let first = paragraphs.first, let last = paragraphs.last else { return }
        let allSame = paragraphs.allSatisfy { listKind(at: $0.location) == kind }
        let selection = textView.selectedRange()
        let delta = edit(textView) { text in
            // Van achter naar voren, zodat de eerdere bereiken kloppen.
            for paragraph in paragraphs.reversed() {
                self.removeMarker(in: paragraph, text: text)
                if !allSame { self.addMarker(kind, at: paragraph.location, text: text) }
            }
        }
        if selection.length > 0 {
            textView.setSelectedRange(NSRange(location: first.location,
                                              length: max(0, NSMaxRange(last) + delta - first.location)))
        } else {
            textView.setSelectedRange(NSRange(location: max(first.location, selection.location + delta), length: 0))
        }
        renumber()
        refreshState()
    }

    /// Inspringen (+1) of terug (-1), per alinea in de selectie.
    func indent(_ steps: Int) {
        guard let textView, let storage = textView.textStorage else { return }
        let paragraphs = selectedParagraphs().filter { $0.length > 0 }
        guard !paragraphs.isEmpty else {
            // Lege laatste regel: geldt voor wat je hierna typt.
            let style = (textView.typingAttributes[.paragraphStyle] as? NSParagraphStyle) ?? .default
            let level = max(0, style.firstLineHeadIndent + CGFloat(steps) * Self.indentStep)
            textView.typingAttributes[.paragraphStyle] = Self.paragraphStyle(level: level, list: false)
            return
        }
        // Alleen opmaak: het tekstvak registreert dat zelf voor ⌘Z.
        guard textView.shouldChangeText(inRanges: paragraphs.map { NSValue(range: $0) }, replacementStrings: nil)
        else { return }
        storage.beginEditing()
        for paragraph in paragraphs {
            let style = (storage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil)
                as? NSParagraphStyle) ?? .default
            let level = max(0, style.firstLineHeadIndent + CGFloat(steps) * Self.indentStep)
            let isList = listKind(at: paragraph.location) != nil
            storage.addAttribute(.paragraphStyle, value: Self.paragraphStyle(level: level, list: isList),
                                 range: paragraph)
        }
        storage.endEditing()
        textView.didChangeText()
        refreshState()
    }

    /// Return in een lijst: nieuw punt, of op een leeg punt de lijst stoppen. `true`: afgehandeld.
    func handleNewline() -> Bool {
        guard let textView, let storage = textView.textStorage, textView.selectedRange().length == 0 else {
            return false
        }
        let cursor = textView.selectedRange().location
        let paragraph = (storage.string as NSString).paragraphRange(for: NSRange(location: cursor, length: 0))
        guard let kind = listKind(at: paragraph.location) else { return false }
        let marker = markerLength(at: paragraph.location, text: storage)
        let content = (storage.string as NSString).substring(with: paragraph)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if content.count <= marker || markerText(content) == content {
            // Leeg punt: geen lijst meer.
            edit(textView) { self.removeMarker(in: paragraph, text: $0) }
            textView.setSelectedRange(NSRange(location: paragraph.location, length: 0))
            renumber()
            refreshState()
            return true
        }
        var attributes = storage.attributes(at: paragraph.location, effectiveRange: nil)
        attributes[.link] = nil
        let addition = NSMutableAttributedString(string: "\n", attributes: attributes)
        addition.append(NSAttributedString(string: kind == .bullet ? "•\t" : "0.\t", attributes: attributes))
        replace(NSRange(location: cursor, length: 0), with: addition)
        renumber()
        refreshState()
        return true
    }

    /// Backspace direct na het lijstteken: de alinea wordt weer gewone tekst. `true`: afgehandeld.
    func handleDeleteBackward() -> Bool {
        guard let textView, let storage = textView.textStorage, textView.selectedRange().length == 0 else {
            return false
        }
        let cursor = textView.selectedRange().location
        let paragraph = (storage.string as NSString).paragraphRange(for: NSRange(location: cursor, length: 0))
        guard listKind(at: paragraph.location) != nil,
              cursor == paragraph.location + markerLength(at: paragraph.location, text: storage) else { return false }
        edit(textView) { self.removeMarker(in: paragraph, text: $0) }
        textView.setSelectedRange(NSRange(location: paragraph.location, length: 0))
        renumber()
        refreshState()
        return true
    }

    /// Na typen of plakken: de nummering bijwerken (een beeld later, niet midden in een wijziging).
    func textDidChange() {
        guard !renumberScheduled else { return }
        renumberScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.renumberScheduled = false
            self?.renumber()
        }
    }

    /// Opeenvolgende genummerde alinea's krijgen 1., 2., 3. …
    private func renumber() {
        guard let textView, let storage = textView.textStorage else { return }
        let text = storage.string as NSString
        var changes: [(range: NSRange, marker: String)] = []
        var number = 0
        var location = 0
        while location < text.length {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            if listKind(at: paragraph.location) == .number {
                number += 1
                let length = markerLength(at: paragraph.location, text: storage)
                let expected = "\(number).\t"
                if length > 0, text.substring(with: NSRange(location: paragraph.location, length: length)) != expected {
                    changes.append((NSRange(location: paragraph.location, length: length), expected))
                }
            } else {
                number = 0
            }
            location = NSMaxRange(paragraph)
        }
        guard !changes.isEmpty else { return }
        let selection = textView.selectedRanges
        edit(textView) { copy in
            for change in changes.reversed() {
                copy.replaceCharacters(in: change.range, with: change.marker)
            }
        }
        // De cursor schuift mee met de lengteverschillen ervoor.
        let shift = { (location: Int) -> Int in
            changes.reduce(location) { result, change in
                change.range.location < location ? result + (change.marker as NSString).length - change.range.length
                    : result
            }
        }
        textView.selectedRanges = selection.map {
            let range = $0.rangeValue
            return NSValue(range: NSRange(location: shift(range.location), length: range.length))
        }
    }

    private func selectedParagraphs() -> [NSRange] {
        guard let textView, let storage = textView.textStorage else { return [] }
        let text = storage.string as NSString
        let selection = textView.selectedRange()
        let whole = text.paragraphRange(for: selection)
        var result: [NSRange] = []
        var location = whole.location
        repeat {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            result.append(paragraph)
            location = NSMaxRange(paragraph)
        } while location < NSMaxRange(whole)
        return result
    }

    private func listKind(at location: Int) -> ListKind? {
        guard let storage = textView?.textStorage, location < storage.length else { return nil }
        return (storage.attribute(Self.listKey, at: location, effectiveRange: nil) as? String).flatMap(ListKind.init)
    }

    /// Lengte van "•\t" of "12.\t" aan het begin van de alinea (0 als het er niet staat).
    private func markerLength(at location: Int, text: NSAttributedString) -> Int {
        let string = text.string as NSString
        let paragraph = string.paragraphRange(for: NSRange(location: location, length: 0))
        return (markerText(string.substring(with: paragraph)) as NSString).length
    }

    private func markerText(_ text: String) -> String {
        guard let range = text.range(of: #"^(•|\d+\.)\t"#, options: .regularExpression) else { return "" }
        return String(text[range])
    }

    private func addMarker(_ kind: ListKind, at location: Int, text: NSMutableAttributedString) {
        var attributes = location < text.length
            ? text.attributes(at: location, effectiveRange: nil) : (textView?.typingAttributes ?? [:])
        attributes[.link] = nil
        let marker = NSAttributedString(string: kind == .bullet ? "•\t" : "0.\t", attributes: attributes)
        text.insert(marker, at: location)
        let paragraph = (text.string as NSString).paragraphRange(for: NSRange(location: location, length: 0))
        let style = (attributes[.paragraphStyle] as? NSParagraphStyle) ?? .default
        text.addAttribute(.paragraphStyle, value: Self.paragraphStyle(level: style.firstLineHeadIndent, list: true),
                          range: paragraph)
        text.addAttribute(Self.listKey, value: kind.rawValue, range: paragraph)
    }

    private func removeMarker(in paragraph: NSRange, text: NSMutableAttributedString) {
        let length = markerLength(at: paragraph.location, text: text)
        if length > 0 { text.deleteCharacters(in: NSRange(location: paragraph.location, length: length)) }
        let rest = (text.string as NSString).paragraphRange(for: NSRange(location: paragraph.location, length: 0))
        guard rest.length > 0 else { return }
        text.removeAttribute(Self.listKey, range: rest)
        let style = (text.attribute(.paragraphStyle, at: rest.location, effectiveRange: nil) as? NSParagraphStyle)
            ?? .default
        text.addAttribute(.paragraphStyle, value: Self.paragraphStyle(level: style.firstLineHeadIndent, list: false),
                          range: rest)
    }

    /// Inspringen op `level`; een lijst krijgt een hangende inspringing zodat de tekst naast het teken uitlijnt.
    nonisolated static func paragraphStyle(level: CGFloat, list: Bool) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = level
        style.headIndent = list ? level + markerWidth : level
        style.tabStops = list ? [NSTextTab(textAlignment: .left, location: level + markerWidth)] : []
        style.defaultTabInterval = 28
        style.lineHeightMultiple = lineHeight
        return style
    }

    // MARK: Plakken

    /// Waar geplakt wordt, vastgelegd vlak voor het plakken: het begin, hoeveel tekst erachter staat en hoe ver de
    /// alinea daar inspringt.
    struct PasteContext {
        let start: Int
        let remaining: Int
        let level: CGFloat
    }

    /// Opsommingsvormen van `NSTextList` die een opsomming zijn (de rest is nummering: 1., a., iv. …).
    private static let bulletFormats: Set<NSTextList.MarkerFormat> = [.disc, .circle, .square, .diamond, .box, .check,
                                                                     .hyphen]

    func pasteContext() -> PasteContext? {
        guard let textView, let storage = textView.textStorage else { return nil }
        let selection = textView.selectedRange()
        let style = textView.typingAttributes[.paragraphStyle] as? NSParagraphStyle
        return PasteContext(start: selection.location, remaining: storage.length - NSMaxRange(selection),
                            level: style?.firstLineHeadIndent ?? 0)
    }

    /// Na plakken: wat er geplakt is altijd in Helvetica 13 en de tekstkleur, zonder markering, doorhalen, regelafstand
    /// of uitlijning van de bron. Vet, cursief, onderstreept, links en afbeeldingen blijven; opsommingen en
    /// nummering uit de bron (`NSTextList`, of een regel die met een lijstteken en een tab begint) worden lijsten
    /// zoals de werkbalk ze maakt. Eén stap voor ⌘Z samen met het plakken (`RichNSTextView.paste`).
    func normalizePasted(_ context: PasteContext) {
        guard let textView, let storage = textView.textStorage else { return }
        let end = storage.length - context.remaining
        guard context.start >= 0, end > context.start else { return }
        let pasted = NSRange(location: context.start, length: end - context.start)
        let caret = textView.selectedRange().location
        let delta = edit(textView) { text in
            self.normalizeCharacters(in: text, range: pasted)
            self.normalizeParagraphs(in: text, range: pasted, level: context.level)
        }
        textView.setSelectedRange(NSRange(location: min(max(0, caret + delta), storage.length), length: 0))
        renumber()
        resetTypingAttributes(level: context.level)
        refreshState()
    }

    /// Na plakken typ je verder in de standaardopmaak (Helvetica 13, tekstkleur), niet in die van de bron: het tekstvak
    /// hield de opmaak van het klembord vast. Alleen de vorm van de alinea (lijst, inspringen) blijft.
    private func resetTypingAttributes(level: CGFloat) {
        guard let textView, let storage = textView.textStorage else { return }
        var attributes = Self.defaultAttributes
        attributes[.paragraphStyle] = Self.paragraphStyle(level: level, list: false)
        let paragraph = NSString(string: storage.string)
            .paragraphRange(for: NSRange(location: textView.selectedRange().location, length: 0))
        if paragraph.length > 0, paragraph.location < storage.length {
            for key in [NSAttributedString.Key.paragraphStyle, Self.listKey] {
                attributes[key] = storage.attribute(key, at: paragraph.location, effectiveRange: nil)
            }
        }
        textView.typingAttributes = attributes
    }

    private func normalizeCharacters(in text: NSMutableAttributedString, range: NSRange) {
        text.enumerateAttributes(in: range) { attributes, run, _ in
            var clean: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.textColor]
            var font = Self.defaultFont
            if let source = attributes[.font] as? NSFont {
                let traits = NSFontManager.shared.traits(of: source)
                let symbolic = source.fontDescriptor.symbolicTraits
                if traits.contains(.boldFontMask) || symbolic.contains(.bold) { font = Self.font(font, bold: true) }
                if traits.contains(.italicFontMask) || symbolic.contains(.italic) { font = Self.font(font, italic: true) }
            }
            clean[.font] = font
            if let link = attributes[.link] {
                // Een link krijgt zijn streep en kleur van het tekstvak en van de mail; geen eigen streep.
                clean[.link] = link
            } else if ((attributes[.underlineStyle] as? Int) ?? 0) != 0 {
                clean[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            for key in [NSAttributedString.Key.attachment, .paragraphStyle, Self.listKey] {
                if let value = attributes[key] { clean[key] = value }
            }
            text.setAttributes(clean, range: run)
        }
    }

    /// Ruimte tussen alinea's in de bron (punten) vanaf waar er een lege regel tussen komt.
    private static let gapSpacing: CGFloat = 4

    /// Per alinea van achter naar voren (lijsttekens veranderen van lengte). Een alinea die al vóór het plakken begon,
    /// houdt haar eigen vorm; de rest wordt gewone tekst op de inspringing van de plek (`level`) of een lijst. Had de
    /// bron ruimte tussen twee alinea's (een webpagina, Word), dan komt daar een lege regel: zo blijven ze gescheiden,
    /// ook in de verstuurde mail.
    private func normalizeParagraphs(in text: NSMutableAttributedString, range: NSRange, level: CGFloat) {
        let string = NSString(string: text.string)
        var paragraphs: [NSRange] = []
        var location = range.location
        repeat {
            let paragraph = string.paragraphRange(for: NSRange(location: location, length: 0))
            paragraphs.append(paragraph)
            location = NSMaxRange(paragraph)
        } while location < NSMaxRange(range) && location < string.length
        let source = paragraphs.map { paragraph -> (list: Bool, before: CGFloat, after: CGFloat, empty: Bool) in
            let style = text.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle
            let content = string.substring(with: paragraph)
            let list = !(style?.textLists.isEmpty ?? true) || ListMarker.leading(content) != nil
            return (list, style?.paragraphSpacingBefore ?? 0, style?.paragraphSpacing ?? 0,
                    content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        for index in paragraphs.indices.reversed() {
            let paragraph = paragraphs[index]
            if paragraph.location < range.location {
                joinPasted(NSRange(location: range.location,
                                   length: min(NSMaxRange(paragraph), NSMaxRange(range)) - range.location),
                           into: paragraph, text: text)
                continue
            }
            if index + 1 < paragraphs.count, NSMaxRange(paragraph) <= NSMaxRange(range),
               !source[index].empty, !source[index + 1].empty, !(source[index].list && source[index + 1].list),
               max(source[index].after, source[index + 1].before) >= Self.gapSpacing {
                var attributes = Self.defaultAttributes
                attributes[.paragraphStyle] = Self.paragraphStyle(level: level, list: false)
                text.insert(NSAttributedString(string: "\n", attributes: attributes), at: NSMaxRange(paragraph))
            }
            normalizeParagraph(paragraph, level: level, text: text)
        }
    }

    /// Geplakt midden in een bestaande alinea: de vorm van die alinea, en geen lijstteken uit de bron midden in de regel.
    private func joinPasted(_ pasted: NSRange, into paragraph: NSRange, text: NSMutableAttributedString) {
        guard pasted.length > 0 else { return }
        if let style = text.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) {
            text.addAttribute(.paragraphStyle, value: style, range: pasted)
        } else {
            text.removeAttribute(.paragraphStyle, range: pasted)
        }
        if let list = text.attribute(Self.listKey, at: paragraph.location, effectiveRange: nil) {
            text.addAttribute(Self.listKey, value: list, range: pasted)
        } else {
            text.removeAttribute(Self.listKey, range: pasted)
        }
        let content = NSString(string: text.string).substring(with: pasted)
        if let marker = ListMarker.leading(content), marker.length < pasted.length {
            text.deleteCharacters(in: NSRange(location: pasted.location, length: marker.length))
        }
    }

    private func normalizeParagraph(_ paragraph: NSRange, level: CGFloat, text: NSMutableAttributedString) {
        let content = NSString(string: text.string).substring(with: paragraph)
        let style = text.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle
        let lists = style?.textLists ?? []
        var kind: ListKind?
        var markerLength = 0
        var depth: CGFloat = 0
        if let list = lists.last {
            kind = Self.bulletFormats.contains(list.markerFormat) ? .bullet : .number
            markerLength = ListMarker.listed(content)
            depth = CGFloat(lists.count - 1) * Self.indentStep
        } else if let marker = ListMarker.leading(content) {
            kind = marker.kind == .number ? .number : .bullet
            markerLength = marker.length
        }
        guard let kind else {
            text.removeAttribute(Self.listKey, range: paragraph)
            text.addAttribute(.paragraphStyle, value: Self.paragraphStyle(level: level, list: false), range: paragraph)
            return
        }
        let first = min(paragraph.location + markerLength, NSMaxRange(paragraph) - 1)
        var attributes = text.attributes(at: max(paragraph.location, first), effectiveRange: nil)
        attributes[.link] = nil
        attributes[.attachment] = nil
        attributes[.underlineStyle] = nil
        attributes[.strikethroughStyle] = nil
        text.replaceCharacters(in: NSRange(location: paragraph.location, length: markerLength),
                               with: NSAttributedString(string: kind == .bullet ? "•\t" : "0.\t", attributes: attributes))
        let updated = NSString(string: text.string).paragraphRange(for: NSRange(location: paragraph.location, length: 0))
        text.addAttribute(.paragraphStyle, value: Self.paragraphStyle(level: level + depth, list: true), range: updated)
        text.addAttribute(Self.listKey, value: kind.rawValue, range: updated)
    }

    // MARK: Wijzigen met ongedaan maken

    /// Wijzigt een kopie en zet die in één keer terug, met de nieuwe tekst erbij: zo kan ⌘Z het precies
    /// terugzetten, ook als er tekens (lijsttekens) bij of af gaan. Geeft het lengteverschil terug.
    @discardableResult
    private func edit(_ textView: NSTextView, _ body: (NSMutableAttributedString) -> Void) -> Int {
        guard let storage = textView.textStorage else { return 0 }
        let updated = NSMutableAttributedString(attributedString: storage)
        body(updated)
        let whole = NSRange(location: 0, length: storage.length)
        let selection = textView.selectedRange()
        guard textView.shouldChangeText(in: whole, replacementString: updated.string) else { return 0 }
        storage.replaceCharacters(in: whole, with: updated)
        textView.didChangeText()
        let location = min(selection.location, storage.length)
        textView.setSelectedRange(NSRange(location: location, length: min(selection.length, storage.length - location)))
        return updated.length - whole.length
    }

    private func replace(_ range: NSRange, with text: NSAttributedString) {
        guard let textView, let storage = textView.textStorage,
              textView.shouldChangeText(in: range, replacementString: text.string) else { return }
        storage.replaceCharacters(in: range, with: text)
        textView.didChangeText()
        textView.setSelectedRange(NSRange(location: range.location + text.length, length: 0))
    }

    /// Een snippet in plaats van `range` (de `/` met de zoektekst), in de opmaak van de mail zoals bij plakken; één
    /// stap voor ⌘Z.
    func insertSnippet(_ text: NSAttributedString, replacing range: NSRange) {
        guard let textView, let storage = textView.textStorage, NSMaxRange(range) <= storage.length else { return }
        textView.undoManager?.beginUndoGrouping()
        textView.setSelectedRange(range)
        let context = pasteContext()
        replace(range, with: text)
        InlineImages.adopt(in: storage, maxWidth: InlineImageCell.maximumWidth(in: textView))
        if let context { normalizePasted(context) }
        textView.undoManager?.endUndoGrouping()
    }

    /// Vervangt de eerste keer dat `quote` voorkomt (verbetering van Claude), met de opmaak van wat er stond.
    func replaceFirst(_ quote: String, with replacement: String) -> Bool {
        guard let textView, let storage = textView.textStorage else { return false }
        let range = (storage.string as NSString).range(of: quote)
        guard range.location != NSNotFound else { return false }
        let attributes = storage.attributes(at: range.location, effectiveRange: nil)
        replace(range, with: NSAttributedString(string: replacement, attributes: attributes))
        return true
    }

    /// Plakt tekst achteraan, in de standaardopmaak (suggestie van Claude).
    func append(_ text: String) -> Bool {
        guard let textView, let storage = textView.textStorage else { return false }
        replace(NSRange(location: storage.length, length: 0),
                with: NSAttributedString(string: text, attributes: Self.defaultAttributes))
        return true
    }

    // MARK: Uitvoer

    func html() -> String? {
        content()?.html
    }

    /// De HTML en de afbeeldingen die er als `cid:` in staan, voor het versturen.
    func content() -> (html: String, images: [MailAttachment])? {
        guard let storage = textView?.textStorage else { return nil }
        var images: [MailAttachment] = []
        let html = RichHTML.html(from: storage, images: &images)
        return (html, images)
    }

    /// Met afbeeldingen (RTFD) als die er zijn, anders gewone RTF.
    func rtf() -> Data? {
        guard let storage = textView?.textStorage else { return nil }
        let range = NSRange(location: 0, length: storage.length)
        if storage.containsAttachments(in: range) { return storage.rtfd(from: range, documentAttributes: [:]) }
        return storage.rtf(from: range, documentAttributes: [:])
    }

    /// RTFD (met afbeeldingen) of RTF. De grootte waarop een afbeelding stond (`\width`/`\height` in twips) leest
    /// AppKit niet terug; die komt in `bounds` van de bijlage, zodat `InlineImages.adopt` hem weer zo neerzet.
    nonisolated static func attributed(from data: Data) -> NSAttributedString? {
        guard let rich = NSAttributedString(rtfd: data, documentAttributes: nil) else {
            return NSAttributedString(rtf: data, documentAttributes: nil)
        }
        var sizes = savedImageSizes(in: data)[...]
        rich.enumerateAttribute(.attachment, in: NSRange(location: 0, length: rich.length)) { value, _, _ in
            guard let attachment = value as? NSTextAttachment, let size = sizes.popFirst() else { return }
            attachment.bounds = NSRect(origin: .zero, size: size)
        }
        return rich
    }

    /// De afmetingen van de afbeeldingen in de RTF-tekst, in volgorde, in punten.
    nonisolated static func savedImageSizes(in data: Data) -> [NSSize] {
        RTFImageSizes.sizes(in: data).map { NSSize(width: $0.width, height: $0.height) }
    }

    func refreshState() {
        guard let textView else { return }
        let attributes: [NSAttributedString.Key: Any]
        if let storage = textView.textStorage, textView.selectedRange().length > 0 {
            attributes = storage.attributes(at: textView.selectedRange().location, effectiveRange: nil)
        } else {
            attributes = textView.typingAttributes
        }
        let font = (attributes[.font] as? NSFont) ?? Self.defaultFont
        let traits = NSFontManager.shared.traits(of: font)
        var next = State()
        next.isBold = traits.contains(.boldFontMask)
        next.isItalic = traits.contains(.italicFontMask)
        next.isUnderline = ((attributes[.underlineStyle] as? Int) ?? 0) != 0
        next.isStrikethrough = ((attributes[.strikethroughStyle] as? Int) ?? 0) != 0
        next.list = (attributes[Self.listKey] as? String).flatMap(ListKind.init)
        next.family = font.familyName ?? Self.defaultFamily
        next.size = font.pointSize
        let multiple = (attributes[.paragraphStyle] as? NSParagraphStyle)?.lineHeightMultiple ?? 0
        next.lineHeight = multiple > 0 ? multiple : 1
        if next != state { state = next }
    }
}

// MARK: - HTML

/// Opgemaakte tekst naar eenvoudige HTML die mailprogramma's goed tonen: per alinea een div (of een li in een lijst),
/// stijlen inline. Alleen wat afwijkt van de standaard (Helvetica 13, tekstkleur) komt erin.
enum RichHTML {
    @MainActor
    static func html(from text: NSAttributedString) -> String {
        var images: [MailAttachment] = []
        return html(from: text, images: &images)
    }

    /// `images`: de afbeeldingen in de tekst, met het Content-ID waaronder de HTML ze aanroept (`cid:`).
    @MainActor
    static func html(from text: NSAttributedString, images: inout [MailAttachment]) -> String {
        let string = text.string as NSString
        var output = ""
        var openList: (tag: String, level: Int)?
        var location = 0
        while location < string.length {
            let paragraph = string.paragraphRange(for: NSRange(location: location, length: 0))
            location = NSMaxRange(paragraph)
            var content = paragraph
            while content.length > 0, isLineBreak(string.character(at: NSMaxRange(content) - 1)) { content.length -= 1 }
            let attributes = text.attributes(at: paragraph.location, effectiveRange: nil)
            let paragraphStyle = attributes[.paragraphStyle] as? NSParagraphStyle
            let level = Int((paragraphStyle?.firstLineHeadIndent ?? 0).rounded())
            let lineHeight = cssLineHeight(paragraphStyle)
            if let kind = attributes[RichTextController.listKey] as? String {
                let tag = kind == RichTextController.ListKind.number.rawValue ? "ol" : "ul"
                if openList?.tag != tag || openList?.level != level {
                    if let openList { output += "</\(openList.tag)>" }
                    output += "<\(tag) style=\"margin: 0 0 0 \(level)px; padding-left: 24px;\(lineHeight)\">"
                    openList = (tag, level)
                }
                // Het teken ("•\t", "3.\t") maakt de lijst zelf.
                let marker = (string.substring(with: content) as NSString)
                    .range(of: #"^(•|\d+\.)\t"#, options: .regularExpression)
                let skip = marker.location == NSNotFound ? 0 : marker.length
                let item = NSRange(location: content.location + skip, length: max(0, content.length - skip))
                output += "<li>" + inline(text, range: item, images: &images) + "</li>"
            } else {
                if let openList { output += "</\(openList.tag)>" }
                openList = nil
                let inner = inline(text, range: content, images: &images)
                let css = (level > 0 ? "margin-left: \(level)px;" : "") + lineHeight
                let style = css.isEmpty ? "" : " style=\"\(css.trimmingCharacters(in: .whitespaces))\""
                output += "<div\(style)>" + (inner.isEmpty ? "<br>" : inner) + "</div>"
            }
        }
        if let openList { output += "</\(openList.tag)>" }
        return output
    }

    /// " line-height: …;" als de alinea ruimer of krapper staat dan gewoon; Helvetica staat gewoon op ongeveer 1,15.
    private static func cssLineHeight(_ style: NSParagraphStyle?) -> String {
        guard let multiple = style?.lineHeightMultiple, multiple > 0, abs(multiple - 1) > 0.01 else { return "" }
        return " line-height: \(String(format: "%.2f", 1.15 * multiple));"
    }

    @MainActor
    private static func inline(_ text: NSAttributedString, range: NSRange, images: inout [MailAttachment]) -> String {
        guard range.length > 0 else { return "" }
        var html = ""
        var found: [MailAttachment] = []
        text.enumerateAttributes(in: range) { attributes, run, _ in
            // Een afbeelding in de tekst: als cid-verwijzing, op de grootte waarop hij staat.
            if let attachment = attributes[.attachment] as? NSTextAttachment {
                if let image = InlineImages.mailImage(from: attachment, number: images.count + found.count + 1),
                   let contentID = image.image.contentID {
                    found.append(image.image)
                    html += "<img src=\"cid:\(contentID)\" width=\"\(Int(image.size.width.rounded()))\" "
                        + "height=\"\(Int(image.size.height.rounded()))\" alt=\"\(escape(image.image.name))\" "
                        + "style=\"max-width: 100%; height: auto;\">"
                }
                return
            }
            var piece = escape((text.string as NSString).substring(with: run))
            var styles: [String] = []
            var bold = false, italic = false
            if let font = attributes[.font] as? NSFont {
                let traits = NSFontManager.shared.traits(of: font)
                bold = traits.contains(.boldFontMask)
                italic = traits.contains(.italicFontMask)
                if let family = font.familyName, family != RichTextController.defaultFamily, !family.hasPrefix(".") {
                    styles.append("font-family: '\(family.replacingOccurrences(of: "'", with: ""))', sans-serif")
                }
                if abs(font.pointSize - RichTextController.defaultSize) > 0.1 {
                    styles.append("font-size: \(Int(font.pointSize.rounded()))px")
                }
            }
            if let color = hex(attributes[.foregroundColor] as? NSColor) { styles.append("color: \(color)") }
            if let color = hex(attributes[.backgroundColor] as? NSColor) { styles.append("background-color: \(color)") }
            if !styles.isEmpty { piece = "<span style=\"\(styles.joined(separator: "; "))\">\(piece)</span>" }
            if ((attributes[.underlineStyle] as? Int) ?? 0) != 0 { piece = "<u>\(piece)</u>" }
            if ((attributes[.strikethroughStyle] as? Int) ?? 0) != 0 { piece = "<s>\(piece)</s>" }
            if italic { piece = "<i>\(piece)</i>" }
            if bold { piece = "<b>\(piece)</b>" }
            let link: String? = switch attributes[.link] {
            case let url as URL: url.absoluteString
            case let string as String: string
            default: nil
            }
            if let link { piece = "<a href=\"\(escape(link))\">\(piece)</a>" }
            html += piece
        }
        images += found
        return html
    }

    /// Alleen een gekozen kleur; de standaardtekstkleur (wit in donkere weergave) niet.
    private static func hex(_ color: NSColor?) -> String? {
        guard let color, color.type != .catalog, let rgb = color.usingColorSpace(.sRGB), rgb.alphaComponent > 0.01
        else { return nil }
        let value = { (component: CGFloat) in Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", value(rgb.redComponent), value(rgb.greenComponent),
                      value(rgb.blueComponent))
    }

    private static func isLineBreak(_ character: unichar) -> Bool {
        character == 0x0A || character == 0x0D || character == 0x2029
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "\u{2028}", with: "<br>")
            .replacingOccurrences(of: "\t", with: "&nbsp;&nbsp;&nbsp;&nbsp;")
            .replacingOccurrences(of: "  ", with: " &nbsp;")
    }
}

// MARK: - Tekstvak

/// Het opstelveld zelf: vangt ⌘B, ⌘I, ⌘U en ⌘K op als het de cursor heeft, zodat ze bij het juiste veld
/// uitkomen (er kunnen twee opstelvelden open staan).
final class RichNSTextView: NSTextView {
    weak var controller: RichTextController?
    /// Bestanden die geen afbeelding zijn, losgelaten op de tekst: die worden gewone bijlagen.
    var onDropFiles: (([URL]) -> Void)?

    /// De regels breken altijd af op de breedte van het vak zelf, ook als die gelijk bleef.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard let container = textContainer else { return }
        let width = max(1, newSize.width - textContainerInset.width * 2)
        if abs(container.containerSize.width - width) > 0.5 {
            container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        }
    }

    // MARK: Afbeeldingen in de tekst

    /// Een hoekje van de gekozen afbeelding vastpakken: schalen. Klik op een afbeelding: die kiezen (dan verschijnen de
    /// hoekjes). Anders gewoon tekst.
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let selected = selectedImage(), let corner = InlineImageCell.corner(near: point, of: selected.frame) {
            window?.makeFirstResponder(self)
            selected.cell.resize(in: self, at: selected.index, frame: selected.frame, corner: corner)
            return
        }
        if let hit = imageHit(at: point), hit.frame.insetBy(dx: -2, dy: -2).contains(point) {
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: hit.index, length: 1))
            needsDisplay = true
            return
        }
        super.mouseDown(with: event)
    }

    /// De afbeelding als de selectie precies die ene afbeelding is.
    private func selectedImage() -> (index: Int, cell: InlineImageCell, frame: NSRect)? {
        let selection = selectedRange()
        guard selection.length == 1 else { return nil }
        return imageHit(atCharacter: selection.location)
    }

    /// De afbeelding onder `point` (in het tekstvak).
    private func imageHit(at point: NSPoint) -> (index: Int, cell: InlineImageCell, frame: NSRect)? {
        guard let layoutManager, let textContainer else { return nil }
        let inContainer = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: inContainer, in: textContainer)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        return imageHit(atCharacter: layoutManager.characterIndexForGlyph(at: glyph))
    }

    /// De afbeelding op teken `index`, met waar hij staat: onderkant op de grondlijn van zijn regel.
    private func imageHit(atCharacter index: Int) -> (index: Int, cell: InlineImageCell, frame: NSRect)? {
        guard let storage = textStorage, index >= 0, index < storage.length, let layoutManager,
              let attachment = storage.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment,
              let cell = attachment.attachmentCell as? InlineImageCell else { return nil }
        let glyph = layoutManager.glyphIndexForCharacter(at: index)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let location = layoutManager.location(forGlyphAt: glyph)
        let size = cell.displaySize
        let frame = NSRect(x: textContainerOrigin.x + line.minX + location.x,
                           y: textContainerOrigin.y + line.minY + location.y - size.height,
                           width: size.width, height: size.height)
        return (index, cell, frame)
    }

    /// Een afbeelding losgelaten op de tekst komt op die plek in de tekst (eerder kwam het pad van het bestand er);
    /// andere bestanden worden bijlagen.
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let point = convert(sender.draggingLocation, from: nil)
        if !urls.isEmpty {
            setSelectedRange(NSRange(location: characterIndexForInsertion(at: point), length: 0))
            urls.filter(InlineImages.isImage).forEach(insertImage(from:))
            let others = urls.filter { !InlineImages.isImage($0) }
            if !others.isEmpty { onDropFiles?(others) }
            return true
        }
        if let data = InlineImages.imageData(from: pasteboard) {
            setSelectedRange(NSRange(location: characterIndexForInsertion(at: point), length: 0))
            insertImage(data: data, name: "afbeelding.png")
            return true
        }
        return super.performDragOperation(sender)
    }

    /// ⌘V met een afbeelding (een gekopieerd bestand of een schermafbeelding op het klembord): in de tekst.
    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty, urls.allSatisfy(InlineImages.isImage) {
            urls.forEach(insertImage(from:))
            return
        }
        if pasteboard.string(forType: .string) == nil, let data = InlineImages.imageData(from: pasteboard) {
            insertImage(data: data, name: "afbeelding.png")
            return
        }
        // Tekst: altijd in de opmaak van de mail (Helvetica 13); lijsten, links, vet, cursief en onderstreept blijven.
        guard let context = controller?.pasteContext() else {
            super.paste(sender)
            return
        }
        undoManager?.beginUndoGrouping()
        super.paste(sender)
        controller?.normalizePasted(context)
        undoManager?.endUndoGrouping()
    }

    private func insertImage(from url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }
        insertImage(data: data, name: url.lastPathComponent)
    }

    /// Op de plek van de cursor, op ware grootte maar niet breder dan het tekstvak.
    func insertImage(data: Data, name: String) {
        guard let attachment = InlineImages.attachment(data: data, name: name,
                                                       maxWidth: InlineImageCell.maximumWidth(in: self)) else {
            NSSound.beep()
            return
        }
        let image = NSMutableAttributedString(attachment: attachment)
        image.addAttributes(typingAttributes, range: NSRange(location: 0, length: image.length))
        let range = selectedRange()
        guard shouldChangeText(in: range, replacementString: image.string) else { return }
        textStorage?.replaceCharacters(in: range, with: image)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + image.length, length: 0))
    }

    /// Met tekst geselecteerd: ook "Bewaar als snippet…".
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        if selectedRange().length > 0 {
            SnippetSaving.addItem(to: menu, target: self, action: #selector(saveSnippet))
        }
        return menu
    }

    @objc private func saveSnippet() {
        guard let storage = textStorage, NSMaxRange(selectedRange()) <= storage.length else { return }
        SnippetSaving.present(storage.attributedSubstring(from: selectedRange()), over: window)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // ⇧⌥⌘V: plakken als platte tekst, in de opmaak waar de cursor staat.
        if window?.firstResponder === self,
           event.modifierFlags.intersection([.command, .option, .shift, .control]) == [.command, .option, .shift],
           event.charactersIgnoringModifiers?.lowercased() == "v" {
            pasteAsPlainText(nil)
            return true
        }
        guard window?.firstResponder === self, let controller,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }
        switch key {
        case "b": controller.toggleBold()
        case "i": controller.toggleItalic()
        case "u": controller.toggleUnderline()
        case "k": controller.requestLink()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

// MARK: - Werkbalk

/// Opmaakknoppen boven het opstelveld, zoals in Spark.
struct RichTextToolbar: View {
    let controller: RichTextController
    @State private var linkText = ""
    @State private var editingLink = false

    private static let families = ["Helvetica", "Arial", "Verdana", "Georgia", "Times New Roman", "Courier New"]
    private static let sizes: [CGFloat] = [10, 11, 12, 13, 14, 16, 18, 24]
    private static let colors: [(name: String, hex: Int)] = [
        ("Zwart", 0x000000), ("Grijs", 0x6E6E73), ("Rood", 0xD70015), ("Oranje", 0xC93400), ("Groen", 0x248A3D),
        ("Blauw", 0x0A60FF), ("Paars", 0x8944AB),
    ]
    private static let highlights: [(name: String, hex: Int)] = [
        ("Geel", 0xFFF3A3), ("Groen", 0xC9F2C7), ("Blauw", 0xCFE8FF), ("Roze", 0xFFD6E8),
    ]

    var body: some View {
        let state = controller.state
        HStack(spacing: 2) {
            toggle("bold", on: state.isBold, label: "Vet (⌘B)") { controller.toggleBold() }
            toggle("italic", on: state.isItalic, label: "Cursief (⌘I)") { controller.toggleItalic() }
            toggle("underline", on: state.isUnderline, label: "Onderstreept (⌘U)") { controller.toggleUnderline() }
            toggle("strikethrough", on: state.isStrikethrough, label: "Doorgehaald") {
                controller.toggleStrikethrough()
            }
            separator
            Menu {
                ForEach(Self.families, id: \.self) { family in
                    Button(family) { controller.setFamily(family) }
                }
            } label: {
                menuLabel {
                    Text(state.family)
                        .font(.werk(size: 13))
                        .foregroundStyle(ThingsColor.textPrimary)
                        .lineLimit(1)
                }
            }
            .themedMenu()
            // Krimpt als de balk krap is (twee panelen naast elkaar), krijgt de ruimte vóór de rest van de regel.
            .frame(minWidth: 64, maxWidth: 128, alignment: .leading)
            .layoutPriority(1)
            .help("Lettertype")
            .accessibilityLabel("Lettertype")
            Menu {
                ForEach(Self.sizes, id: \.self) { size in
                    Button("\(Int(size))") { controller.setSize(size) }
                }
            } label: {
                menuLabel {
                    Text("\(Int(state.size.rounded()))")
                        .font(.werk(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(ThingsColor.textPrimary)
                }
            }
            .themedMenu()
            .frame(width: 46, alignment: .leading)
            .help("Grootte")
            .accessibilityLabel("Grootte")
            Menu {
                ForEach(RichTextController.lineHeights, id: \.self) { multiple in
                    Button(Self.lineHeightTitle(multiple)) { controller.setLineHeight(multiple) }
                }
            } label: {
                menuLabel {
                    HStack(spacing: 3) {
                        menuSymbol("arrow.up.and.down.text.horizontal")
                        Text(Self.lineHeightTitle(state.lineHeight))
                            .font(.werk(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(ThingsColor.textPrimary)
                    }
                }
            }
            .themedMenu()
            .fixedSize()
            .help("Regelafstand")
            .accessibilityLabel("Regelafstand")
            separator
            Menu {
                Button("Standaard") { controller.setColor(nil) }
                ForEach(Self.colors, id: \.name) { item in
                    Button(item.name) { controller.setColor(Self.color(item.hex)) }
                }
            } label: {
                menuLabel { menuSymbol("paintbrush.pointed") }
            }
            .themedMenu()
            .fixedSize()
            .help("Tekstkleur")
            .accessibilityLabel("Tekstkleur")
            Menu {
                Button("Geen") { controller.setHighlight(nil) }
                ForEach(Self.highlights, id: \.name) { item in
                    Button(item.name) { controller.setHighlight(Self.color(item.hex)) }
                }
            } label: {
                menuLabel { menuSymbol("highlighter") }
            }
            .themedMenu()
            .fixedSize()
            .help("Markeren")
            .accessibilityLabel("Markeren")
            separator
            toggle("list.bullet", on: state.list == .bullet, label: "Opsomming") { controller.toggleList(.bullet) }
            toggle("list.number", on: state.list == .number, label: "Nummering") { controller.toggleList(.number) }
            button("decrease.indent", label: "Minder inspringen") { controller.indent(-1) }
            button("increase.indent", label: "Meer inspringen") { controller.indent(1) }
            separator
            button("link", label: "Link (⌘K)") { openLinkEditor() }
                .popover(isPresented: $editingLink, arrowEdge: .bottom) { linkEditor }
            button("eraser", label: "Opmaak wissen") { controller.clearFormatting() }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: controller.linkRequest) { _, _ in openLinkEditor() }
    }

    /// 1,5 in plaats van 1.5.
    private static func lineHeightTitle(_ multiple: CGFloat) -> String {
        Double(multiple).formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "nl_NL")))
    }

    private var separator: some View {
        Rectangle()
            .fill(ThingsColor.separator)
            .frame(width: 1, height: 16)
            .padding(.horizontal, 5)
    }

    /// Het label van een keuzemenu in de balk: zo hoog als de knoppen ernaast, met een eigen pijltje (`themedMenu`).
    private func menuLabel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 4) {
            content()
            Image(systemName: "chevron.down")
                .font(.werk(size: 8, weight: .semibold))
                .foregroundStyle(ThingsColor.textTertiary)
        }
        .padding(.horizontal, 5)
        .frame(height: 24)
        .contentShape(Rectangle())
    }

    private func menuSymbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.werk(size: 13, weight: .medium))
            .foregroundStyle(ThingsColor.textSecondary)
    }

    private func toggle(_ symbol: String, on: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.werk(size: 13, weight: .medium))
                .foregroundStyle(on ? ThingsColor.accent : ThingsColor.textSecondary)
                .frame(width: 26, height: 24)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(on ? ThingsColor.accent.opacity(0.14) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        toggle(symbol, on: false, label: label, action: action)
    }

    private var linkEditor: some View {
        HStack(spacing: 8) {
            Text("Adres")
                .font(.werk(size: 12, weight: .semibold))
                .foregroundStyle(Color.fieldLabel)
            TextField("", text: $linkText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 280)
                .onSubmit(applyLink)
            Button("Link", action: applyLink)
                .keyboardShortcut(.defaultAction)
            if controller.currentLink != nil {
                Button("Weg") {
                    controller.setLink("")
                    closeLinkEditor()
                }
            }
        }
        .padding(12)
    }

    private func openLinkEditor() {
        linkText = controller.currentLink ?? ""
        editingLink = true
    }

    private func applyLink() {
        controller.setLink(linkText)
        closeLinkEditor()
    }

    private func closeLinkEditor() {
        editingLink = false
        if let textView = controller.textView { textView.window?.makeFirstResponder(textView) }
    }

    private static func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Regelhoogte naast afbeeldingen

extension RichNSTextView: NSLayoutManagerDelegate {
    /// De regelafstand (1,25) vermenigvuldigt de hele regel, dus boven een grote afbeelding kwam een kwart van zijn
    /// hoogte aan lege ruimte. Een regel met een afbeelding krijgt die extra ruimte bovenaan niet.
    func layoutManager(_ layoutManager: NSLayoutManager,
                       shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
                       baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        guard let storage = layoutManager.textStorage else { return false }
        let characters = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        guard characters.length > 0,
              let style = storage.attribute(.paragraphStyle, at: characters.location, effectiveRange: nil)
                as? NSParagraphStyle, style.lineHeightMultiple > 1 else { return false }
        var image = false
        storage.enumerateAttribute(.attachment, in: characters) { value, _, stop in
            if value != nil { image = true; stop.pointee = true }
        }
        guard image else { return false }
        let extra = lineFragmentRect.pointee.height - lineFragmentRect.pointee.height / style.lineHeightMultiple
        lineFragmentRect.pointee.size.height -= extra
        lineFragmentUsedRect.pointee.size.height = min(lineFragmentUsedRect.pointee.height,
                                                       lineFragmentRect.pointee.height)
        baselineOffset.pointee -= extra
        return true
    }
}
