import XCTest
@testable import WerkbankCore

final class ReelMatchTests: XCTestCase {
    func testNumbersMatchPaddedLabels() {
        let hours = (0..<24).map { String(format: "%02d", $0) }
        XCTAssertEqual(ReelMatch.index(typed: "9", labels: hours, near: 14), 9)
        XCTAssertEqual(ReelMatch.index(typed: "14", labels: hours, near: 3), 14)
    }

    func testNearestPrefersForward() {
        let days = ["ma 7 dec", "di 8 dec", "wo 9 dec", "do 10 dec", "vr 11 dec", "ma 14 dec"]
        XCTAssertEqual(ReelMatch.index(typed: "ma", labels: days, near: 2), 5)
        XCTAssertEqual(ReelMatch.index(typed: "dec", labels: days, near: 3), 3)
        XCTAssertNil(ReelMatch.index(typed: "jan", labels: days, near: 0))
    }

    func testNearestNumberForSteps() {
        let minutes = Array(stride(from: 0, to: 60, by: 5))
        XCTAssertEqual(ReelMatch.nearestNumber(typed: "14", numbers: minutes), 3)
        XCTAssertNil(ReelMatch.nearestNumber(typed: "x", numbers: minutes))
    }
}
