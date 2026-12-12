import XCTest
@testable import WerkbankCore

final class SnippetSearchTests: XCTestCase {
    let titles = ["Back-up mislukt", "Hulp op afstand", "Logo", "Wachtwoord resetten"]
    let texts = ["De externe schijf was niet aangesloten.", "Stuur me het ID en wachtwoord die je ziet.", "\u{FFFC}",
                 "Je wachtwoord zet je zelf opnieuw."]

    func testTitleBeforeContentAndPrefixFirst() {
        XCTAssertEqual(SnippetSearch.matches("wacht", titles: titles, texts: texts), [3, 1])
        XCTAssertEqual(SnippetSearch.matches("o", titles: ["Hulp op afstand", "Openingstijden"], texts: ["", ""]), [1, 0])
    }

    func testEmptyQueryGivesAll() {
        XCTAssertEqual(SnippetSearch.matches("  ", titles: titles, texts: texts), [0, 1, 2, 3])
    }

    func testIgnoresCaseAndAccents() {
        XCTAssertEqual(SnippetSearch.matches("SCHIJF", titles: titles, texts: texts), [0])
        XCTAssertEqual(SnippetSearch.matches("café", titles: ["Cafe"], texts: [""]), [0])
        XCTAssertEqual(SnippetSearch.matches("printer", titles: titles, texts: texts), [])
    }

    func testExcerptStartsNearTheHit() {
        let long = "Start het programma via de website en geef me daarna het ID en wachtwoord die je dan ziet."
        let excerpt = SnippetSearch.excerpt(long, around: "wachtwoord", lead: 10)
        XCTAssertTrue(excerpt.hasPrefix("…"))
        XCTAssertTrue(excerpt.contains("wachtwoord"))
        XCTAssertEqual(SnippetSearch.excerpt("Kort\n\nstuk \u{FFFC} tekst", around: "stuk"), "Kort stuk tekst")
    }

    func testTrigger() {
        func query(_ text: String) -> String? {
            SnippetSearch.trigger(in: text, cursor: text.endIndex).map { String(text[$0]) }
        }
        XCTAssertEqual(query("/"), "/")
        XCTAssertEqual(query("Hoi Jan,\n/wacht"), "/wacht")
        XCTAssertEqual(query("zie /open tijden"), "/open tijden")
        XCTAssertNil(query("en/of"))
        XCTAssertNil(query("https://voorbeeld.nl"))
        XCTAssertNil(query("/wacht\nverder"))
        XCTAssertNil(query("geen schuine streep"))
        XCTAssertNil(query("/" + String(repeating: "a", count: 41)))
        let text = "/wacht verder"
        let cursor = text.index(text.startIndex, offsetBy: 6)
        XCTAssertEqual(SnippetSearch.trigger(in: text, cursor: cursor).map { String(text[$0]) }, "/wacht")
    }
}
