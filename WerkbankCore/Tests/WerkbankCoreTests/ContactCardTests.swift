import XCTest
@testable import WerkbankCore

final class ContactCardTests: XCTestCase {
    func testNameAndAddressFromHeader() {
        let card = ContactCard.fromHeader("Jan van der Berg <Jan@Voorbeeld.nl>")
        XCTAssertEqual(card.givenName, "Jan")
        XCTAssertEqual(card.familyName, "van der Berg")
        XCTAssertEqual(card.email, "jan@voorbeeld.nl")
    }

    func testCommaNameAndBareAddress() {
        XCTAssertEqual(ContactCard.splitName("Berg, Jan").given, "Jan")
        XCTAssertEqual(ContactCard.splitName("Berg, Jan").family, "Berg")
        XCTAssertEqual(ContactCard.splitName("Marieke").given, "Marieke")
        XCTAssertEqual(ContactCard.splitName("Marieke").family, "")
        let bare = ContactCard.fromHeader("info@voorbeeld.nl")
        XCTAssertEqual(bare.email, "info@voorbeeld.nl")
        XCTAssertEqual(bare.displayName, "")
    }

    func testSignatureTextLeavesOutQuotedHistory() {
        let html = """
        <div>Hoi, zie bijlage.<br><br>Met vriendelijke groet,<br>Jan van der Berg<br>Voorbeeld BV<br>06 12345678</div>
        <div class="gmail_quote">Op ma schreef iemand:<blockquote>Oude mail met 020 7654321</blockquote></div>
        """
        let text = ContactCard.signatureText(html: html, subject: "Re: offerte")
        XCTAssertTrue(text.contains("06 12345678"))
        XCTAssertFalse(text.contains("020 7654321"))
    }
}

final class ContactSignatureTests: XCTestCase {
    func testQuotedSignatureOfSomeoneElseDoesNotCount() {
        let text = """
        Prima, dank je!

        Op 12 dec. 2026 om 10:00 schreef Gerrit Voorbeeld <gerrit@eigen-voorbeeld.nl>:
        Met vriendelijke groet,
        Gerrit Voorbeeld
        Business Consultant
        020 1234567
        """
        let card = ContactCard.from(header: "Ilona Test <ilona@klant-voorbeeld.nl>", signature: text)
        XCTAssertEqual(card.jobTitle, "")
        XCTAssertEqual(card.workPhone, "")
    }

    func testOwnDomainSignatureDoesNotCount() {
        let text = "Groet,\nGerrit Voorbeeld\nBusiness Consultant\nwww.eigen-voorbeeld.nl\n020 1234567"
        let card = ContactCard.from(header: "Ilona Test <ilona@klant-voorbeeld.nl>", signature: text,
                                    ownDomains: ["eigen-voorbeeld.nl", "gmail.com"])
        XCTAssertEqual(card.jobTitle, "")
        // Een collega met het eigen domein houdt zijn handtekening.
        let colleague = ContactCard.from(header: "Gerrit Voorbeeld <gerrit@eigen-voorbeeld.nl>", signature: text,
                                         ownDomains: ["eigen-voorbeeld.nl"])
        XCTAssertEqual(colleague.jobTitle, "Business Consultant")
    }

    func testSignatureWithLabels() {
        let text = """
        Hoi, de offerte is akkoord.

        Met vriendelijke groet,

        Jan van der Berg
        Projectleider
        Voorbeeld Media B.V.
        Voorbeeldstraat 12a
        1234 AB AMSTERDAM
        Nederland
        T: +31 (0)20 123 45 67
        M: 06-12345678
        www.voorbeeld.nl
        KvK 12345678
        """
        let card = ContactCard.from(header: "jan@voorbeeld.nl", signature: text)
        XCTAssertEqual(card.givenName, "Jan")
        XCTAssertEqual(card.familyName, "van der Berg")
        XCTAssertEqual(card.email, "jan@voorbeeld.nl")
        XCTAssertEqual(card.jobTitle, "Projectleider")
        XCTAssertEqual(card.organization, "Voorbeeld Media B.V.")
        XCTAssertEqual(card.street, "Voorbeeldstraat 12a")
        XCTAssertEqual(card.postalCode, "1234 AB")
        XCTAssertEqual(card.city, "Amsterdam")
        XCTAssertEqual(card.country, "Nederland")
        XCTAssertEqual(card.workPhone, "+31 (0)20 123 45 67")
        XCTAssertEqual(card.mobilePhone, "06-12345678")
        XCTAssertEqual(card.website, "www.voorbeeld.nl")
    }

