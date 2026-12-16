import XCTest
@testable import WerkbankCore

final class ContactImportTests: XCTestCase {
    func testVoIPTableReadsBack() {
        let csv = VoIPExport.header + "\nJV;Jan;van den;Top;Voorbeeld BV;jan@voorbeeld.nl;;0612345678;1;;;;;;;;;;;;;;;;;;;\n"
        let contacts = ContactImport.contacts(table: ContactImport.table(csv: csv))
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(contacts[0].givenName, "Jan")
        XCTAssertEqual(contacts[0].familyName, "van den Top")
        XCTAssertEqual(contacts[0].organization, "Voorbeeld BV")
        XCTAssertEqual(contacts[0].emails.map(\.value), ["jan@voorbeeld.nl"])
        XCTAssertEqual(contacts[0].phones, [.init(label: "mobiel", value: "0612345678")])
    }

    func testVoIPCompanyRowIsNoPerson() {
        let csv = VoIPExport.header + "\n;Voorbeeld BV;;Voorbeeld BV;Voorbeeld BV;;;;;;0201234567;;;;;;;;;;;;;;;;;\n"
        let contact = ContactImport.contacts(table: ContactImport.table(csv: csv))[0]
        XCTAssertEqual(contact.fullName, "")
        XCTAssertEqual(contact.displayName, "Voorbeeld BV")
        XCTAssertEqual(contact.phones, [.init(label: "werk", value: "0201234567")])
    }

    func testQuotedCommaCSVAndEnglishHeaders() {
        let csv = "First Name,Last Name,Company,E-mail Address,Business Phone\r\n\"Piet\",\"Vos\",\"Vos, Zn\",piet@voorbeeld.nl,\"020 123 4567\"\r\n"
        let contact = ContactImport.contacts(table: ContactImport.table(csv: csv))[0]
        XCTAssertEqual(contact.organization, "Vos, Zn")
        XCTAssertEqual(contact.phones, [.init(label: "werk", value: "020 123 4567")])
    }

    func testTextBlocks() {
        let text = "Met vriendelijke groet,\n\nKees Bakker\nVoorbeeld Media\nT 020 765 4321\nkees@voorbeeld.nl\n\nLosse zin zonder gegevens"
        let contacts = ContactImport.contacts(text: text)
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(contacts[0].emails.first?.value, "kees@voorbeeld.nl")
    }

    /// Regel 10: wat al in het huidige VoIP-adresboek staat (gelezen uit zijn eigen export) komt er niet opnieuw in.
    func testVoIPSkipsCurrentBook() {
        let book = VoIPExport.header + "\nJV;Jan;van den;Top;Voorbeeld BV;;;06 1234 5678;;;;;;;;;;;;;;;;;;;;\n"
            + ";Voorbeeld BV;;Voorbeeld BV;Voorbeeld BV;;;;;;+31 20 123 4567;;;;;;;;;;;;;;;;;\n"
        let existing = Set(ContactImport.contacts(table: ContactImport.table(csv: book)).flatMap(VoIPExport.numbers(of:)))
        XCTAssertEqual(existing, ["0612345678", "0201234567"])
        let result = VoIPExport.make([
            ABContact(givenName: "Jan", familyName: "Top", organization: "Voorbeeld BV",
                      phones: [.init(value: "0612345678"), .init(value: "020 123 4567")]),
            ABContact(givenName: "Els", familyName: "Vos", phones: [.init(value: "0687654321")]),
        ], existing: existing)
        XCTAssertEqual(result.people, 1)
        XCTAssertEqual(result.companies, 0)
        XCTAssertEqual(result.reasons, [VoIPExport.knownReason: 1])
        XCTAssertTrue(result.csv.contains(";Els;;Vos;"))
    }

    func testContactIndex() {
        XCTAssertEqual(ContactIndex.letter(for: "Élise"), "E")
        XCTAssertEqual(ContactIndex.letter(for: "van Dijk"), "V")
        XCTAssertEqual(ContactIndex.letter(for: "3M Nederland"), "0")
        XCTAssertEqual(ContactIndex.letter(for: "'t Hof"), "#")
        XCTAssertEqual(ContactIndex.letter(for: ""), "#")
        XCTAssertLessThan(ContactIndex.rank(of: "Zwart"), ContactIndex.rank(of: "1Password"))
    }

