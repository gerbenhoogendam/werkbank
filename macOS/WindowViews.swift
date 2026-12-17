import SwiftUI

/// Welke weergave in welk Zwoegbank-venster staat: het hoofdvenster ("main") en vensters van ⌥⌘N (een uuid). De mail
/// in kolommen en het adresboek bestaan één keer en staan in het venster waarin je ze opende; de mailmodus heeft elk
/// venster zelf (`MailModeStore.store(for:)`).
@MainActor @Observable
final class WindowViews {
    static let shared = WindowViews()

    /// Het Zwoegbank-venster met de toetsfocus; nil als er een ander venster of een andere app voor staat.
    var current: String?
    /// Het laatste Zwoegbank-venster met de toetsfocus: daar staan panelen, zoeken en meldingen.
    var front = "main"
    /// Het venster met Mail in kolommen (de mailmodus heeft elk venster zelf).
    var mail = "main"
    /// Het venster met het adresboek; nil als het dicht is.
    var addressBook: String?
    /// Het venster met de maandagenda (⌘4); nil als die dicht is. Een ander onderdeel kiezen sluit hem.
    var month: String?
    /// Het venster met de tijdlijn (⌘6); nil als hij dicht is.
    var timeline: String?

    /// Waar iets dat je nu opent moet komen.
    var here: String { current ?? front }

    /// Alleen schrijven als het verandert: elk schrijven laat wie `front` leest opnieuw tekenen.
    func becameKey(_ id: String) {
        if current != id { current = id }
        if front != id { front = id }
    }

    func resignedKey(_ id: String) {
        if current == id { current = nil }
    }

    /// Een venster van ⌥⌘N gaat dicht: wat erin stond gaat mee dicht.
    func closed(_ id: String) {
        MailModeStore.remove(window: id)
        if mail == id {
            MailColumnsStore.shared.close()
            mail = "main"
        }
        if addressBook == id { addressBook = nil }
        if timeline == id { timeline = nil }
        if current == id { current = nil }
        if front == id { front = "main" }
    }
}
