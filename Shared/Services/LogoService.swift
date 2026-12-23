import Foundation
import ImageIO
import SwiftUI
import WerkbankCore

#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#else
import AppKit
typealias PlatformImage = NSImage
#endif

extension Image {
    init(platformImage: PlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: platformImage)
        #else
        self.init(nsImage: platformImage)
        #endif
    }
}

/// Zoekt een klantlogo op via Google Afbeeldingen (Custom Search JSON API) en valt terug op de
/// Google-favicondienst. Resultaten worden per domein op schijf gecached.
actor LogoService {
    static let shared = LogoService()

    private var memory: [String: Data] = [:]
    private var failed: Set<String> = []
    private var inflight: [String: Task<Data?, Never>] = [:]

    private let cacheDirectory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Logos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func logo(for rawDomain: String) async -> Data? {
        let domain = rawDomain.lowercased()
        if let data = memory[domain] { return data }
        if failed.contains(domain) { return nil }
        if let data = try? Data(contentsOf: cacheURL(domain)), isImage(data) {
            memory[domain] = data
            return data
        }
        if let running = inflight[domain] { return await running.value }

        let task = Task<Data?, Never> { await self.fetch(domain: domain) }
        inflight[domain] = task
        let result = await task.value
        inflight[domain] = nil

        if let result {
            memory[domain] = result
            try? result.write(to: cacheURL(domain), options: .atomic)
        } else {
            failed.insert(domain)
        }
        return result
    }

    /// Alvast ophalen wat nog niet bewaard is, een paar tegelijk (klantenlijst). Zonder de zoekdienst (die heeft een
    /// dagquotum): van de website zelf, anders het favicon. Niets gevonden: een week niet opnieuw proberen; bij gebruik
    /// gaat het dan alsnog de gewone weg.
    func prefetch(_ domains: [String]) async {
        let pending = domains.map { $0.lowercased() }.filter { domain in
            memory[domain] == nil && !failed.contains(domain) && !isCached(domain) && !recentlyMissed(domain)
        }
        await withTaskGroup(of: Void.self) { group in
            var queue = pending.makeIterator()
            for _ in 0..<4 {
                guard let domain = queue.next() else { break }
                group.addTask { await self.prefetchOne(domain) }
            }
            while await group.next() != nil {
                guard let domain = queue.next() else { continue }
                group.addTask { await self.prefetchOne(domain) }
            }
        }
    }

    private func prefetchOne(_ domain: String) async {
        guard inflight[domain] == nil, !isCached(domain) else { return }
        if let data = await SiteIconFinder.find(domain: domain) {
            try? data.write(to: cacheURL(domain), options: .atomic)
        } else {
            try? Data().write(to: missURL(domain), options: .atomic)
        }
    }

    private func isCached(_ domain: String) -> Bool {
        FileManager.default.fileExists(atPath: cacheURL(domain).path)
    }

    private func recentlyMissed(_ domain: String) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: missURL(domain).path),
              let date = attributes[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(date) < 7 * 24 * 3600
    }

    private func missURL(_ domain: String) -> URL {
        cacheDirectory.appendingPathComponent("\(domain.replacingOccurrences(of: "/", with: "_")).none")
    }

    // MARK: - Ophalen

    private func fetch(domain: String) async -> Data? {
        if let viaSearch = await fetchViaGoogleSearch(domain: domain) { return viaSearch }
        return await fetchFavicon(domain: domain)
    }

    private func fetchViaGoogleSearch(domain: String) async -> Data? {
        let key = AppSettings.googleAPIKey
        let cx = AppSettings.googleCX
        guard !key.isEmpty, !cx.isEmpty else { return nil }

        var components = URLComponents(string: "https://www.googleapis.com/customsearch/v1")!
        components.queryItems = [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "cx", value: cx),
            URLQueryItem(name: "q", value: "\(domain) logo"),
            URLQueryItem(name: "searchType", value: "image"),
            URLQueryItem(name: "num", value: "5"),
            URLQueryItem(name: "safe", value: "active"),
        ]
        guard let url = components.url,
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONDecoder().decode(SearchResponse.self, from: data) else { return nil }

        // Eerste bruikbare resultaat: het moet https zijn, laden en als afbeelding decoderen.
        for item in json.items ?? [] {
            guard let link = URL(string: item.link), link.scheme == "https",
                  let (imageData, imageResponse) = try? await URLSession.shared.data(from: link),
                  (imageResponse as? HTTPURLResponse)?.statusCode == 200,
                  imageData.count < 2_000_000,
                  isImage(imageData) else { continue }
            return imageData
        }
        return nil
    }

    private func fetchFavicon(domain: String) async -> Data? {
        guard let url = URL(string: "https://www.google.com/s2/favicons?domain=\(domain)&sz=128"),
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              isImage(data) else { return nil }
        return data
    }

    private func isImage(_ data: Data) -> Bool {
        PlatformImage(data: data) != nil
    }

    private func cacheURL(_ domain: String) -> URL {
        let safe = domain.replacingOccurrences(of: "/", with: "_")
        return cacheDirectory.appendingPathComponent("\(safe).img")
    }

    private struct SearchResponse: Decodable {
        struct Item: Decodable { let link: String }
        let items: [Item]?
    }
}

/// Al ontlede logo's (per domein of mailadres): een rij die weer in beeld komt toont meteen het logo in plaats van
/// eerst de letter, en het plaatje wordt niet bij elke keer opnieuw ontleed.
enum DecodedLogos {
    private static let cache: NSCache<NSString, PlatformImage> = {
        let cache = NSCache<NSString, PlatformImage>()
        cache.countLimit = 400
        return cache
    }()

