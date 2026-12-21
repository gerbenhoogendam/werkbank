import XCTest
@testable import WerkbankCore

final class MailPrintTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }

    private func date(_ day: Int, _ month: Int, _ year: Int = 2026, hour: Int = 9, minute: Int = 42) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testDates() {
        XCTAssertEqual(MailPrintHTML.longDate(date(15, 12), calendar: calendar), "di 15 dec 2026 · 09:42")
        XCTAssertEqual(MailPrintHTML.shortDate(date(12, 12, hour: 16, minute: 20), calendar: calendar), "za 12 dec · 16:20")
        XCTAssertEqual(MailPrintHTML.range(date(12, 12), date(16, 12), calendar: calendar), "12 – 16 dec 2026")
        XCTAssertEqual(MailPrintHTML.range(date(28, 11), date(3, 12), calendar: calendar), "28 nov – 3 dec 2026")
        XCTAssertEqual(MailPrintHTML.range(date(30, 12), date(2, 1, 2027), calendar: calendar), "30 dec 2026 – 2 jan 2027")
        XCTAssertEqual(MailPrintHTML.range(date(16, 12), date(16, 12, hour: 18), calendar: calendar), "16 dec 2026")
    }

    func testInitials() {
        XCTAssertEqual(MailPrintHTML.initials(MailAddress(name: "Anna Antonis", address: "a@voorbeeld.nl")), "AA")
        XCTAssertEqual(MailPrintHTML.initials(MailAddress(name: "Jeroen van der Müller", address: "j@voorbeeld.nl")), "JM")
        XCTAssertEqual(MailPrintHTML.initials(MailAddress(name: nil, address: "info@voorbeeld.nl")), "I")
    }

    func testSingleAndThread() {
        let anna = MailPrintItem(from: MailAddress(name: "Anna Antonis", address: "a.antonis@voorbeeld.nl"),
                                 to: "\"Jeroen Müller\" <jeroen@voorbeeld.nl>", cc: "info@voorbeeld.nl",
                                 date: date(15, 12), bodyHTML: "<p>Hoi Jeroen</p>",
                                 files: [(name: "Offerte <1>.pdf", bytes: 218_000)])
        let html = MailPrintHTML.single(anna, subject: "Offerte & verhuizing", head: "", calendar: calendar)
        XCTAssertTrue(html.contains("Offerte &amp; verhuizing"))
        XCTAssertTrue(html.contains("Jeroen Müller &lt;jeroen@voorbeeld.nl&gt;"))
        XCTAssertTrue(html.contains(">Cc<"))
        XCTAssertTrue(html.contains("Offerte &lt;1&gt;.pdf"))
        XCTAssertTrue(html.contains("<p>Hoi Jeroen</p>"))

        var jeroen = anna
        jeroen.from = MailAddress(name: "Jeroen Müller", address: "jeroen@voorbeeld.nl")
        jeroen.to = "Anna Antonis <a.antonis@voorbeeld.nl>"
        jeroen.cc = ""
        jeroen.date = date(16, 12)
        jeroen.files = []
        let thread = MailPrintHTML.thread([anna, jeroen], subject: "Offerte", head: "", calendar: calendar)
        XCTAssertTrue(thread.contains("Gesprek · 2 berichten · 15 – 16 dec 2026"))
        XCTAssertTrue(thread.contains("Anna Antonis, Jeroen Müller, info@voorbeeld.nl"))
        XCTAssertTrue(thread.contains("aan Jeroen Müller, cc info@voorbeeld.nl"))
        XCTAssertEqual(thread.components(separatedBy: "<article>").count - 1, 2)
    }
}