    func testVoIPRules() {
        let contacts = [
            ABContact(givenName: "Jan", familyName: "van den Top", organization: "Voorbeeld BV",
                      emails: [.init(value: "jan@voorbeeld")],
                      phones: [.init(value: "+31 (0)6 1234 5678"), .init(value: "020-1234567")]),
            ABContact(givenName: "Els", familyName: "Vos", organization: "Voorbeeld BV",
                      phones: [.init(value: "020 123 4567")]),
            ABContact(givenName: "Nora", organization: "Voorbeeld Ltd", phones: [.init(value: "0044 20 7946 0000")]),
            ABContact(givenName: "Bo", familyName: "Ek"),
        ]
        let result = VoIPExport.make(contacts)
        let rows = result.csv.split(separator: "\n").map { $0.components(separatedBy: ";") }
        XCTAssertTrue(rows.allSatisfy { $0.count == 28 })
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[1][1], "Jan")
        XCTAssertEqual(rows[1][3], "Top")
        XCTAssertEqual(rows[1][5], "")
        XCTAssertEqual(rows[1][7], "0612345678")
        XCTAssertEqual(rows[2][1], "Voorbeeld BV")
        XCTAssertEqual(rows[2][10], "0201234567")
        XCTAssertEqual(result.people, 1)
        XCTAssertEqual(result.companies, 1)
        XCTAssertEqual(result.reasons, ["Nummer staat al in het adresboek": 1, "Ongeldig of buitenlands nummer": 1,
                                        "Geen telefoonnummer": 1])
        XCTAssertFalse(result.csv.hasPrefix("\u{FEFF}"))
    }

    func testUnzipStored() {
        // Een zip met één opgeslagen bestand "a.txt" met "hoi".
        var zip = Data()
        func u16(_ v: Int) { zip.append(contentsOf: [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF)]) }
        func u32(_ v: Int) { u16(v & 0xFFFF); u16(v >> 16 & 0xFFFF) }
        let name = Array("a.txt".utf8), body = Array("hoi".utf8)
        u32(0x0403_4B50); u16(10); u16(0); u16(0); u16(0); u16(0); u32(0); u32(3); u32(3); u16(name.count); u16(0)
        zip.append(contentsOf: name); zip.append(contentsOf: body)
        let central = zip.count
        u32(0x0201_4B50); u16(20); u16(10); u16(0); u16(0); u16(0); u16(0); u32(0); u32(3); u32(3)
        u16(name.count); u16(0); u16(0); u16(0); u16(0); u32(0); u32(0)
        zip.append(contentsOf: name)
        let size = zip.count - central
        u32(0x0605_4B50); u16(0); u16(0); u16(1); u16(1); u32(size); u32(central); u16(0)
        XCTAssertEqual(XLSXReader.unzip(zip)["a.txt"], Data(body))
    }

    func testFieldEdits() {
        let address = ABContact.Address(label: "werk", street: "Tuinpad 1", postalCode: "1234 AB", city: "Hasselt", country: "België")
        XCTAssertEqual(ABContact.Address.parse(address.oneLine, label: "werk"), address)
        XCTAssertEqual(ABContact.Address.parse("Amsterdam Area, Netherlands").city, "Netherlands")
        let contact = ABContact(container: "a", givenName: "Jan", organization: "Vos BV",
                                emails: [.init(label: "werk", value: "jan@voorbeeld.nl"), .init(value: "oud@voorbeeld.nl")],
                                phones: [.init(label: "mobiel", value: "06 12 34 56 78")], addresses: [address])
        let edits: [ABFieldEdit.Key: String] = [
            ABFieldEdit.Key(.email, "oud@voorbeeld.nl"): "",
            ABFieldEdit.Key(.phone, "0612345678"): " 06 99 ",
            ABFieldEdit.Key(.organization, "Vos BV"): "Vos Hoveniers",
            ABFieldEdit.Key(.address, address.oneLine): "Dorpsstraat 2, 4321 CD Zonhoven",
        ]
        let result = ABFieldEdit.apply(edits, to: contact)
        XCTAssertEqual(result.emails.map(\.value), ["jan@voorbeeld.nl"])
        XCTAssertEqual(result.phones, [.init(label: "mobiel", value: "06 99")])
        XCTAssertEqual(result.organization, "Vos Hoveniers")
        XCTAssertEqual(result.addresses, [.init(label: "werk", street: "Dorpsstraat 2", postalCode: "4321 CD", city: "Zonhoven")])
        XCTAssertEqual(ABFieldEdit.apply([:], to: contact), contact)
    }
}