    func testOneLineSignatureAndHeaderNameWins() {
        let text = """
        Tot dinsdag!

        Groet,
        Marieke
        Studio Voorbeeld | Dorpsweg 3, 9876 ZX Ergens | 0612345678 | 050 7654321 | https://studio-voorbeeld.nl
        """
        let card = ContactCard.from(header: "Marieke de Vries <marieke@studio-voorbeeld.nl>", signature: text)
        XCTAssertEqual(card.givenName, "Marieke")
        XCTAssertEqual(card.familyName, "de Vries")
        XCTAssertEqual(card.organization, "Studio Voorbeeld")
        XCTAssertEqual(card.street, "Dorpsweg 3")
        XCTAssertEqual(card.postalCode, "9876 ZX")
        XCTAssertEqual(card.city, "Ergens")
        XCTAssertEqual(card.mobilePhone, "0612345678")
        XCTAssertEqual(card.workPhone, "050 7654321")
        XCTAssertEqual(card.website, "https://studio-voorbeeld.nl")
    }

    func testNoSignOffOnlyPatterns() {
        let text = "Kun je even bellen? We spraken af om 14:00 uur.\nPiet Pietersen\n06 98765432"
        let card = ContactCard.from(header: "Piet Pietersen <piet@gmail.com>", signature: text)
        XCTAssertEqual(card.mobilePhone, "06 98765432")
        XCTAssertEqual(card.organization, "")
        XCTAssertEqual(card.website, "")
    }

    func testWebsiteFromAddress() {
        XCTAssertEqual(ContactCard.website(fromAddress: "Jan@Voorbeeld.nl"), "www.voorbeeld.nl")
        XCTAssertEqual(ContactCard.website(fromAddress: "jan@gmail.com"), "")
        XCTAssertEqual(ContactCard.website(fromAddress: "it@helpdesk.voorbeeld.nl"), "www.voorbeeld.nl")
        XCTAssertEqual(ContactCard.website(fromAddress: "geen-adres"), "")
        let card = ContactCard.from(header: "Jan Vos <jan@voorbeeld.nl>", signature: "Groet,\nJan Vos\n026 3644444")
        XCTAssertEqual(card.website, "www.voorbeeld.nl")
        XCTAssertEqual(card.workPhone, "026 3644444")
        // Zoals in een echte mail: lege regels tussen de groet en de naam, website en vast nummer eronder.
        let html = "<p>Zou je dit kunnen aanpassen?</p><p>Dank je!</p><p>Met vriendelijke groet,</p><p><br></p><p><br></p>"
            + "<p>Kees de Wit<br><a href=\"http://www.dewitbouw.nl\">www.dewitbouw.nl</a><br>026 1234567</p>"
        let signed = ContactCard.from(header: "Kees de Wit <kees@dewitbouw.nl>",
                                      signature: ContactCard.signatureText(html: html, subject: "WAN-adres"))
        XCTAssertEqual(signed.workPhone + signed.mobilePhone, "026 1234567")
        XCTAssertEqual(signed.website, "www.dewitbouw.nl")
        // Een website in de handtekening gaat voor.
        XCTAssertEqual(ContactCard.from(header: "jan@voorbeeld.nl", signature: "Groet,\nJan\nwww.ander.nl").website,
                       "www.ander.nl")
    }

    func testNameFromAddress() {
        XCTAssertEqual(ContactCard.nameFromAddress("jan.van.der.berg@voorbeeld.nl").familyName, "van der Berg")
        XCTAssertEqual(ContactCard.nameFromAddress("jan.van.der.berg@voorbeeld.nl").givenName, "Jan")
        XCTAssertTrue(ContactCard.nameFromAddress("info@voorbeeld.nl").isEmpty)
        XCTAssertTrue(ContactCard.nameFromAddress("no-reply@voorbeeld.nl").isEmpty)
        XCTAssertTrue(ContactCard.nameFromAddress("jjansen@voorbeeld.nl").isEmpty)
    }

    func testAdditionsFillOnlyEmptyFields() {
        let found = ContactCard(givenName: "Jan", familyName: "van der Berg", organization: "Voorbeeld BV",
                                jobTitle: "Eigenaar", email: "jan@voorbeeld.nl", workPhone: "020 1234567",
                                mobilePhone: "06 12345678", website: "voorbeeld.nl", street: "Voorbeeldstraat 1",
                                postalCode: "1234 AB", city: "Amsterdam")
        let existing = ContactCard(givenName: "Jan", familyName: "van der Berg", organization: "Ander Bedrijf",
                                   email: "jan@voorbeeld.nl", workPhone: "+31 20 123 4567", city: "Utrecht")
        let new = found.additions(to: existing)
        XCTAssertEqual(new, ContactCard(jobTitle: "Eigenaar", mobilePhone: "06 12345678", website: "voorbeeld.nl"))
    }

    func testAdditionsKnownPhoneUnderOtherLabelAndComplete() {
        let found = ContactCard(givenName: "Jan", email: "jan@voorbeeld.nl", mobilePhone: "06 12345678")
        let existing = ContactCard(givenName: "Jan van der Berg", email: "jan@voorbeeld.nl")
        XCTAssertTrue(found.additions(to: existing, knownPhones: ["+31 6 1234 5678"]).isEmpty)
        // Volledige naam stond al in de voornaam: geen achternaam erbij.
        let withFamily = ContactCard(givenName: "Jan", familyName: "van der Berg")
        XCTAssertTrue(withFamily.additions(to: existing).isEmpty)
    }
}