    static func image(for key: String) -> PlatformImage? { cache.object(forKey: key as NSString) }

    static func image(from data: Data, for key: String) -> PlatformImage? {
        guard let image = PlatformImage(data: data) else { return nil }
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    /// Klaar om een rondje te vullen (`LogoWindow`, `SenderLogo`). Buiten de hoofdthread: het kost een paar milliseconden.
    static func round(from data: Data, for key: String) async -> PlatformImage? {
        let sample = 64
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let icon = (0..<CGImageSourceGetCount(source)).compactMap({ CGImageSourceCreateImageAtIndex(source, $0, nil) })
                  .max(by: { $0.width < $1.width }),
              let bytes = drawn(icon, in: LogoWindow(), side: sample).flatMap({ context in
                  context.data.map { [UInt8](UnsafeRawBufferPointer(start: $0, count: sample * sample * 4)) }
              }),
              // 144: het grootste rondje (72 punten in het adresboek) op een scherm van 2x.
              let filled = drawn(icon, in: LogoWindow(rgba: bytes, side: sample), side: 144)?.makeImage() else { return nil }
        #if canImport(UIKit)
        let image = UIImage(cgImage: filled)
        #else
        let image = NSImage(cgImage: filled, size: .zero)
        #endif
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    /// Het vierkant om het rondje van `window`, `side` pixels breed.
    private static func drawn(_ icon: CGImage, in window: LogoWindow, side: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        if let color = window.background?.map({ CGFloat($0) / 255 }) {
            context.setFillColor(red: color[0], green: color[1], blue: color[2], alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
        // CoreGraphics telt van onder naar boven, `LogoWindow` van boven naar onder.
        let scale = Double(side) / window.diameter
        context.translateBy(x: Double(side) / 2 - window.x * scale, y: Double(side) / 2 - (1 - window.y) * scale)
        context.scaleBy(x: scale, y: scale)
        let longest = Double(max(icon.width, icon.height))
        let width = Double(icon.width) / longest, height = Double(icon.height) / longest
        context.draw(icon, in: CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height))
        return context
    }
}

/// Het logo van de afzender in een rondje: het vult het helemaal en steekt er nergens uit. Zonder logo `fallback`.
struct SenderLogo<Fallback: View>: View {
    /// Mag met naam ervoor; leeg: meteen `fallback`.
    let address: String
    let size: CGFloat
    /// Karmijn (Mac): recht en op deze kleur in plaats van een wit rondje.
    var square: Color?
    @ViewBuilder let fallback: () -> Fallback

    @State private var loaded: (key: String, image: PlatformImage)?

    private var key: String { "sender:" + address.lowercased() }
    private var logo: PlatformImage? {
        guard !address.isEmpty else { return nil }
        return loaded?.key == key ? loaded?.image : DecodedLogos.image(for: key)
    }
    private var ink: Color {
        #if os(iOS)
        Ph.ink
        #else
        ThingsColor.textPrimary
        #endif
    }

    var body: some View {
        Group {
            if let logo {
                let shape = RoundedRectangle(cornerRadius: square == nil ? size / 2 : 0, style: .circular)
                Image(platformImage: logo)
                    .resizable()
                    .interpolation(.high)
                    .background(square ?? .white)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(ink.opacity(0.1), lineWidth: 1))
            } else {
                fallback()
            }
        }
        .frame(width: size, height: size)
        .task(id: address) {
            guard !address.isEmpty else { return }
            // Ook bewaren als het uit de cache komt: die kan leeg raken terwijl het rondje in beeld is.
            if let logo { loaded = (key, logo); return }
            guard let data = await SenderLogoService.shared.logo(forAddress: address),
                  let image = await DecodedLogos.round(from: data, for: key) else { return }
            loaded = (key, image)
        }
        .accessibilityHidden(true)
    }
}

/// Toont het logo van een domein; bij mislukken de eerste letter van de klantnaam in een klein vierkant.
struct LogoView: View {
    /// Glas: ronde hoeken; een letter zonder logo staat in een rondje.
    private static var isGlas: Bool {
        #if os(iOS)
        Ph.isGlas
        #else
        ThemeStore.shared.look == .glas
        #endif
    }

    let domain: String
    let fallbackName: String
    var size: CGFloat = 16

    @State private var image: PlatformImage?
    @State private var didFail = false

    private var key: String { "logo:" + domain.lowercased() }

    var body: some View {
        ZStack {
            if let image = image ?? DecodedLogos.image(for: key) {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFit()
            } else if didFail {
                Text(String(fallbackName.first.map { String($0) } ?? "?").uppercased())
                    .font(.werk(size: size * 0.6, weight: .semibold))
                    .foregroundStyle(ThingsColor.tagText)
                    .frame(width: size, height: size)
                    .background(RoundedRectangle(cornerRadius: Self.isGlas ? size / 2 : 3, style: .continuous)
                        .fill(ThingsColor.tagBackground))
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Self.isGlas ? size * 0.28 : 3, style: .continuous))
        .accessibilityHidden(true)
        .task(id: domain) {
            if let cached = DecodedLogos.image(for: key) {
                image = cached
                return
            }
            image = nil
            didFail = false
            if let data = await LogoService.shared.logo(for: domain), let img = DecodedLogos.image(from: data, for: key) {
                image = img
            } else {
                didFail = true
            }
        }
    }
}
