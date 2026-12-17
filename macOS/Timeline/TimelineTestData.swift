import Foundation
import WerkbankCore

/// Testmodus: elke werkdag dezelfde verzonnen dag, zoals op het ontwerp "Werkbank tijdlijn". De klanten worden geraden
/// zoals bij echte gegevens (verzonnen klanten en adresboek uit de testmodus).
enum TimelineTestData {
    static func day(_ start: Date) -> TimelineDay {
        let calendar = Calendar.current
        guard !calendar.isDateInWeekend(start) else { return TimelineDay() }
        func at(_ clock: String) -> Date {
            let parts = clock.split(separator: ":").compactMap { Double($0) }
            return start.addingTimeInterval(parts[0] * 3600 + parts[1] * 60)
        }
        let windows: [(String, String, String, String, String)] = [
            ("08:32", "09:05", "Mail", "com.apple.mail", "Re: kassa storing Bakkerij Zon"),
            ("09:05", "09:52", "TeamViewer", "com.teamviewer.TeamViewer", "Kassa-pc Bakkerij Zon"),
            ("09:52", "10:00", "Zwoegbank", "nl.voorbeeld.zwoegbank", "Zwoegbank"),
            ("10:00", "10:30", "Microsoft Teams", "com.microsoft.teams2", "Weekstart"),
            ("10:30", "10:52", "Safari", "com.apple.Safari", "Microsoft 365-beheer – Studio Licht"),
            ("10:52", "10:58", "Safari", "com.apple.Safari", "Licenties vergelijken – Microsoft 365"),
            ("10:58", "11:22", "Safari", "com.apple.Safari", "Microsoft 365-beheer – Studio Licht"),
            ("11:22", "11:40", "Zwoegbank", "nl.voorbeeld.zwoegbank", "Opstellen: Offerte werkplekken Helpdesk Noord"),
            ("11:40", "12:30", "TeamViewer", "com.teamviewer.TeamViewer", "Laptop Mila"),
            ("13:15", "14:08", "Word", "com.microsoft.Word", "Offerte werkplekken Helpdesk Noord.docx"),
            ("14:08", "14:30", "Mail", "com.apple.mail", "Re: kassabonnen Bakkerij Zon"),
            ("14:30", "15:45", "TeamViewer", "com.teamviewer.TeamViewer", "iMac receptie Studio Licht"),
            ("15:45", "16:30", "Zwoegbank", "nl.voorbeeld.zwoegbank", "Zwoegbank"),
            ("16:30", "17:05", "Google Chrome", "com.google.Chrome", "Google Admin – janvos.voorbeeld.nl"),
            ("17:05", "17:40", "Mail", "com.apple.mail", "Postvak IN"),
            ("17:40", "17:47", "Brave Browser", "com.brave.Browser", "Storingen – provider.voorbeeld.nl"),
            ("17:47", "17:55", "Brave Browser", "com.brave.Browser", "Pakket volgen – voorbeeld.nl"),
        ]
        // Invoer: per venster een deel van elk blokje van een paar minuten (zoals in het ontwerp).
        let share = [0.55, 0.7, 0.8, 0.25, 0.5, 0.85, 0.6, 0.45, 0.3, 0.4, 0.7, 0.5, 0.6]
        let chunks: [TimeInterval] = [9, 6, 11, 7, 8, 10]
        var day = TimelineDay()
        for (index, window) in windows.enumerated() {
            let from = at(window.0), to = at(window.1)
            var input: [ClosedRange<Date>] = []
            var cursor = from, chunk = index
            while cursor < to {
                let length = min(chunks[chunk % chunks.count] * 60, to.timeIntervalSince(cursor))
                chunk += 1
                let begin = cursor.addingTimeInterval((length * (1 - share[index % share.count]) * 0.3).rounded())
                input.append(begin...min(to, begin.addingTimeInterval(max(60, length * share[index % share.count]))))
                cursor = cursor.addingTimeInterval(length)
            }
            day.windows.append(TimelineSpan(start: from, end: to, app: window.2, bundleID: window.3, title: window.4,
                                            input: input))
        }
        day.teamViewer = [("09:05", "09:52", "Kassa-pc Bakkerij Zon"), ("11:40", "12:30", "Laptop Mila"),
                          ("14:30", "15:45", "iMac receptie Studio Licht")]
            .map { TimelineSpan(start: at($0.0), end: at($0.1), app: "TeamViewer", title: $0.2) }
        day.calls = [("10:35", "10:48", "Robin Smit"), ("11:25", "11:31", "102"), ("14:10", "14:24", "06 98 76 54 32"),
                     ("16:35", "16:52", "Jan Vos")]
            .map { TimelineSpan(start: at($0.0), end: at($0.1), app: "Bellen", title: $0.2) }
        day.clips = [
            TimelineClip(time: at("09:14"), text: "192.168.10.20", app: "Mail", title: "Re: kassa storing Bakkerij Zon"),
            TimelineClip(time: at("09:31"), text: nil, concealed: true, app: "1Password"),
            TimelineClip(time: at("10:41"), text: "licenties@studiolicht.voorbeeld.nl", app: "Safari",
                         title: "Microsoft 365-beheer – Studio Licht"),
            TimelineClip(time: at("11:24"), text: "3 werkplekken, levering week 2", app: "Zwoegbank",
                         title: "Opstellen: Offerte werkplekken Helpdesk Noord"),
            TimelineClip(time: at("14:44"), text: "AB12-CD34-EF56", app: "TeamViewer", title: "iMac receptie Studio Licht"),
            TimelineClip(time: at("16:40"), text: "mila@janvos.voorbeeld.nl", app: "Google Chrome",
                         title: "Google Admin – janvos.voorbeeld.nl"),
        ]
        return day
    }
}
