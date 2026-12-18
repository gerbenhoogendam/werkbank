import AppKit
import Carbon
import Contacts
import WerkbankCore

/// Kaarten bijwerken of weghalen via Contacten zelf (AppleScript). Nodig sinds macOS 26: een app zonder het
/// notitierecht (`com.apple.developer.contacts.notes`, alleen op aanvraag bij Apple) mag een kaart die een notitie heeft
/// niet opslaan; het systeem geeft dan Core Data-fout 134092 ("permission denied", Apple DTS, FB23452026). Ook kaarten
/// uit een vCard-import hebben zo'n onzichtbare notitie. Contacten heeft dat recht wel, en de notitie blijft zo staan.
///
/// Alleen wat verschilt wordt aangeraakt: velden die gelijk blijven houden hun eigen label. De gegevens gaan als
/// parameters naar vaste handlers, nooit als tekst in het script (dus geen injectie vanuit mail).
nonisolated enum ContactsScript {
    /// De fout van Contacts bij een kaart met notitie.
    nonisolated static func isNoteRefusal(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == NSCocoaErrorDomain && error.code == 134092
    }

    /// Elk paar (zoals de kaart nu is, zoals hij moet worden) in één opdracht aan Contacten, met één keer bewaren.
    nonisolated static func update(_ pairs: [(old: CNContact, new: ABContact)]) throws {
        guard !pairs.isEmpty else { return }
        try run("bijwerkenAlle", [list(pairs.map { arguments($0.old, $0.new) })], count: pairs.count)
    }

    nonisolated static func remove(_ ids: [String]) throws {
        guard !ids.isEmpty else { return }
        try run("weghalenAlle", [list(ids.map(text))], count: ids.count)
    }

    private nonisolated static func list(_ items: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        for (index, item) in items.enumerated() { list.insert(item, at: index + 1) }
        return list
    }

    private nonisolated static func text(_ value: String) -> NSAppleEventDescriptor { NSAppleEventDescriptor(string: value) }

    /// De parameters van `bijwerken` voor één kaart: alleen wat verschilt.
    private nonisolated static func arguments(_ old: CNContact, _ new: ABContact) -> NSAppleEventDescriptor {
        func diff(_ was: [String], _ wanted: [(label: String, value: String)]) -> (remove: [String], add: [(String, String)]) {
            let keep = Set(wanted.map(\.value))
            let had = Set(was)
            return (was.filter { !keep.contains($0) }, wanted.filter { !had.contains($0.value) }.map { ($0.value, label($0.label)) })
        }
        let emails = diff(old.emailAddresses.map { $0.value as String }, new.emails.map { ($0.label, $0.value) })
        let phones = diff(old.phoneNumbers.map(\.value.stringValue), new.phones.map { ($0.label, $0.value) })
        let urls = diff(old.urlAddresses.map { $0.value as String }, new.urls.map { ($0.label, $0.value) })
        func key(_ street: String, _ zip: String, _ city: String, _ country: String) -> String {
            [street, zip, city, country].joined(separator: "|")
        }
        let oldAddresses = old.postalAddresses.map { key($0.value.street, $0.value.postalCode, $0.value.city, $0.value.country) }
        let newKeys = Set(new.addresses.map { key($0.street, $0.postalCode, $0.city, $0.country) })
        let removeAddresses = old.postalAddresses.filter {
            !newKeys.contains(key($0.value.street, $0.value.postalCode, $0.value.city, $0.value.country))
        }
        let addAddresses = new.addresses.filter { !Set(oldAddresses).contains(key($0.street, $0.postalCode, $0.city, $0.country)) }

        func pairs(_ items: [(String, String)]) -> NSAppleEventDescriptor { list(items.map { list([text($0.0), text($0.1)]) }) }
        func texts(_ items: [String]) -> NSAppleEventDescriptor { list(items.map(text)) }

        return list([
            text(new.id), text(new.givenName), text(new.familyName), text(new.organization), text(new.jobTitle),
            texts(emails.remove), pairs(emails.add),
            texts(phones.remove), pairs(phones.add),
            texts(urls.remove), pairs(urls.add),
            texts(removeAddresses.map(\.value.street)), texts(removeAddresses.map(\.value.city)),
            list(addAddresses.map { list([text($0.street), text($0.postalCode), text($0.city), text($0.country),
                                          text(label($0.label))]) }),
        ])
    }

    /// Het label zoals Contacten het in AppleScript kent ("work", "mobile"); uit de mail "werk" of "mobiel".
    private nonisolated static func label(_ raw: String) -> String {
        switch raw {
        case "", "werk": return "work"
        case "mobiel": return "mobile"
        default:
            // _$!<Work>!$_ → work, _$!<HomeFAX>!$_ → home fax
            guard raw.hasPrefix("_$!<"), raw.hasSuffix(">!$_") else { return raw }
            let inner = String(raw.dropFirst(4).dropLast(4))
            return inner.replacingOccurrences(of: "FAX", with: " fax").lowercased()
        }
    }

    private nonisolated static let source = """
        on bijwerken(pid, voornaam, achternaam, bedrijf, functie, mailWeg, mailBij, telWeg, telBij, webWeg, webBij, adresWegStraat, adresWegPlaats, adresBij)
            tell application id "com.apple.AddressBook"
                set p to person id pid
                if first name of p is not voornaam then set first name of p to voornaam
                if last name of p is not achternaam then set last name of p to achternaam
                if organization of p is not bedrijf then set organization of p to bedrijf
                if job title of p is not functie then set job title of p to functie
                repeat with v in mailWeg
                    delete (every email of p whose value is (contents of v))
                end repeat
                repeat with e in mailBij
                    make new email at end of emails of p with properties {value:item 1 of e, label:item 2 of e}
                end repeat
                repeat with v in telWeg
                    delete (every phone of p whose value is (contents of v))
                end repeat
                repeat with e in telBij
                    make new phone at end of phones of p with properties {value:item 1 of e, label:item 2 of e}
                end repeat
                repeat with v in webWeg
                    delete (every url of p whose value is (contents of v))
                end repeat
                repeat with e in webBij
                    make new url at end of urls of p with properties {value:item 1 of e, label:item 2 of e}
                end repeat
                repeat with i from 1 to count of adresWegStraat
                    delete (every address of p whose street is (item i of adresWegStraat) and city is (item i of adresWegPlaats))
                end repeat
                repeat with a in adresBij
                    make new address at end of addresses of p with properties {street:item 1 of a, zip:item 2 of a, city:item 3 of a, country:item 4 of a, label:item 5 of a}
                end repeat
            end tell
        end bijwerken

        -- Geeft het aantal kaarten dat niet lukte; de rest wordt wel bewaard.
        on bijwerkenAlle(lijst)
            set mislukt to 0
            repeat with k in lijst
                set a to contents of k
                try
                    bijwerken(item 1 of a, item 2 of a, item 3 of a, item 4 of a, item 5 of a, item 6 of a, item 7 of a, item 8 of a, item 9 of a, item 10 of a, item 11 of a, item 12 of a, item 13 of a, item 14 of a)
                on error
                    set mislukt to mislukt + 1
                end try
            end repeat
            tell application id "com.apple.AddressBook" to save
            return mislukt
        end bijwerkenAlle

        on weghalenAlle(ids)
            set mislukt to 0
            tell application id "com.apple.AddressBook"
                repeat with pid in ids
                    try
                        delete person id (contents of pid)
                    on error
                        set mislukt to mislukt + 1
                    end try
                end repeat
                save
            end tell
            return mislukt
        end weghalenAlle
        """

    /// Alle AppleScript van de app (ook de beller in de tijdlijn): één tegelijk, buiten de hoofdthread.
    nonisolated static let queue = DispatchQueue(label: "ContactsScript", qos: .userInitiated)

    private nonisolated static func run(_ handler: String, _ arguments: [NSAppleEventDescriptor], count: Int) throws {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent),
                                           targetDescriptor: .currentProcess(), returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: handler), forKeyword: AEKeyword(keyASSubroutineName))
        let list = NSAppleEventDescriptor.list()
        for (index, argument) in arguments.enumerated() { list.insert(argument, at: index + 1) }
        event.setParam(list, forKeyword: keyDirectObject)
        // Buiten de hoofdthread (een grote reeks zette het scherm seconden stil), één tegelijk: elke uitvoering maakt
        // een eigen NSAppleScript, en die zijn niet geschikt om tegelijk te draaien.
        let message: String? = queue.sync { execute(event, count: count) }
        if let message { throw ScriptError(message: message) }
    }

    /// nil: gelukt; anders de foutmelding.
    private nonisolated static func execute(_ event: NSAppleEventDescriptor, count: Int) -> String? {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return "Script niet te maken" }
        let result = script.executeAppleEvent(event, error: &error)
        if let error { return error[NSAppleScript.errorMessage] as? String ?? "Contacten gaf een fout" }
        let failed = Int(result.int32Value)
        return failed > 0 ? "\(failed) van \(count) kaarten lukten niet via Contacten" : nil
    }

    nonisolated struct ScriptError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
