import XCTest
@testable import WerkbankCore

final class QuarterStepTests: XCTestCase {
    func testDirection() {
        XCTAssertEqual(QuarterStep.direction(oldMinute: 0, newMinute: 1), 1)
        XCTAssertEqual(QuarterStep.direction(oldMinute: 59, newMinute: 0), 1)
        XCTAssertEqual(QuarterStep.direction(oldMinute: 0, newMinute: 59), -1)
        XCTAssertEqual(QuarterStep.direction(oldMinute: 30, newMinute: 29), -1)
        XCTAssertNil(QuarterStep.direction(oldMinute: 0, newMinute: 3))
        XCTAssertNil(QuarterStep.direction(oldMinute: 10, newMinute: 10))
    }

    func testDelta() {
        XCTAssertEqual(QuarterStep.delta(fromMinute: 0, up: true), 15)
        XCTAssertEqual(QuarterStep.delta(fromMinute: 15, up: true), 15)
        XCTAssertEqual(QuarterStep.delta(fromMinute: 7, up: true), 8)
        XCTAssertEqual(QuarterStep.delta(fromMinute: 45, up: true), 15)
        XCTAssertEqual(QuarterStep.delta(fromMinute: 0, up: false), -15)
        XCTAssertEqual(QuarterStep.delta(fromMinute: 7, up: false), -7)
        XCTAssertEqual(QuarterStep.delta(fromMinute: 30, up: false), -15)
    }
}
