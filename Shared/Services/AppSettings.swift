import Foundation

/// Sleutels voor @AppStorage en leestoegang voor services.
enum SettingsKey {
    static let roundingMinutes  = "roundingMinutes"
    static let windowGradient   = "windowGradient"      // `WindowGradient` (Glas)
    static let wallpaperVersion = "windowWallpaperVersion" // tijdstip van de laatst gekozen eigen achtergrond
    static let wallpaperOpacity = "windowWallpaperOpacity" // dekking van de eigen achtergrond, 0…1
    static let glasGridCell = "glasGridCell"   // Glas: afstand tussen de rasterlijnen in pt
    static let glasGridWidth = "glasGridWidth" // Glas: dikte van de rasterlijnen in pt
    static let glasGridColor = "glasGridColor" // Glas: kleur van de rasterlijnen als sRGB-hex, -1 = standaard
    static let glasGridDots = "glasGridDots"   // Glas: het raster als stippen op de kruispunten in plaats van lijnen
    static let agendaMode       = "agendaMode"          // "week" | "day"
    static let workDays         = "workDays"            // "1,2,3,4,5" (ISO: 1 = maandag)
    static let startHour        = "agendaStartHour"
    static let endHour          = "agendaEndHour"
    static let defaultCalendar  = "defaultCalendarID"
    /// Agenda's die in Voorkeuren zijn uitgezet: nergens zichtbaar (komma-gescheiden ids).
    static let hiddenCalendars  = "hiddenCalendarIDs"
    /// Agenda's die boven de agenda tijdelijk zijn uitgevinkt (alleen uit te vinken uit wat Voorkeuren toestaat).
    static let agendaHidden     = "agendaHiddenCalendarIDs"
    /// Agenda's die niet meetellen voor druk of rustig in de tijdlijn onder de agenda (komma-gescheiden ids).
    static let timelineIgnored  = "timelineIgnoredCalendarIDs"
    /// Apps die het venster Tijdlijn niet bij de apps toont (één naam per regel).
    static let timelineHiddenApps = "timeline.hiddenApps"
    /// Volgorde van de agenda's (komma-gescheiden ids; klantversie: gesleept in de lijst rechtsonder).
    static let agendaOrder      = "agendaCalendarOrder"
    static let googleAPIKey     = "googleAPIKey"
    static let googleCX         = "googleSearchEngineID"
    static let longRunMinutes   = "longRunWarningMinutes"
    static let appearance       = "appearance"         // "system" | "light" | "dark"
    static let miniTimerSize    = "miniTimerSize"      // "small" | "medium" | "large"
    /// Beginpunten voor de reistijd bij een afspraak met een adres.
    static let officeAddress    = "travelOfficeAddress"
    static let homeAddress      = "travelHomeAddress"
    /// Dekking van de kleur van een afspraak in de agenda (0,1 … 1).
    static let eventOpacity     = "agendaEventOpacity"
    static let glasEventOpacity = "agendaEventOpacityGlas" // Glas: volle kleuren, standaard 100 %
    static let glasEventStyle = "agendaEventStyleGlas"     // Glas: "agenda" (standaard), "vol" of "glaskaart"
    /// Logo van de website van de afzender (of de initialen) vooraan in de maillijst.
    static let mailLogos        = "mailSenderLogos"
}

enum AppSettings {
    private static let d = UserDefaults.standard

    static let defaultOfficeAddress = Klantversie.aan ? "" : "Anthonie Fokkerstraat 57, 3772 MP Barneveld"

    static var roundingMinutes: Int {
        let v = d.integer(forKey: SettingsKey.roundingMinutes)
        return [1, 6, 15].contains(v) ? v : 15
    }

    static var startHour: Int {
        d.object(forKey: SettingsKey.startHour) as? Int ?? 8
    }

    static var endHour: Int {
        let v = d.object(forKey: SettingsKey.endHour) as? Int ?? 18
        return max(v, startHour + 1)
    }

    static var longRunMinutes: Int {
        let v = d.integer(forKey: SettingsKey.longRunMinutes)
        return v > 0 ? v : 60
    }

    static var isDayMode: Bool {
        d.string(forKey: SettingsKey.agendaMode) == "day"
    }

    /// ISO-weekdagen (1 = maandag … 7 = zondag).
    static var workDays: [Int] {
        parseWorkDays(d.string(forKey: SettingsKey.workDays))
    }

    static func parseWorkDays(_ raw: String?) -> [Int] {
        let days = (raw ?? "1,2,3,4,5").split(separator: ",").compactMap { Int($0) }.filter { (1...7).contains($0) }
        return days.isEmpty ? [1, 2, 3, 4, 5] : Array(Set(days)).sorted()
    }

    static var hiddenCalendarIDs: Set<String> {
        parseHidden(d.string(forKey: SettingsKey.hiddenCalendars))
    }

    static func parseHidden(_ raw: String?) -> Set<String> {
        Set((raw ?? "").split(separator: ",").map(String.init))
    }

    static var defaultCalendarID: String? {
        let v = d.string(forKey: SettingsKey.defaultCalendar)
        return (v?.isEmpty ?? true) ? nil : v
    }

    static var googleAPIKey: String { d.string(forKey: SettingsKey.googleAPIKey) ?? "" }
    static var googleCX: String { d.string(forKey: SettingsKey.googleCX) ?? "" }
}
