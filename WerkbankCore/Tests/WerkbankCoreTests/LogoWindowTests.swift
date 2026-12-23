import XCTest
@testable import WerkbankCore

final class LogoWindowTests: XCTestCase {
    private typealias Colour = [UInt8]
    private let side = 64
    private let blue: Colour = [20, 60, 200, 255]
    private let white: Colour = [255, 255, 255, 255]
    private let clear: Colour = [0, 0, 0, 0]

    private func raster(_ color: (Int, Int) -> Colour) -> [UInt8] {
        (0..<side * side).flatMap { color($0 % side, $0 / side) }
    }

    /// Hoe ver het beeldmerk van het midden komt, in delen van de straal van het rondje (boven 1 steekt het uit).
    private func farthest(_ window: LogoWindow, where isMark: (Int, Int) -> Bool) -> Double {
        var far = 0.0
        for y in 0..<side {
            for x in 0..<side where isMark(x, y) {
                far = max(far, hypot((Double(x) + 0.5) / Double(side) - window.x, (Double(y) + 0.5) / Double(side) - window.y))
            }
        }
        return far / (window.diameter / 2)
    }

    func testIconWithOwnPlaneFillsTheCircle() {
        let window = LogoWindow(rgba: raster { x, y in (24..<40).contains(x) && (24..<40).contains(y) ? white : blue }, side: side)
        XCTAssertEqual(window.x, 0.5, accuracy: 0.01)
        XCTAssertLessThanOrEqual(window.diameter, 1)
        XCTAssertGreaterThan(window.diameter, 0.9)
        XCTAssertNil(window.background)
    }

    func testRoundedIconInTransparentMarginFillsTheCircle() {
        // Een vlak van 40 bij 40 met ronde hoeken in een doorzichtig vierkant van 64.
        let window = LogoWindow(rgba: raster { x, y in
            let dx = max(abs(Double(x) - 31.5) - 10, 0), dy = max(abs(Double(y) - 31.5) - 10, 0)
            return hypot(dx, dy) < 10 ? blue : clear
        }, side: side)
        XCTAssertEqual(window.diameter, 0.97 * 40 / 64, accuracy: 0.04)
        XCTAssertNil(window.background)
    }

    func testLooseMarkStaysWithinTheCircle() {
        // Een vierkant beeldmerk zonder vlak: de hoeken mogen niet uitsteken.
        for ground in [clear, white] {
            let mark = { (x: Int, y: Int) in (12..<52).contains(x) && (12..<52).contains(y) && (x < 30 || x > 33) && (y < 30 || y > 33) }
            let window = LogoWindow(rgba: raster { x, y in mark(x, y) ? blue : ground }, side: side)
            XCTAssertLessThanOrEqual(farthest(window, where: mark), 0.9)
            XCTAssertGreaterThan(farthest(window, where: mark), 0.8, "zo groot mogelijk")
        }
    }

    func testWordmarkOnPlaneIsShownWhole() {
        // Brede letters op een blauw vlak: het rondje wordt groter en het blauw loopt door.
        let mark = { (x: Int, y: Int) in (3..<61).contains(x) && (26..<38).contains(y) && x % 4 != 0 }
        let window = LogoWindow(rgba: raster { x, y in mark(x, y) ? white : blue }, side: side)
        XCTAssertGreaterThan(window.diameter, 1)
        XCTAssertEqual(window.background, [20, 60, 200])
        XCTAssertLessThan(farthest(window, where: mark), 1)
    }

    func testSoftEdgeOfWhiteDiscIsNoMark() {
        // Een wit rondje met een grijze schaduwrand en een letter erin: de letter bepaalt de maat.
        let letter = { (x: Int, y: Int) in (22..<42).contains(x) && (22..<42).contains(y) && (x + y) % 3 != 0 }
        let window = LogoWindow(rgba: raster { x, y in
            let r = hypot(Double(x) - 31.5, Double(y) - 31.5)
            return r > 30 ? clear : r > 29 ? [190, 190, 190, 255] : letter(x, y) ? blue : white
        }, side: side)
        XCTAssertLessThan(window.diameter, 0.6)
        XCTAssertLessThan(farthest(window, where: letter), 1)
    }

    func testPhotoAndGradientFillTheCircle() {
        let window = LogoWindow(rgba: raster { x, y in [UInt8(x * 4), UInt8(y * 4), 120, 255] }, side: side)
        XCTAssertEqual(window.diameter, 0.97, accuracy: 0.01)
        XCTAssertNil(window.background)
    }

    func testOffCentreMarkIsCentred() {
        let window = LogoWindow(rgba: raster { x, y in x < 20 && y > 40 && (x + y) % 5 != 0 ? blue : clear }, side: side)
        XCTAssertLessThan(window.x, 0.2)
        XCTAssertGreaterThan(window.y, 0.75)
    }

    func testEmptyImageKeepsTheWholeSquare() {
        for color in [clear, white] {
            let window = LogoWindow(rgba: raster { _, _ in color }, side: side)
            XCTAssertEqual(window.diameter, 1)
            XCTAssertNil(window.background)
        }
    }
}
