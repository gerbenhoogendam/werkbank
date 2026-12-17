import XCTest
@testable import WerkbankCore

final class TimelineProposalsTests: XCTestCase {
    private let day = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func at(_ clock: String) -> Date {
        let parts = clock.split(separator: ":").compactMap { Double($0) }
        return day.addingTimeInterval(parts[0] * 3600 + parts[1] * 60)
    }
    private func activity(_ from: String, _ to: String, _ kind: TimelineActivity.Kind, _ name: String,
                          _ client: String) -> TimelineActivity {
        TimelineActivity(start: at(from), end: at(to), kind: kind, name: name, client: client)
    }

    func testMergesWorkForOneClientWithACall() {
        let found = Timeline.proposals([
            activity("10:30", "11:22", .window, "Microsoft 365-beheer – Studio Licht", "Studio Licht"),
            activity("10:35", "10:48", .call, "Robin Smit", "Studio Licht"),
        ], booked: [])
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].what, "Microsoft 365-beheer, gebeld met Robin Smit")
        XCTAssertEqual(found[0].seconds, 52 * 60, "het gesprek valt binnen het venster en telt niet dubbel")
        XCTAssertEqual(found[0].start, at("10:30"))
        XCTAssertEqual(found[0].end, at("11:22"))
    }

    func testSeparateClientsAndGapsStaySeparate() {
        let found = Timeline.proposals([
            activity("09:05", "09:52", .teamViewer, "Kassa-pc Bakkerij Zon", "Bakkerij Zon"),
            activity("10:00", "10:30", .window, "Weekstart", ""),
            activity("10:30", "11:00", .window, "Studio Licht – beheer", "Studio Licht"),
            activity("14:08", "14:30", .window, "Re: kassabonnen Bakkerij Zon", "Bakkerij Zon"),
        ], booked: [])
        XCTAssertEqual(found.map(\.client), ["Bakkerij Zon", "Studio Licht", "Bakkerij Zon"], "zonder klant geen voorstel")
        XCTAssertEqual(found[0].what, "Kassa-pc via TeamViewer")
        XCTAssertEqual(found[2].what, "Kassabonnen")
        let imac = Timeline.proposals([activity("14:30", "15:45", .teamViewer, "iMac receptie", "Studio Licht")], booked: [])
        XCTAssertEqual(imac[0].what, "iMac receptie via TeamViewer")
    }

    func testGapWithinBridgeMergesAndKeepsGapOut() {
        let found = Timeline.proposals([
            activity("08:32", "09:05", .window, "Re: kassa storing Bakkerij Zon", "Bakkerij Zon"),
            activity("09:10", "09:52", .teamViewer, "Kassa-pc", "Bakkerij Zon"),
        ], booked: [])
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].what, "Kassa storing, Kassa-pc via TeamViewer")
        XCTAssertEqual(found[0].seconds, (33 + 42) * 60)
    }

    func testWrittenWorkAndSkippedProposalsDropOut() {
        let activities = [
            activity("11:40", "12:30", .teamViewer, "Laptop Mila", "Hoveniers Vos"),
            activity("13:15", "14:08", .window, "Offerte werkplekken.docx", "Helpdesk Noord"),
            activity("16:30", "17:05", .window, "Google Admin – janvos.voorbeeld.nl", "Jan Vos"),
        ]
        // 11:40–12:25 geschreven (45 van 50 min); 13:15–13:30 maar een kwart.
        let booked = [at("11:40")...at("12:25"), at("13:15")...at("13:30")]
        let found = Timeline.proposals(activities, booked: booked)
        XCTAssertEqual(found.map(\.client), ["Helpdesk Noord", "Jan Vos"])
        XCTAssertEqual(found[0].seconds, 38 * 60, "het geschreven kwartier telt niet nog eens")
        let skipped = Timeline.proposals(activities, booked: booked, skipped: [found[1].id])
        XCTAssertEqual(skipped.map(\.client), ["Helpdesk Noord"])
    }

    func testDescriptions() {
        XCTAssertEqual(Timeline.describe(activity("9:00", "9:30", .window, "Opstellen: Offerte werkplekken Helpdesk Noord",
                                                  "Helpdesk Noord")), "Offerte werkplekken")
        XCTAssertEqual(Timeline.describe(activity("9:00", "9:30", .teamViewer, "Bakkerij Zon", "Bakkerij Zon")),
                       "Bakkerij Zon via TeamViewer")
        XCTAssertEqual(Timeline.describe(activity("9:00", "9:30", .call, "06 98 76 54 32", "Jan Vos")),
                       "gebeld met 06 98 76 54 32")
    }
}
