import Compression
import Foundation

/// Het eerste werkblad van een Excel-bestand (.xlsx) als rijen tekst. Geen formules of opmaak: alleen wat er staat.
public enum XLSXReader {
    public static func rows(_ data: Data) -> [[String]] {
        let files = unzip(data)
        guard let sheetName = files.keys.filter({ $0.hasPrefix("xl/worksheets/sheet") }).sorted().first,
              let sheet = files[sheetName] else { return [] }
        let strings = files["xl/sharedStrings.xml"].map(SharedStrings.parse) ?? []
        return Sheet.parse(sheet, strings: strings)
    }

    /// De bestanden in een zip (opgeslagen of deflate), op naam.
    static func unzip(_ data: Data) -> [String: Data] {
        let bytes = [UInt8](data)
        func u16(_ i: Int) -> Int { i + 1 < bytes.count ? Int(bytes[i]) | Int(bytes[i + 1]) << 8 : 0 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        guard bytes.count > 22,
              let end = stride(from: bytes.count - 22, through: max(0, bytes.count - 65_557), by: -1)
                .first(where: { u32($0) == 0x0605_4B50 }) else { return [:] }
        var files: [String: Data] = [:]
        var at = u32(end + 16)
        for _ in 0..<u16(end + 10) {
            // Een kapot of vijandig bestand: niet buiten de bytes lezen.
            guard at + 46 <= bytes.count, u32(at) == 0x0201_4B50 else { break }
            let method = u16(at + 10), packed = u32(at + 20), size = u32(at + 24)
            let nameLength = u16(at + 28), extra = u16(at + 30), comment = u16(at + 32), local = u32(at + 42)
            let name = String(decoding: bytes[(at + 46)..<min(bytes.count, at + 46 + nameLength)], as: UTF8.self)
            at += 46 + nameLength + extra + comment
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard u32(local) == 0x0403_4B50, start + packed <= bytes.count else { continue }
            let body = Array(bytes[start..<(start + packed)])
            if method == 0 {
                files[name] = Data(body)
            } else if method == 8, size > 0, size <= 200_000_000 {   // niet blind gigabytes reserveren
                var out = [UInt8](repeating: 0, count: size)
                let written = compression_decode_buffer(&out, size, body, body.count, nil, COMPRESSION_ZLIB)
                if written == size { files[name] = Data(out) }
            }
        }
        return files
    }

    private final class SharedStrings: NSObject, XMLParserDelegate {
        var strings: [String] = []
        var current = ""
        var inText = false

        static func parse(_ data: Data) -> [String] {
            let delegate = SharedStrings()
            let parser = XMLParser(data: data)
            parser.delegate = delegate
            parser.parse()
            return delegate.strings
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            if name == "si" { current = "" }
            if name == "t" { inText = true }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { if inText { current += string } }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "t" { inText = false }
            if name == "si" { strings.append(current) }
        }
    }

    private final class Sheet: NSObject, XMLParserDelegate {
        let strings: [String]
        var rows: [[String]] = []
        var row: [String] = []
        var column = 0
        var type = ""
        var value = ""
        var reading = false

        init(strings: [String]) { self.strings = strings }

        static func parse(_ data: Data, strings: [String]) -> [[String]] {
            let delegate = Sheet(strings: strings)
            let parser = XMLParser(data: data)
            parser.delegate = delegate
            parser.parse()
            return delegate.rows
        }

        /// "C12" → 2.
        static func column(_ reference: String) -> Int {
            // Excel gaat tot XFD (drie letters); meer of andere letters: geen geldige cel.
            let letters = reference.prefix { $0.isASCII && $0.isLetter }
            guard letters.count <= 3 else { return -1 }
            return letters.uppercased().unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            switch name {
            case "row": row = []
            case "c":
                column = attributes["r"].map(Self.column) ?? row.count
                type = attributes["t"] ?? ""
                value = ""
            case "v", "t": reading = true
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { if reading { value += string } }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name {
            case "v", "t": reading = false
            case "c":
                let text = type == "s" ? Int(value).flatMap { strings.indices.contains($0) ? strings[$0] : nil } ?? "" : value
                if column >= 0 {
                    while row.count < column { row.append("") }
                    if row.count == column { row.append(text) } else { row[column] = text }
                }
            case "row": if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
            default: break
            }
        }
    }
}
