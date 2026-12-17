import CryptoKit
import XCTest
@testable import WerkbankCore

final class LicenseTests: XCTestCase {
    private let owner = Curve25519.Signing.PrivateKey()
    private var publicKey: String { License.publicKeyText(owner) }

    func testValidKey() throws {
        let key = try License.key(domains: ["Klant.example"], privateKey: owner)
        XCTAssertEqual(License.domains(fromKey: key, publicKey: publicKey), ["klant.example"])
        XCTAssertEqual(License.domains(fromKey: " \(key)\n", publicKey: publicKey), ["klant.example"])
        XCTAssertFalse(publicKey.contains("/"))
        let two = try License.key(domains: ["klant.example", "dochter.example"], privateKey: owner)
        XCTAssertEqual(License.domains(fromKey: two, publicKey: publicKey), ["klant.example", "dochter.example"])
    }

    func testOtherOwnerOrTamperedDomain() throws {
        let key = try License.key(domains: ["klant.example"], privateKey: owner)
        // Ondertekend met een andere sleutel.
        let stranger = try License.key(domains: ["klant.example"], privateKey: Curve25519.Signing.PrivateKey())
        XCTAssertNil(License.domains(fromKey: stranger, publicKey: publicKey))
        // Ander of extra domein met de handtekening van het echte.
        let signature = key.split(separator: ".")[1]
        for payload in ["ander.example", "klant.example,ander.example"] {
            XCTAssertNil(License.domains(fromKey: Base64URL.encode(Data(payload.utf8)) + "." + signature, publicKey: publicKey))
        }
        // Rommel, leeg, geen publieke sleutel.
        XCTAssertNil(License.domains(fromKey: "", publicKey: publicKey))
        XCTAssertNil(License.domains(fromKey: "abc", publicKey: publicKey))
        XCTAssertNil(License.domains(fromKey: key + ".x", publicKey: publicKey))
        XCTAssertNil(License.domains(fromKey: key, publicKey: ""))
    }

    func testAllowsOnlyThoseDomains() {
        let domains = ["klant.example", "dochter.example"]
        XCTAssertTrue(License.allows(email: "piet@klant.example", domains: domains))
        XCTAssertTrue(License.allows(email: "Piet@KLANT.example", domains: domains))
        XCTAssertTrue(License.allows(email: "piet@dochter.example", domains: domains))
        XCTAssertFalse(License.allows(email: "piet@mail.klant.example", domains: domains))
        XCTAssertFalse(License.allows(email: "piet@klant.example.nep", domains: domains))
        XCTAssertFalse(License.allows(email: "piet@andereklant.example", domains: domains))
        XCTAssertFalse(License.allows(email: "klant.example", domains: domains))
    }
}
