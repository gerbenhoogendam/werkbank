import XCTest
@testable import WerkbankCore

final class LicenseTests: XCTestCase {
    func testDomainsFromBuildSetting() {
        XCTAssertEqual(License.domains("klant.example"), ["klant.example"])
        XCTAssertEqual(License.domains(" Klant.example, @dochter.example  ander.example "),
                       ["klant.example", "dochter.example", "ander.example"])
        XCTAssertEqual(License.domains(""), [])
        XCTAssertEqual(License.domains(" , "), [])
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
        XCTAssertFalse(License.allows(email: "piet@klant.example", domains: []))
    }
}
