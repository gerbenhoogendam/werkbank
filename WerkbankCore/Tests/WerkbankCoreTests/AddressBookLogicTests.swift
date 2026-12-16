import Foundation
import Testing
@testable import WerkbankCore

struct AddressBookLogicTests {
    typealias L = ABContact.Labeled

    @Test func phoneKeyIgnoresCountryCode() {
        #expect(ABMatch.phoneKey("+31 6 12 34 56 78") == "0612345678")
        #expect(ABMatch.phoneKey("0031612345678") == "0612345678")
        #expect(ABMatch.phoneKey("+31 (0)6 1234 5678") == "0612345678")
        #expect(ABMatch.phoneKey("06-12345678") == "0612345678")
    }

    @Test func samePersonBySharedEmailPhoneOrName() {
        let a = ABContact(givenName: "Jan", familyName: "Vos", organization: "Hoveniers Vos",
                          emails: [L(value: "Jan@Voorbeeld.nl")])
        #expect(ABMatch.samePerson(a, ABContact(emails: [L(value: "jan@voorbeeld.nl")])))
        #expect(ABMatch.samePerson(ABContact(phones: [L(value: "+31 6 12345678")]),
                                   ABContact(phones: [L(value: "0612345678")])))
        #expect(ABMatch.samePerson(a, ABContact(givenName: "Jan", familyName: "Vos")))
        #expect(!ABMatch.samePerson(a, ABContact(givenName: "Jan", familyName: "Vos", organization: "Bakkerij Zon")))
        // Alleen een voornaam is te weinig.
        #expect(!ABMatch.samePerson(ABContact(givenName: "Jan"), ABContact(givenName: "Jan")))
    }

    @Test func groupsFindDuplicatesOnce() {
        let contacts = [
            ABContact(id: "1", givenName: "Lotte", familyName: "de Vries", emails: [L(value: "lotte@voorbeeld.nl")]),
            ABContact(id: "2", givenName: "Robin", familyName: "Smit"),
            ABContact(id: "3", emails: [L(value: "LOTTE@voorbeeld.nl")], phones: [L(value: "0612345678")]),
            ABContact(id: "4", phones: [L(value: "+31 6 12 34 56 78")]),
        ]
        let groups = ABMatch.groups(contacts).map { $0.map(\.id) }
        #expect(groups == [["1", "3", "4"], ["2"]])
    }

    @Test func mergeKeepsEverythingAndPutsDoubtInNote() {
        let base = ABContact(givenName: "Lotte", familyName: "de Vries", jobTitle: "Eigenaar",
                             emails: [L(value: "lotte@voorbeeld.nl")], phones: [L(value: "06 12345678")],
                             note: "Klant sinds 2019")
        let other = ABContact(givenName: "Lotte", familyName: "de Vries", organization: "Bakkerij Zon",
                              jobTitle: "Bedrijfsleider",
                              emails: [L(value: "LOTTE@voorbeeld.nl"), L(value: "info@voorbeeld.nl")],
                              phones: [L(value: "+31612345678"), L(value: "010 1234567")],
                              urls: [L(value: "ms-outlook://people/AAMk?accountKey=x"), L(value: "https://voorbeeld.nl")])
        let merged = ABMerge.merge(base, with: other)
        #expect(merged.organization == "Bakkerij Zon")
        #expect(merged.jobTitle == "Eigenaar")
        #expect(merged.emails.map(\.value) == ["lotte@voorbeeld.nl", "info@voorbeeld.nl"])
        #expect(merged.phones.count == 2)
        #expect(merged.urls.map(\.value) == ["https://voorbeeld.nl"])
        #expect(merged.note == "Klant sinds 2019\nFunctie: Bedrijfsleider")
        // Nog eens samenvoegen voegt niets toe.
        #expect(ABMerge.merge(merged, with: other) == merged)
    }

    @Test func outlookLinksGoFromUrlsAndNote() {
        let contact = ABContact(urls: [L(value: "ms-outlook://people/AAMk=?accountKey=fc3")],
                                note: "Belt liever\nms-outlook://people/AAMk=?accountKey=fc3")
        let (clean, removed) = ABOutlook.stripped(contact)
        #expect(removed == 2)
        #expect(clean.urls.isEmpty)
        #expect(clean.note == "Belt liever")
        #expect(ABOutlook.stripped(clean).removed == 0)
    }

    @Test func syncFillsBothSidesWithoutDuplicates() {
        let left = [
            ABContact(id: "a", container: "L", givenName: "Jan", familyName: "Vos", jobTitle: "Eigenaar",
                      emails: [L(value: "jan@voorbeeld.nl")]),
            ABContact(id: "b", container: "L", givenName: "Mila", familyName: "Stam"),
            ABContact(id: "b2", container: "L", givenName: "Mila", familyName: "Stam", phones: [L(value: "0612345678")]),
        ]
        let right = [
            ABContact(id: "c", container: "R", givenName: "Jan", familyName: "Vos", jobTitle: "Hovenier",
                      emails: [L(value: "jan@voorbeeld.nl")], phones: [L(value: "0475445566")]),
            ABContact(id: "d", container: "R", givenName: "Eva", familyName: "Kok"),
        ]
        let plan = ABSyncPlan.make(left: left, right: right, leftContainer: "L", rightContainer: "R")
        #expect(plan.left.create.map(\.fullName) == ["Eva Kok"])
        #expect(plan.right.create.map(\.fullName) == ["Mila Stam"])
        #expect(plan.right.create.first?.phones.count == 1)
        #expect(plan.left.remove.map(\.id) == ["b2"])
        #expect(plan.left.update.map(\.id).sorted() == ["a", "b"])
        #expect(plan.right.update.map(\.id) == ["c"])
        #expect(plan.left.update.first { $0.id == "a" }?.note == "Functie: Hovenier")
        #expect(plan.doubts.map(\.name) == ["Jan Vos"])
        // Zonder notitie blijft Jan Vos aan beide kanten zoals hij is; de rest gaat door.
        let safe = ABSyncPlan.make(left: left, right: right, leftContainer: "L", rightContainer: "R", notesWritable: false)
        #expect(safe.skipped == 1)
        #expect(!safe.left.update.contains { $0.id == "a" } && safe.right.update.isEmpty)
        #expect(safe.left.create.map(\.fullName) == ["Eva Kok"])
        // Na het uitvoeren is er niets meer te doen.
        let newLeft = [plan.left.update.first { $0.id == "a" }!, plan.left.update.first { $0.id == "b" }!]
            + plan.left.create
        let newRight = [plan.right.update.first!] + [right[1]] + plan.right.create
        let again = ABSyncPlan.make(left: newLeft, right: newRight.map { var c = $0; c.container = "R"; return c },
                                    leftContainer: "L", rightContainer: "R")
        #expect(again.left.create.isEmpty && again.right.create.isEmpty && again.left.remove.isEmpty)
    }

    @Test func suggestionsFromSentMail() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day = 86_400.0
        let records = [
            MailActivityRecord(id: "1", date: now - 2 * day, addresses: ["ik@voorbeeld.nl", "mila@voorbeeld.nl"], isSent: true),
            MailActivityRecord(id: "2", date: now - 5 * day, addresses: ["ik@voorbeeld.nl", "mila@voorbeeld.nl", "jan@voorbeeld.nl"], isSent: true),
            MailActivityRecord(id: "3", date: now - 40 * day, addresses: ["ik@voorbeeld.nl", "eva@voorbeeld.nl"], isSent: true),
            MailActivityRecord(id: "4", date: now - 1 * day, addresses: ["noreply@voorbeeld.nl", "ik@voorbeeld.nl"], isSent: false),
            MailActivityRecord(id: "5", date: now - 1 * day, addresses: ["ik@voorbeeld.nl", "no-reply@voorbeeld.nl"], isSent: true),
        ]
        let result = ABSuggestions.build(records: records, names: ["mila@voorbeeld.nl": "Mila Stam"],
                                         own: ["ik@voorbeeld.nl"], known: ["jan@voorbeeld.nl"], days: 30, now: now)
        #expect(result.map(\.address) == ["mila@voorbeeld.nl"])
        #expect(result.first?.name == "Mila Stam")
        #expect(result.first?.sent == 2)
        let wider = ABSuggestions.build(records: records, names: [:], own: ["ik@voorbeeld.nl"], known: [], days: 60, now: now)
        #expect(wider.map(\.address) == ["mila@voorbeeld.nl", "jan@voorbeeld.nl", "eva@voorbeeld.nl"])
    }

    @Test func splitsCompanyFromDisplayName() {
        #expect(ABSuggestions.splitDisplayName("Jan Vos | Hoveniers Vos") == ("Jan Vos", "Hoveniers Vos"))
        #expect(ABSuggestions.splitDisplayName("Lotte de Vries") == ("Lotte de Vries", ""))
    }

    @Test func indexMatchesLikeLinearSearch() {
        let jan = ABContact(givenName: "Jan", familyName: "Vos", organization: "Hoveniers Vos")
        let lotte = ABContact(givenName: "Lotte", familyName: "de Vries", emails: [.init(value: "lotte@voorbeeld.nl")])
        let robin = ABContact(givenName: "Robin", phones: [.init(value: "06 55 44 33 22")])
        let index = ABIndex([jan, lotte, robin])
        #expect(index.match(ABContact(emails: [.init(value: "LOTTE@voorbeeld.nl ")]))?.id == lotte.id)
        #expect(index.match(ABContact(phones: [.init(value: "+31 6 55443322")]))?.id == robin.id)
        #expect(index.match(ABContact(givenName: "Jan", familyName: "Vos"))?.id == jan.id)
        #expect(index.match(ABContact(givenName: "Jan", familyName: "Vos", organization: "Bakkerij Zon")) == nil)
        #expect(index.match(ABContact(givenName: "Eva", familyName: "Kok")) == nil)
    }

    @Test func updatePlanMergesDuplicatesPerBook() {
        let a = ABContact(container: "icloud", givenName: "Jan", familyName: "Vos", emails: [L(value: "jan@voorbeeld.nl")])
        let b = ABContact(container: "icloud", givenName: "Jan", familyName: "Vos", phones: [L(value: "0612345678")])
        let c = ABContact(container: "google", givenName: "Jan", familyName: "Vos", emails: [L(value: "jan@voorbeeld.nl")])
        let card = ABContact(givenName: "Jan", familyName: "Vos", jobTitle: "Hovenier", emails: [L(value: "jan@voorbeeld.nl")])
        #expect(ABIndex([a, b, c]).all(card).map(\.id) == [a.id, b.id, c.id])
        let plan = ABUpdatePlan.make(card: card, existing: [a, b, c], selected: [a.id, b.id])
        #expect(plan.remove.map(\.id) == [b.id])
        #expect(plan.update.count == 1)
        #expect(plan.update[0].id == a.id)
        #expect(plan.update[0].phones.map(\.value) == ["0612345678"])
        #expect(plan.update[0].jobTitle == "Hovenier")
        #expect(plan.update[0].emails.count == 1)
    }

    @Test func updatePlanKeepsDoubtWithoutNotes() {
        let a = ABContact(container: "icloud", givenName: "Jan", familyName: "Vos", jobTitle: "Eigenaar")
        let b = ABContact(container: "icloud", givenName: "Jan", familyName: "Vos", jobTitle: "Hovenier")
        let plan = ABUpdatePlan.make(card: ABContact(givenName: "Jan", familyName: "Vos"), existing: [a, b],
                                     selected: [a.id, b.id], notesWritable: false)
        #expect(plan.remove.isEmpty)
        #expect(plan.update.map(\.jobTitle) == ["Eigenaar", "Hovenier"])
    }
}
