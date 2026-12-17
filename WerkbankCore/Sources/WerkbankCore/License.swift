import CryptoKit
import Foundation

/// Licentie van de klantversie: een sleutel "<domeinen>.<handtekening>" (beide base64url; de domeinen gescheiden door
/// komma's), met Ed25519 ondertekend door de eigenaar. De app kent alleen de publieke sleutel; een sleutel werkt alleen
/// met mailadressen van zijn domeinen. Een domein erbij is een nieuwe sleutel, geen nieuwe build.
public enum License {
    /// De domeinen uit `key` als de handtekening klopt bij `publicKey` (32 bytes, base64url); anders nil.
    public static func domains(fromKey key: String, publicKey: String) -> [String]? {
        let parts = key.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let payload = Base64URL.decode(String(parts[0])),
              let signature = Base64URL.decode(String(parts[1])),
              let raw = Base64URL.decode(publicKey.trimmingCharacters(in: .whitespacesAndNewlines)),
              let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              verifier.isValidSignature(signature, for: payload),
              let text = String(data: payload, encoding: .utf8) else { return nil }
        let domains = text.split(separator: ",").map(String.init)
        return domains.isEmpty ? nil : domains
    }

    /// Hoort het mailadres bij een van de domeinen: precies dat domein, zonder subdomeinen; hoofdletters tellen niet.
    public static func allows(email: String, domains: [String]) -> Bool {
        guard let at = email.lastIndex(of: "@") else { return false }
        let own = email[email.index(after: at)...].lowercased()
        return domains.contains { $0.lowercased() == own }
    }

    /// Een sleutel voor `domains` (het hulpprogramma van de eigenaar, `licentie maak`).
    public static func key(domains: [String], privateKey: Curve25519.Signing.PrivateKey) throws -> String {
        let payload = Data(domains.map { $0.lowercased() }.joined(separator: ",").utf8)
        return Base64URL.encode(payload) + "." + Base64URL.encode(try privateKey.signature(for: payload))
    }

    /// De publieke sleutel zoals de app hem leest (base64url, past zonder "//" in een xcconfig).
    public static func publicKeyText(_ privateKey: Curve25519.Signing.PrivateKey) -> String {
        Base64URL.encode(privateKey.publicKey.rawRepresentation)
    }
}
