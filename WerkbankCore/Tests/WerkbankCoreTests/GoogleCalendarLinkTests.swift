import XCTest
@testable import WerkbankCore

final class GoogleCalendarLinkTests: XCTestCase {
    func testCalendarID() {
        XCTAssertEqual(GoogleCalendarLink.calendarID(fromPath: "/calendar/dav/gh%40voorbeeld.nl/events/"), "gh@voorbeeld.nl")
        XCTAssertEqual(GoogleCalendarLink.calendarID(fromPath: "/calendar/dav/abc%40group.calendar.google.com/events/"),
                       "abc@group.calendar.google.com")
        XCTAssertNil(GoogleCalendarLink.calendarID(fromPath: "/123456/calendars/home/"))
    }

    func testEventID() {
        XCTAssertEqual(GoogleCalendarLink.eventID(uid: "4k9v0abc12@google.com"), "4k9v0abc12")
        XCTAssertEqual(GoogleCalendarLink.eventID(uid: "abc123def"), "abc123def")
        // Een Exchange-uitnodiging zoals Google hem toont: "_60q30c1g60o30e1i60o4ac1g…".
        XCTAssertTrue(GoogleCalendarLink.eventID(uid: "040000008200E00074C5B7101A82E008").hasPrefix("_60q30c1g60o30e1i60o4ac1g"))
        XCTAssertEqual(GoogleCalendarLink.base32hex(Array("f".utf8)), "co")
        XCTAssertEqual(GoogleCalendarLink.base32hex(Array("foobar".utf8)), "cpnmuoj1e8")
    }

    func testEventLink() throws {
        let url = try XCTUnwrap(GoogleCalendarLink.event(uid: "abc123def@google.com", calendarID: "gh@voorbeeld.nl"))
        let eid = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value)
        let padded = eid + String(repeating: "=", count: (4 - eid.count % 4) % 4)
        XCTAssertEqual(String(data: try XCTUnwrap(Data(base64Encoded: padded)), encoding: .utf8), "abc123def gh@voorbeeld.nl")
        let occurrence = Date(timeIntervalSince1970: 1_797_400_800) // 16 dec 2026 06:00 UTC
        let repeated = try XCTUnwrap(GoogleCalendarLink.event(uid: "abc123def", calendarID: "x", occurrence: occurrence))
        let decoded = try XCTUnwrap(URLComponents(url: repeated, resolvingAgainstBaseURL: false)?.queryItems?.first?.value)
        let data = try XCTUnwrap(Data(base64Encoded: decoded + String(repeating: "=", count: (4 - decoded.count % 4) % 4)))
        XCTAssertEqual(String(data: data, encoding: .utf8), "abc123def_20261216T060000Z x")
        XCTAssertNil(GoogleCalendarLink.event(uid: "", calendarID: "x"))
    }

    func testDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        XCTAssertEqual(GoogleCalendarLink.day(Date(timeIntervalSince1970: 1_797_400_800), calendar: calendar).absoluteString,
                       "https://calendar.google.com/calendar/r/day/2026/12/16")
    }
}
