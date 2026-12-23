import Foundation
import SwiftData
import SwiftUI
import WerkbankCore

/// Testmodus: start de app met het argument `-memoryStore` (simulator, of Xcode › Scheme › Arguments). Dan komt de app
/// nergens aan echte gegevens:
/// - de database staat alleen in het geheugen (geen iCloud), met verzonnen kaarten, uren en klanten;
/// - de agenda is een verzonnen agenda in het geheugen (geen EventKit);
/// - op de iPhone is Gmail een verzonnen Gmail met vier mailboxen (`TestGmail`): niets gaat over het netwerk, ook
///   archiveren, versturen en verplaatsen niet;
/// - voorkeuren worden niet met iCloud Drive uitgewisseld.
/// Alle namen, adressen en bedrijven zijn verzonnen (voorbeeld.nl).
enum TestMode {
    static let argument = "-memoryStore"
    static let isOn = ProcessInfo.processInfo.arguments.contains(argument)
}

// MARK: - Database

enum TestData {
    /// De database in het geheugen, gevuld met verzonnen kaarten, klanten en uren.
    static func container(schema: Schema) -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        do {
            let container = try ModelContainer(for: schema, configurations: configuration)
            seed(ModelContext(container))
            return container
        } catch {
            fatalError("Testmodus: kan de database in het geheugen niet maken: \(error)")
        }
    }

    private static func seed(_ context: ModelContext) {
        for (name, domain) in clients {
            context.insert(Client(name: name, domains: [domain]))
        }

        let cards: [(String, String?, String)] = [
            ("Kassa Bakkerij Zon vervangen", "Bakkerij Zon", "todo"),
            ("Offerte werkplekken versturen", "Robin de Wit", "todo"),
            ("Backup NAS-02 nakijken", nil, "todo"),
            ("Laptop Jan Vos ophalen", "Jan Vos", "doing"),
            ("Licentie Studio Licht verlengen", "Studio Licht", "waiting"),
            ("Wachtwoordbeleid en tweestapsverificatie Helpdesk Noord uitrollen", "Helpdesk Noord", BoardColumn.inboxID),
            ("Printer tweede verdieping", "Lotte Smit", BoardColumn.inboxID),
        ]
        for (index, card) in cards.enumerated() {
            let todo = TodoCard(title: card.0, clientLabel: card.1, column: BoardColumn(id: card.2),
                                sortOrder: Double(index), isNew: card.2 == BoardColumn.inboxID)
            context.insert(todo)
            // Een kaart met een lange afvinklijst (open en afgevinkt door elkaar), om het inklappen te zien.
            if index == 1 {
                let steps = ["Werkplekken tellen", "Prijzen opvragen", "Monitoren kiezen", "Docking stations",
                             "Levertijd navragen", "Offerte opstellen", "Akkoord vragen"]
                for (order, title) in steps.enumerated() {
                    let step = Subtask(cardID: todo.id, title: title, sortOrder: Double(order))
                    step.isDone = order % 3 != 1
                    context.insert(step)
                }
            }
        }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let entries: [(String, String, Int, Int, TimeInterval)] = [
            ("Mailbox opgeschoond", "Studio Licht", 0, 9, 45 * 60),
            ("Laptop ingesteld", "Jan Vos", 0, 11, 70 * 60),
            ("Wachtwoordbeleid", "Helpdesk Noord", -1, 10, 70 * 60),
            ("Belronde", "Intern", -1, 14, 45 * 60),
        ]
        for entry in entries {
            let time = TimeEntry(title: entry.0, client: entry.1, source: .todo)
            let day = calendar.date(byAdding: .day, value: entry.2, to: today) ?? today
            let start = calendar.date(bySettingHour: entry.3, minute: 0, second: 0, of: day) ?? day
            time.workDescription = entry.0
            time.accumulated = entry.4
            time.firstStart = start
            time.lastStart = start
            time.finishedAt = start.addingTimeInterval(entry.4)
            time.status = .finished
            time.createdAt = start
            context.insert(time)
        }

        let snippets = [
            ("Wachtwoord resetten", "Je nieuwe wachtwoord staat klaar. Log in en kies daarna zelf een nieuw wachtwoord."),
            ("Afspraak bevestigen", "Bij deze bevestig ik onze afspraak. Tot dan!"),
            ("Openingstijden", "Ik ben bereikbaar op werkdagen van 9.00 tot 17.00 uur."),
        ]
        for (title, text) in snippets {
            let attributed = NSAttributedString(string: text)
            let rtf = try? attributed.data(from: NSRange(location: 0, length: attributed.length),
                                           documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            context.insert(MailSnippet(title: title, content: rtf ?? Data(), plainText: text))
        }
        #if os(iOS)
        // Een snippet met een afbeelding (een gekleurd vlak), om invoegen en versturen met afbeelding te proberen.
        let png = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 120)).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 240, height: 120))
        }
        let picture = NSTextAttachment(data: png, ofType: "public.png")
        let steps = NSMutableAttributedString(string: "Open Instellingen en tik op Wifi:\n")
        steps.append(NSAttributedString(attachment: picture))
        steps.append(NSAttributedString(string: "\nKies daarna het netwerk Kantoor."))
        if let rtfd = try? steps.data(from: NSRange(location: 0, length: steps.length),
                                      documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd]) {
            context.insert(MailSnippet(title: "Wifi instellen", content: rtfd,
                                       plainText: "Open Instellingen en tik op Wifi: Kies daarna het netwerk Kantoor."))
        }
        #endif
        try? context.save()
    }

    static let clients: [(String, String)] = [
        ("Bakkerij Zon", "bakkerijzon.voorbeeld.nl"), ("Helpdesk Noord", "helpdesknoord.voorbeeld.nl"),
        ("Studio Licht", "studiolicht.voorbeeld.nl"), ("Jan Vos", "janvos.voorbeeld.nl"),
        ("Robin de Wit", "dewit.voorbeeld.nl"), ("Lotte Smit", "smit.voorbeeld.nl"),
    ]

    // MARK: Agenda

    static let calendars: [AgendaCalendar] = [
        AgendaCalendar(id: "test-werk", title: "Werk", color: Color(red: 0.2, green: 0.5, blue: 0.9), allowsModifications: true),
        AgendaCalendar(id: "test-prive", title: "Privé", color: Color(red: 0.6, green: 0.35, blue: 0.85), allowsModifications: true),
        AgendaCalendar(id: "test-gedaan", title: "Gedaan", color: Color(red: 0.5, green: 0.5, blue: 0.5), allowsModifications: true),
    ]

    /// Afspraken in de week van vandaag, de week ervoor en erna (op werkdagen), plus één op zaterdag en een paar hele dagen.
    static func events() -> [AgendaEvent] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let monday = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let plan: [(day: Int, start: Double, end: Double, title: String, place: String?, calendar: Int)] = [
            (0, 8, 9, "GH Stand-up", "Online", 0), (0, 10, 12, "Migratie Lotte", "Op locatie", 0),
            (1, 8, 9, "GH Stand-up", "Online", 0), (1, 9.5, 11, "Bakkerij Zon: kassa", "Dorpsstraat 4", 0),
            (1, 13, 14, "Lunch met Robin", "Café de Hoek", 1),
            (2, 8, 9, "GH Stand-up", "Online", 0), (2, 11, 12.5, "Studio Licht", "Kantoor", 0),
            (3, 8, 9, "GH Stand-up", "Online", 0), (3, 9.5, 10.5, "Kassa testen", "Dorpsstraat 4", 0),
            (3, 9.5, 11, "Belronde", "Telefoon", 0), (3, 11.5, 12.5, "GH Overleg Hoveniers", "Kantoor", 0),
            (3, 14.5, 16, "Laptop Jan Vos instellen", "Kantoor Noord", 0),
            (4, 8, 9, "GH Stand-up", "Online", 0), (4, 16.5, 17.25, "GH Weekafsluiting", "Online", 0),
            (5, 10, 12, "Markt", nil, 1),
        ]
        var events: [AgendaEvent] = []
        for week in [-7, 0, 7] {
            for item in plan {
                guard let day = calendar.date(byAdding: .day, value: week + item.day, to: monday) else { continue }
                let start = day.addingTimeInterval(item.start * 3600)
                let end = day.addingTimeInterval(item.end * 3600)
                events.append(event(title: item.title, start: start, end: end, place: item.place,
                                    calendar: calendars[item.calendar], recurring: item.title == "GH Stand-up",
                                    attendees: item.title == "Studio Licht" ? ["Robin de Wit", "Lotte Smit"] : []))
            }
            // Hele dagen: twee dagen achter elkaar (di en wo) en twee op vrijdag.
            let allDay: [(from: Int, to: Int, title: String, calendar: Int)] = [
                (1, 3, "Projectweek Bakkerij Zon", 0), (4, 5, "Vrij", 1), (4, 5, "Kerstborrel", 0),
            ]
            for item in allDay {
                guard let from = calendar.date(byAdding: .day, value: week + item.from, to: monday),
                      let to = calendar.date(byAdding: .day, value: week + item.to, to: monday) else { continue }
                events.append(event(title: item.title, start: from, end: to, allDay: true, place: nil,
                                    calendar: calendars[item.calendar]))
            }
        }
        return events
    }

    static func event(title: String, start: Date, end: Date, allDay: Bool = false, place: String?,
                      calendar: AgendaCalendar, notes: String? = nil, recurring: Bool = false,
                      attendees: [String] = []) -> AgendaEvent {
        let identifier = "test-\(UUID().uuidString)"
        return AgendaEvent(id: "\(identifier)|\(start.timeIntervalSince1970)", title: title, start: start, end: end,
                           isAllDay: allDay, calendarID: calendar.id, calendarTitle: calendar.title,
                           color: calendar.color, eventIdentifier: identifier, isRecurring: recurring, location: place,
                           notes: notes, url: nil, organizer: nil, attendees: attendees,
                           googleLink: GoogleCalendarLink.event(uid: identifier, calendarID: "gh@voorbeeld.nl"))
    }
}
