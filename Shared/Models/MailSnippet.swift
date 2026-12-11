import Foundation
import SwiftData

/// Een stukje tekst met opmaak (en eventueel afbeeldingen) om in een mail in te voegen: in het opstelveld `/` en Tab.
/// Gemaakt in Voorkeuren › Mail of uit een selectie in een mail; gaat via iCloud mee naar je andere apparaten.
@Model
final class MailSnippet {
    // Alle velden hebben een standaardwaarde en niets is `unique`: vereist voor CloudKit.
    var id: UUID = UUID()
    var title: String = ""
    /// RTFD (met afbeeldingen) of RTF.
    @Attribute(.externalStorage) var content: Data = Data()
    /// Dezelfde inhoud zonder opmaak, om op te zoeken.
    var plainText: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(title: String, content: Data, plainText: String) {
        self.title = title
        self.content = content
        self.plainText = plainText
        self.createdAt = .now
        self.updatedAt = .now
    }
}
