import Foundation

/// De grootte waarop afbeeldingen in RTF(D) staan (`\width`/`\height` in twips), in volgorde, in punten. AppKit leest
/// die niet terug; de Mac zet ze zo weer neer, de iPhone gebruikt de breedte bij het versturen van een snippet.
public enum RTFImageSizes {
    public static func sizes(in data: Data) -> [(width: Double, height: Double)] {
        let text = String(decoding: data, as: UTF8.self)
        return text.matches(of: #/NeXTGraphic [^\n]*? \\width(\d+) \\height(\d+)/#).compactMap { match in
            guard let width = Double(match.1), let height = Double(match.2), width > 0, height > 0 else { return nil }
            return (width / 20, height / 20)
        }
    }
}
