import Foundation

public struct ClientResolution: Equatable {
    public var name: String
    /// Registreerbaar domein van de afzender, bijv. `studio-noord.nl`.
    public var registrableDomain: String
    /// Domein waarvoor een logo gezocht moet worden. `nil` bij freemail (geen logo).
    public var logoDomain: String?
    public var isFreemail: Bool
}

public enum ClientNaming {
    public static let freemailDomains: Set<String> = [
        "gmail.com", "outlook.com", "hotmail.com", "live.nl", "icloud.com", "me.com",
        "yahoo.com", "ziggo.nl", "kpnmail.nl", "hetnet.nl", "planet.nl", "xs4all.nl",
        "googlemail.com", "outlook.nl", "hotmail.nl", "live.com", "msn.com", "mac.com", "yahoo.nl",
        "proton.me", "protonmail.com", "gmx.net", "gmx.com", "web.de", "mail.com", "upcmail.nl",
        "home.nl", "casema.nl", "chello.nl", "quicknet.nl", "telfort.nl", "caiway.nl", "zeelandnet.nl",
        "solcon.nl", "kpnplanet.nl", "wxs.nl", "xmsnet.nl", "zonnet.nl", "online.nl", "tele2.nl", "versatel.nl",
        "hccnet.nl", "onsbrabantnet.nl", "12move.nl", "freeler.nl", "kabelfoon.nl", "tiscali.nl", "worldonline.nl",
        "telenet.be", "skynet.be", "live.be", "hotmail.be", "outlook.be", "ymail.com", "aol.com", "hotmail.co.uk",
        "yahoo.co.uk",
    ]

    /// Tweeledige extensies waarbij het registreerbare domein drie labels lang is (`bedrijf.co.uk`).
    static let twoLevelSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "me.uk", "ltd.uk", "plc.uk", "net.uk",
        "com.au", "net.au", "org.au", "edu.au", "co.nz", "org.nz", "co.jp", "co.za",
        "com.br", "com.tr", "com.mx", "com.ar", "co.in", "co.kr", "com.cn", "com.hk", "com.sg",
    ]

    /// Domeinnaam uit een e-mailadres, in kleine letters.
    public static func domain(ofAddress address: String) -> String? {
        guard let at = address.lastIndex(of: "@") else { return nil }
        let host = address[address.index(after: at)...]
            .trimmingCharacters(in: CharacterSet(charactersIn: " >.\t"))
            .lowercased()
        return host.isEmpty ? nil : host
    }

    /// `mail.studio-noord.nl` → `studio-noord.nl`; `shop.bedrijf.co.uk` → `bedrijf.co.uk`.
    public static func registrableDomain(of host: String) -> String {
        let labels = host.lowercased().split(separator: ".").map(String.init)
        guard labels.count > 2 else { return labels.joined(separator: ".") }
        let lastTwo = labels.suffix(2).joined(separator: ".")
        if twoLevelSuffixes.contains(lastTwo) {
            return labels.suffix(3).joined(separator: ".")
        }
        return lastTwo
    }

    /// `studio-noord.nl` → `Studio Noord`: het label vóór de extensie, `-`/`_` als spatie,
    /// elk woord met hoofdletter.
    public static func name(fromRegistrableDomain domain: String) -> String {
        let label = domain.split(separator: ".").first.map(String.init) ?? domain
        let words = label
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { word -> String in
                guard let first = word.first else { return "" }
                return first.uppercased() + word.dropFirst()
            }
        return words.joined(separator: " ")
    }

    /// Een bedrijfsnaam uit een domein, in losse woorden: `drukkerijnoord.example` → "Drukkerij Noord", `ict-beheer.example`
    /// → "ICT Beheer". Een stuk zonder streepje wordt opgedeeld in zo min mogelijk woorden die `isWord` kent (de
    /// woordenlijst van het systeem); lukt dat niet, dan blijft het één woord. Een los stuk van hoogstens drie letters
    /// is een afkorting (hoofdletters); met cijfers wordt er niets opgedeeld.
    public static func companyName(fromDomain domain: String, isWord: (String) -> Bool) -> String {
        let label = registrableDomain(of: domain).split(separator: ".").first.map(String.init) ?? domain
        if label.contains(where: \.isNumber) { return label.prefix(1).uppercased() + label.dropFirst() }
        var result = ""
        var previousShort = false
        for part in label.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init) {
            let short = part.count <= 3
            let words = short ? [part.uppercased()] : split(part, isWord: isWord)
                .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            // Twee afkortingen met een streepje ertussen blijven aan elkaar: "AB-XY".
            if !result.isEmpty { result += short && previousShort ? "-" : " " }
            result += words.joined(separator: " ")
            previousShort = short
        }
        return result
    }

    /// Zo min mogelijk woorden van minstens twee letters; bij gelijk aantal de verdeling met het langste kortste woord.
    static func split(_ text: String, isWord: (String) -> Bool) -> [String] {
        let chars = Array(text.lowercased())
        let n = chars.count
        guard n > 0 else { return [] }
        // best[i]: de beste verdeling van de eerste i letters.
        var best: [[String]?] = Array(repeating: nil, count: n + 1)
        best[0] = []
        for end in 1...n {
            for start in 0..<end where end - start >= 2 {
                guard let before = best[start] else { continue }
                let word = String(chars[start..<end])
                guard isWord(word) else { continue }
                let candidate = before + [word]
                if let current = best[end] {
                    let fewer = candidate.count < current.count
                    let longer = candidate.count == current.count
                        && candidate.map(\.count).min()! > current.map(\.count).min()!
                    if fewer || longer { best[end] = candidate }
                } else {
                    best[end] = candidate
                }
            }
        }
        return best[n] ?? [String(chars)]
    }

    /// Bepaalt de klant bij een afzender.
    /// 1. Koppeltabel (domein → klant), eerst het volledige domein, dan het registreerbare domein.
    /// 2. Bij freemail de weergavenaam van de afzender, zonder logo.
    /// 3. Anders de naam afgeleid uit het registreerbare domein.
    ///
    /// - Parameter mapping: sleutels in kleine letters.
    public static func resolve(displayName: String?,
                               address: String?,
                               mapping: [String: String] = [:]) -> ClientResolution? {
        guard let address, let host = domain(ofAddress: address) else { return nil }
        let registrable = registrableDomain(of: host)
        let isFreemail = freemailDomains.contains(registrable)

        if let mapped = mapping[host] ?? mapping[registrable],
           !mapped.trimmingCharacters(in: .whitespaces).isEmpty {
            return ClientResolution(name: mapped, registrableDomain: registrable,
                                    logoDomain: isFreemail ? nil : registrable, isFreemail: isFreemail)
        }

        if isFreemail {
            let trimmed = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = trimmed.isEmpty ? (address.split(separator: "@").first.map(String.init) ?? address) : trimmed
            return ClientResolution(name: name, registrableDomain: registrable,
                                    logoDomain: nil, isFreemail: true)
        }

        return ClientResolution(name: name(fromRegistrableDomain: registrable),
                                registrableDomain: registrable, logoDomain: registrable, isFreemail: false)
    }
}
