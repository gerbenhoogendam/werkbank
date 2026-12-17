import AppKit
import Foundation

/// De handelingen in de mailmodus met hun toets (ook een combinatie zoals ⇧⌘R). De toetsen, en welke knoppen in de
/// mail staan, zijn aan te passen in Voorkeuren › Mail en gaan mee naar je andere Macs.
enum MailModeAction: String, CaseIterable, Identifiable {
    case archive, task, time, plan, reply, follow, claude, unread, scope, search, next, previous, expand, collapse

    var id: String { rawValue }

    /// De handelingen van deze build: de klantversie heeft geen tijd schrijven en geen Claude.
    static var available: [MailModeAction] { Klantversie.aan ? allCases.filter { $0 != .time && $0 != .claude } : allCases }

    var title: String {
        switch self {
        case .archive: "Archiveren"
        case .task: "Taak maken"
        case .time: "Tijd schrijven"
        case .plan: "Inplannen"
        case .reply: "Beantwoorden"
        case .follow: "Opvolgen"
        case .claude: "Claude-concept"
        case .unread: "Gelezen of ongelezen"
        case .scope: "Volgende mailbox of combinatie"
        case .search: "Zoeken"
        case .next: "Volgende mail"
        case .previous: "Vorige mail"
        case .expand: "Gesprek openklappen"
        case .collapse: "Gesprek dichtklappen"
        }
    }

    var defaultKey: String {
        switch self {
        case .archive: "E"
        case .task: "T"
        case .time: "S"
        case .plan: "P"
        case .reply: "R"
        case .follow: "F"
        case .claude: "C"
        case .unread: "⇧⌘U"
        case .scope: MailModeKeys.tab
        case .search: "/"
        case .next: "J"
        case .previous: "K"
        case .expand: "→"
        case .collapse: "←"
        }
    }
}

enum MailModeKeys {
    static let storageKey = "mailMode.keys"
    /// Zo staat de tabtoets in de voorkeuren.
    static let tab = "⇥"

    /// Combinaties die van macOS of de app zelf zijn (kopiëren, plakken, ongedaan maken, zoeken, ⌘1 werkbank,
    /// ⌘2 mail, ⌘N nieuwe mail, ⌘O mail loshalen …).
    static let reserved: Set<String> = ["⌘C", "⌘V", "⌘X", "⌘A", "⌘Z", "⇧⌘Z", "⌘Q", "⌘W", "⌘H", "⌘M", "⌘,", "⌘F", "⌘⇥",
                                        "⌘1", "⌘2", "⌘N", "⌃⌘L", "⇧⌘O", "⌘O"]

    /// De toets van een handeling: je eigen keuze, anders de standaard.
    static func key(for action: MailModeAction) -> String {
        let stored = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: String] ?? [:]
        return stored[action.rawValue] ?? action.defaultKey
    }

    static func set(_ key: String, for action: MailModeAction) {
        var stored = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: String] ?? [:]
        stored[action.rawValue] = key == action.defaultKey ? nil : key
        UserDefaults.standard.set(stored, forKey: storageKey)
    }

    static func resetAll() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    /// De handeling die al op `key` staat (behalve `action` zelf).
    static func conflict(_ key: String, excluding action: MailModeAction) -> MailModeAction? {
        MailModeAction.available.first { $0 != action && self.key(for: $0) == key }
    }

    /// Met ⌘, ⌃ of ⌥: werkt ook terwijl je typt (een losse letter is dan voor het tekstveld).
    static func hasModifiers(_ key: String) -> Bool {
        key.contains("⌘") || key.contains("⌃") || key.contains("⌥")
    }

    /// De toets zoals hij in de voorkeuren staat, uit een toetsaanslag: ⌃, ⌥, ⇧ en ⌘ (in die volgorde) voor de toets
    /// zelf, bijvoorbeeld "⇧⌘R". ⇧ telt alleen naast een van de andere (zonder is een hoofdletter gewoon de letter).
    /// `nil` voor toetsen die niet kunnen (functietoetsen, spatie, ↑ en ↓); ← en → kunnen wel (gesprek dicht- en
    /// openklappen).
    static func key(from event: NSEvent) -> String? {
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        let base: String
        if event.keyCode == 48 {
            base = tab
        } else if event.keyCode == 123 || event.keyCode == 124 {
            base = event.keyCode == 123 ? "←" : "→"
        } else {
            guard let characters = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers,
                  characters.count == 1, let scalar = characters.unicodeScalars.first,
                  !CharacterSet.controlCharacters.contains(scalar), scalar != " ",
                  !(0xF700...0xF8FF).contains(scalar.value) else { return nil }
            base = characters.uppercased()
        }
        let others = !flags.intersection([.control, .option, .command]).isEmpty
        var prefix = ""
        if flags.contains(.control) { prefix += "⌃" }
        if flags.contains(.option) { prefix += "⌥" }
        if flags.contains(.shift), others { prefix += "⇧" }
        if flags.contains(.command) { prefix += "⌘" }
        return prefix + base
    }

    /// De handeling bij een toetsaanslag (met of zonder ⌘, ⌃, ⌥).
    static func action(for event: NSEvent) -> MailModeAction? {
        guard let key = key(from: event) else { return nil }
        return MailModeAction.available.first { self.key(for: $0) == key }
    }
}
