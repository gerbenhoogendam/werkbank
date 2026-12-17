import XCTest
@testable import WerkbankCore

final class MailThreadRowsTests: XCTestCase {
    private func mail(_ id: String, _ minutes: Double) -> GmailThreadMessage {
        GmailThreadMessage(id: id, date: Date(timeIntervalSince1970: minutes * 60), labels: [], from: "a@voorbeeld.nl",
                           to: "b@voorbeeld.nl", cc: "", subject: "Offerte", snippet: "")
    }

    func testEarlierIsNewestFirstWithoutTheHead() {
        let thread = [mail("a", 1), mail("b", 2), mail("c", 3), mail("d", 4)]
        XCTAssertEqual(MailThreadRows.earlier(thread, head: "c").map(\.id), ["d", "b", "a"])
        XCTAssertEqual(MailThreadRows.earlier(thread, head: "x").map(\.id), ["d", "c", "b", "a"])
        XCTAssertEqual(MailThreadRows.earlier([mail("a", 1)], head: "a").map(\.id), [])
    }

    func testStepGoesThroughOpenThreadsOnly() {
        let open = ["t1": ["t1b", "t1c"]]
        let rows = MailThreadRows.positions(heads: ["t1", "t2", "t3"]) { open[$0] ?? [] }
        typealias P = MailThreadRows.Position
        XCTAssertEqual(rows, [P(head: "t1"), P(head: "t1", earlier: "t1b"), P(head: "t1", earlier: "t1c"),
                              P(head: "t2"), P(head: "t3")])
        XCTAssertEqual(MailThreadRows.step(P(head: "t1"), by: 1, in: rows), P(head: "t1", earlier: "t1b"))
        XCTAssertEqual(MailThreadRows.step(P(head: "t1", earlier: "t1c"), by: 1, in: rows), P(head: "t2"))
        XCTAssertEqual(MailThreadRows.step(P(head: "t2"), by: -1, in: rows), P(head: "t1", earlier: "t1c"))
        XCTAssertEqual(MailThreadRows.step(P(head: "t3"), by: 1, in: rows), P(head: "t3"))
        XCTAssertEqual(MailThreadRows.step(P(head: "t1"), by: -1, in: rows), P(head: "t1"))
    }

    func testStepFromAMailThatIsNoLongerShown() {
        typealias P = MailThreadRows.Position
        let rows = MailThreadRows.positions(heads: ["t1", "t2"]) { _ in [] }
        // Gesprek dichtgeklapt: verder vanaf de bovenste regel van dat gesprek.
        XCTAssertEqual(MailThreadRows.step(P(head: "t1", earlier: "t1b"), by: 1, in: rows), P(head: "t2"))
        XCTAssertEqual(MailThreadRows.step(P(head: "weg"), by: 1, in: rows), P(head: "t1"))
        XCTAssertEqual(MailThreadRows.step(nil, by: 1, in: rows), P(head: "t1"))
        XCTAssertNil(MailThreadRows.step(nil, by: 1, in: []))
    }
}
