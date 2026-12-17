import CryptoKit
import Foundation
import WerkbankCore

// Licentiesleutels voor de klantversie (Klant-build). De geheime sleutel staat alleen op de Mac van de eigenaar,
// buiten de repo; de app krijgt de publieke sleutel via LICENTIE_SLEUTEL in Config/Local.xcconfig.
//
//   licentie sleutelpaar        eenmalig: maakt de geheime sleutel en toont de regel voor Local.xcconfig
//   licentie publiek            toont die regel nog eens
//   licentie maak <domein> …    een licentiesleutel voor de Google-domeinen van een klant (één of meer)

// LICENTIE_MAP: een andere map voor de geheime sleutel (ook om te testen zonder de echte aan te raken).
let folder = ProcessInfo.processInfo.environment["LICENTIE_MAP"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    ?? FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Zwoegbank-licentie", isDirectory: true)
let secretFile = folder.appendingPathComponent("geheime-sleutel")

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func secret() -> Curve25519.Signing.PrivateKey {
    guard let text = try? String(contentsOf: secretFile, encoding: .utf8),
          let raw = Base64URL.decode(text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
        fail("Geen geheime sleutel in \(secretFile.path). Eerst: licentie sleutelpaar")
    }
    return key
}

func printPublic(_ key: Curve25519.Signing.PrivateKey) {
    print("Zet deze regel in Config/Local.xcconfig (de publieke sleutel, mag gezien worden):")
    print("LICENTIE_SLEUTEL = \(License.publicKeyText(key))")
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "sleutelpaar":
    if FileManager.default.fileExists(atPath: secretFile.path) {
        fail("Er is al een geheime sleutel (\(secretFile.path)). Weggooien maakt alle uitgegeven licenties ongeldig.")
    }
    let key = Curve25519.Signing.PrivateKey()
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(Base64URL.encode(key.rawRepresentation).utf8).write(to: secretFile, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: secretFile.path)
    } catch {
        fail("Kon de geheime sleutel niet bewaren: \(error.localizedDescription)")
    }
    print("Geheime sleutel bewaard in \(secretFile.path). Maak er een reservekopie van (bijvoorbeeld in 1Password).")
    printPublic(key)
case "publiek":
    printPublic(secret())
case "maak":
    let domains = args.dropFirst().map { $0.lowercased() }
    guard !domains.isEmpty, domains.allSatisfy({ $0.contains(".") && !$0.contains("@") && !$0.contains(",") }) else {
        fail("Gebruik: licentie maak <domein> [<domein> …]   (bijvoorbeeld klant.example, zonder @)")
    }
    let key = secret()
    let license: String
    do { license = try License.key(domains: domains, privateKey: key) } catch { fail("Ondertekenen mislukt: \(error)") }
    // Zelfde controle als de app.
    guard License.domains(fromKey: license, publicKey: License.publicKeyText(key)) == domains else {
        fail("De sleutel controleert niet; niet uitgeven.")
    }
    print(license)
default:
    fail("Gebruik: licentie sleutelpaar | publiek | maak <domein>")
}