final class ContactImportScreenshotTests: XCTestCase {
    private func cell(_ x: Double, _ text: String, width: Double = 0.05) -> ContactImport.Cell {
        .init(minX: x, maxX: x + width, text: text)
    }

    /// Een schermafbeelding van een tabel: tabbladen en een kopje boven de kop, lege cellen, rechts uitgelijnde namen.
    func testScreenshotTableKeepsColumns() {
        let rows: [[ContactImport.Cell]] = [
            [cell(0.30, "Agenda"), cell(0.45, "Taken")],
            [cell(0.01, "CP")],
            [cell(0.01, "1e"), cell(0.05, "Titel"), cell(0.18, "Voorletters"), cell(0.26, "Roepnaam"),
             cell(0.31, "Tussenvoegsel"), cell(0.38, "Achternaam"), cell(0.56, "Telefoonnr."), cell(0.66, "E-mail"),
             cell(0.85, "Relatiegroep")],
            [cell(0.044, "Dhr.", width: 0.02), cell(0.27, "Jan", width: 0.03), cell(0.38, "Smit"),
             cell(0.56, "06-123 45 678"), cell(0.66, "jan@voorbeeld.nl", width: 0.1), cell(0.85, "Directie")],
            [cell(0.044, "Mevr.", width: 0.02), cell(0.27, "Mila", width: 0.03), cell(0.56, "06-234 56 789"),
             cell(0.66, "mila@voorbeeld.nl", width: 0.1)],
            [cell(0.27, "Robin", width: 0.03), cell(0.335, "van", width: 0.015), cell(0.38, "Dijk"),
             cell(0.66, "robin@voorbeeld.nl", width: 0.1)],
        ]
        guard let table = ContactImport.aligned(rows) else { return XCTFail("geen kop gevonden") }
        let text = table.map { $0.joined(separator: "\t") }.joined(separator: "\n")
        let contacts = ContactImport.contacts(text: "Agenda\tTaken\nCP\n" + text)
        XCTAssertEqual(contacts.count, 3)
        XCTAssertEqual(contacts[0].givenName, "Jan")
        XCTAssertEqual(contacts[0].familyName, "Smit")
        XCTAssertEqual(contacts[0].jobTitle, "Directie")
        XCTAssertEqual(contacts[0].organization, "")
        XCTAssertEqual(contacts[0].phones.map(\.value), ["06-123 45 678"])
        XCTAssertEqual(contacts[1].givenName, "Mila")
        XCTAssertEqual(contacts[1].familyName, "")
        XCTAssertEqual(contacts[1].emails.map(\.value), ["mila@voorbeeld.nl"])
        XCTAssertEqual(contacts[2].familyName, "van Dijk")
        XCTAssertTrue(contacts[2].phones.isEmpty)
    }

    func testPrivateRelationGroupIsHomeNumber() {
        let contacts = ContactImport.contacts(text: "Roepnaam\tAchternaam\tTelefoonnr.\tRelatiegroep\nJan\tSmit\t030-123 45 67\tPRIVE")
        XCTAssertEqual(contacts.first?.jobTitle, "")
        XCTAssertEqual(contacts.first?.phones.map(\.label), ["thuis"])
    }
}
