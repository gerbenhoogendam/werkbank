import SwiftUI

/// Welke weergave in welk Zwoegbank-venster staat: het hoofdvenster ("main") en vensters van ⌥⌘N (een uuid). De mail
/// (mailmodus of kolommen) en het adresboek bestaan één keer en staan in het venster waarin je ze opende.
@MainActor @Observable
final class WindowViews {
    static let shared = WindowViews()

    /// Het Zwoegbank-venster met de toetsfocus; nil als er een ander venster of een andere app voor staat.
    var current: String?
    /// Het laatste Zwoegbank-venster met de toetsfocus: daar staan panelen, zoeken en meldingen.
    var front = "main"
    /// Het venster met de mailmodus of de kolommen.
    var mail = "main"
    /// Het venster met het adresboek; nil als het dicht is.
    var addressBook: String?

    /// Waar iets dat je nu opent moet komen.
    var here: String { current ?? front }

    func becameKey(_ id: String) {
        current = id
        front = id
    }

    func resignedKey(_ id: String) {
        if current == id { current = nil }
    }

    /// Een venster van ⌥⌘N gaat dicht: wat erin stond gaat mee dicht.
    func closed(_ id: String) {
        if mail == id {
            MailModeStore.shared.close(animated: false)
            MailColumnsStore.shared.close()
            mail = "main"
        }
        if addressBook == id { addressBook = nil }
        if current == id { current = nil }
        if front == id { front = "main" }
    }
}
