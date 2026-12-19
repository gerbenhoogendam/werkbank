import XCTest
@testable import WerkbankCore

final class TimelineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    func testSamplesOfOneWindowMergeAndSwitchStartsNewSpan() {
        var spans: [TimelineSpan] = []
        for s in stride(from: 0.0, through: 20, by: 5) {
            Timeline.record(app: "Mail", title: "Re: kassa", at: at(s), input: s == 10 || s == 15, interval: 5, into: &spans)
        }
        Timeline.record(app: "Safari", title: "Beheer", at: at(25), input: true, interval: 5, into: &spans)
        XCTAssertEqual(spans.count, 2)
        XCTAssertEqual(spans[0].start, at(0))
        XCTAssertEqual(spans[0].end, at(20))
        XCTAssertEqual(spans[0].input, [at(5)...at(15)])
        // Het nieuwe venster sluit aan op het vorige.
        XCTAssertEqual(spans[1].start, at(20))
        XCTAssertEqual(spans[1].input, [at(20)...at(25)])
    }

    func testLongGapStartsNewSpanOfSameWindow() {
        var spans: [TimelineSpan] = []
        Timeline.record(app: "Mail", title: "A", at: at(0), input: false, interval: 5, into: &spans)
        Timeline.record(app: "Mail", title: "A", at: at(60), input: false, interval: 5, into: &spans)
        XCTAssertEqual(spans.map(\.start), [at(0), at(60)])
    }

    func testConcurrentSessionsEachExtend() {
        var spans: [TimelineSpan] = []
        for s in stride(from: 0.0, through: 10, by: 5) {
            Timeline.record(app: "TeamViewer", title: "Kassa-pc", at: at(s), input: false, interval: 5, concurrent: true, into: &spans)
            Timeline.record(app: "TeamViewer", title: "Laptop Mila", at: at(s), input: false, interval: 5, concurrent: true, into: &spans)
        }
        XCTAssertEqual(spans.count, 2)
        XCTAssertEqual(spans.map(\.end), [at(10), at(10)])
    }

    func testCallPerWindowAndNameReplacesNumber() {
        var spans: [TimelineSpan] = []
        Timeline.recordCall(caller: nil, at: at(0), interval: 5, newCall: true, into: &spans)
        Timeline.recordCall(caller: "101", at: at(5), interval: 5, newCall: false, into: &spans)
        Timeline.recordCall(caller: "Robin Smit", at: at(10), interval: 5, newCall: false, into: &spans)
        Timeline.recordCall(caller: "Groepsgesprek", at: at(15), interval: 5, newCall: false, into: &spans)
        // Een volgend gesprek vlak erna heeft een eigen belvenster.
        Timeline.recordCall(caller: "0612345678", at: at(20), interval: 5, newCall: true, into: &spans)
        Timeline.recordCall(caller: nil, at: at(60), interval: 5, newCall: false, into: &spans)
        XCTAssertEqual(spans.map(\.title), ["Robin Smit", "0612345678", ""])
        XCTAssertEqual(spans.map(\.start), [at(0), at(20), at(60)])
        XCTAssertEqual(spans[0].end, at(15))
    }

    func testCallerFromCallWindowTexts() {
        // Zoals ContactDesktop het belvenster laat lezen (18 dec gemeten, nummers en namen verzonnen).
        func texts(_ heading: String, _ rest: [String]) -> [(role: String, text: String)] {
            [("AXWindow", "Contact Desktop gesprek"), ("AXHeading", heading)] + rest.map { ("AXStaticText", $0) }
                + [("AXButton", "deny")]
        }
        XCTAssertEqual(Timeline.caller(in: texts("Verbonden", ["Verbonden", "0612345678", " Mobiele telefonie ", " 00:04 "])),
                       "0612345678")
        XCTAssertEqual(Timeline.caller(in: texts("Klantenlijn Groepsgesprek",
                                                 ["Klantenlijn", "Groepsgesprek", "0301234567", " Utrecht ", " 00:37 "])),
                       "0301234567")
        XCTAssertEqual(Timeline.caller(in: texts("Inkomende oproep", ["Inkomende oproep", "101"])), "101")
        XCTAssertNil(Timeline.caller(in: [("AXStaticText", "Wil je dat ik het gesprek analyseer?")]))
    }

    func testCutRemovesTimeAway() {
        var spans = [TimelineSpan(start: at(0), end: at(100), app: "Mail", title: "A", input: [at(0)...at(20), at(80)...at(100)]),
                     TimelineSpan(start: at(100), end: at(200), app: "Mail", title: "B")]
        Timeline.cut(&spans, after: at(50))
        XCTAssertEqual(spans.count, 1)
        XCTAssertEqual(spans[0].end, at(50))
        XCTAssertEqual(spans[0].input, [at(0)...at(20)])
    }

    func testSessionsBridgeShortInterruptions() {
        let spans = [
            TimelineSpan(start: at(0), end: at(400), app: "TeamViewer", title: "Kassa-pc", input: [at(0)...at(100)]),
            TimelineSpan(start: at(400), end: at(500), app: "Mail", title: "Re: kassa"),
            TimelineSpan(start: at(500), end: at(900), app: "TeamViewer", title: "Kassa-pc", input: [at(600)...at(650)]),
            TimelineSpan(start: at(900), end: at(1000), app: "Mail", title: "Re: kassa"),
            TimelineSpan(start: at(2000), end: at(2300), app: "TeamViewer", title: "Kassa-pc"),
        ]
        let sessions = Timeline.sessions(spans, minimum: 600, bridge: 180)
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].start, at(0))
        XCTAssertEqual(sessions[0].end, at(900))
        XCTAssertEqual(sessions[0].input, 150)
        XCTAssertEqual(sessions[0].title, "Kassa-pc")
    }

    private let clients = [ClientRecord(name: "Bakkerij Zon", domains: ["bakkerijzon.voorbeeld.nl"]),
                           ClientRecord(name: "Studio Licht", domains: ["studiolicht.voorbeeld.nl"]),
                           ClientRecord(name: "Oud BV", status: "FAILLIET")]
    private let contacts = [ABContact(givenName: "Mila", familyName: "Stam", organization: "Hoveniers Vos"),
                            ABContact(givenName: "Mila", familyName: "Stam", phones: [.init(value: "0612345678")]),
                            ABContact(givenName: "Lotte", familyName: "de Vries", organization: "bakkerij zon",
                                      phones: [.init(value: "06 98 76 54 32")]),
                            ABContact(givenName: "Jan", familyName: "Vos", organization: "Hoveniers Vos"),
                            ABContact(givenName: "Jan", familyName: "Bakker", organization: "Bakker Elektro")]

    private func guess(_ text: String, loose: Bool = false) -> TimelineGuess? {
        TimelineClients(clients: clients, domainMap: ClientList.domainMap(clients), contacts: contacts)
            .guess(text, looseNames: loose)
    }

    func testGuessByDomainInTitleOrAddress() {
        XCTAssertEqual(guess("Google Admin – mail.bakkerijzon.voorbeeld.nl")?.client, "Bakkerij Zon")
        XCTAssertEqual(guess("licenties@studiolicht.voorbeeld.nl – Postvak IN")?.via, "domein studiolicht.voorbeeld.nl")
        XCTAssertNil(guess("Offerte werkplekken.docx"))
    }

    func testGuessByClientNameAsWholeWord() {
        XCTAssertEqual(guess("Microsoft 365-beheer – Studio Licht")?.client, "Studio Licht")
        XCTAssertNil(guess("Studio Lichtenberg"))
        XCTAssertNil(guess("Oud BV administratie"))
    }

    func testGuessByContactNameMapsOrganizationToClient() {
        XCTAssertEqual(guess("Gesprek met Lotte de Vries"), TimelineGuess(client: "Bakkerij Zon", via: "adresboek: Lotte de Vries"))
        // Alleen een voornaam: alleen bij een TeamViewer-naam, en alleen als die voornaam bij één bedrijf hoort.
        XCTAssertNil(guess("Laptop Mila"))
        XCTAssertEqual(guess("Laptop Mila", loose: true), TimelineGuess(client: "Hoveniers Vos", via: "adresboek: Mila Stam"))
        XCTAssertNil(guess("Laptop Jan", loose: true))
    }

    func testGuessByPhoneNumber() {
        let index = TimelineClients(clients: clients, domainMap: [:], contacts: contacts)
        XCTAssertEqual(index.guess(number: "+31 6 98765432"), TimelineGuess(client: "Bakkerij Zon", via: "nummer van Lotte de Vries"))
        XCTAssertNil(index.guess(number: "0612345678"))
    }

    func testClipKinds() {
        XCTAssertEqual(Timeline.clipKind(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]), .concealed)
        XCTAssertEqual(Timeline.clipKind(types: ["public.utf8-plain-text", "org.nspasteboard.TransientType"]), .skip)
        XCTAssertEqual(Timeline.clipKind(types: ["public.utf8-plain-text"]), .normal)
    }

    func testPreviewTakesFirstLineAndShortens() {
        XCTAssertEqual(Timeline.preview("\n  192.168.10.20  \nnog iets"), "192.168.10.20")
        XCTAssertEqual(Timeline.preview(String(repeating: "a", count: 200))?.count, 120)
        XCTAssertNil(Timeline.preview(" \n "))
    }

    func testCleanTitle() {
        XCTAssertEqual(Timeline.cleanTitle("Offerte.docx — Bewerkt", bundleID: "com.microsoft.Word"), "Offerte.docx")
        XCTAssertEqual(Timeline.cleanTitle("Notities*", bundleID: ""), "Notities")
        XCTAssertEqual(Timeline.cleanTitle("Postvak IN (3 berichten)", bundleID: "com.apple.mail"), "Postvak IN")
        XCTAssertEqual(Timeline.cleanTitle("Postvak IN (3 berichten)", bundleID: "com.apple.Safari"), "Postvak IN (3 berichten)")
    }

    func testKindAndStableColor() {
        XCTAssertEqual(Timeline.kind(app: "Safari", title: "Microsoft 365 admin center"), "Microsoft 365")
        XCTAssertEqual(Timeline.kind(app: "Chrome", title: "Google Admin – Gebruikers"), "Google Workspace")
        XCTAssertEqual(Timeline.kind(app: "Word", title: "Offerte"), "Word")
        XCTAssertEqual(Timeline.colorIndex(for: "Studio Licht", count: 6), Timeline.colorIndex(for: "studio licht", count: 6))
    }

    func testDayRoundTripsThroughJSON() throws {
        let day = TimelineDay(windows: [TimelineSpan(start: at(0), end: at(5), app: "Mail", title: "A", input: [at(0)...at(5)])],
                              clips: [TimelineClip(time: at(3), text: nil, concealed: true, app: "1Password")])
        XCTAssertEqual(try JSONDecoder().decode(TimelineDay.self, from: JSONEncoder().encode(day)), day)
    }

    func testWrittenShareSplitsAnEntryOverSessions() {
        // 2 u geschreven over 10:00–12:00; sessies 10:00–11:00 en 11:00–12:00 krijgen elk de helft.
        let entries = [(span: at(0)...at(7200), hours: 2.0)]
        XCTAssertEqual(Timeline.writtenShare(entries, from: at(0), to: at(3600)) ?? 0, 1.0, accuracy: 0.001)
        XCTAssertEqual(Timeline.writtenShare(entries, from: at(3600), to: at(9000)) ?? 0, 1.0, accuracy: 0.001)
        XCTAssertNil(Timeline.writtenShare(entries, from: at(7200), to: at(9000)))
        XCTAssertNil(Timeline.writtenShare(entries, from: at(7195), to: at(9000)))
    }

    func testSearchGroupsWindowsPerDayAndIgnoresCaseAndAccents() {
        let day = TimelineDay(windows: [
            TimelineSpan(start: at(0), end: at(60), app: "Safari", title: "Café Offerte – Voorbeeld"),
            TimelineSpan(start: at(120), end: at(180), app: "Mail", title: "Inbox"),
            TimelineSpan(start: at(300), end: at(400), app: "Safari", title: "Café Offerte – Voorbeeld"),
        ], clips: [TimelineClip(time: at(90), text: "offerte 12", app: "Word"),
                   TimelineClip(time: at(95), text: nil, concealed: true, app: "1Password")])
        let hits = Timeline.search("cafe OFFERTE", days: [(day: t0, record: day)])
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.count, 2)
        XCTAssertEqual(hits.first?.total, 160)
        XCTAssertEqual(Timeline.search("offerte", days: [(day: t0, record: day)]).map(\.kind), [.window, .clip])
        XCTAssertTrue(Timeline.search("  ", days: [(day: t0, record: day)]).isEmpty)
    }

    func testSearchWordWithMinusExcludes() {
        let words = Timeline.searchWords("offerte -Wifi")
        XCTAssertTrue(Timeline.matches("Offerte werkplekken", words: words))
        XCTAssertFalse(Timeline.matches("Offerte wifi gasten", words: words))
        XCTAssertFalse(Timeline.matches("Offerte WiFi", words: words))
        // Alleen uitsluiten vindt niets.
        XCTAssertFalse(Timeline.matches("Werkplekken", words: Timeline.searchWords("-wifi")))
    }
}
