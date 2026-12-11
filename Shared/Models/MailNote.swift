import Foundation
import SwiftData

/// Een korte aantekening bij een mailgesprek ("gebeld, collega gesproken, morgen nog een keer proberen"). Hoort bij het
/// gesprek (Gmail-thread), staat alleen in Werkbank (niet in Gmail) en gaat via iCloud mee naar je andere apparaten.
@Model
final class MailNote {
    // Alle velden hebben een standaardwaarde en niets is `unique`: vereist voor CloudKit.
    var id: UUID = UUID()
    var threadID: String = ""
    var text: String = ""
    /// Initialen van wie hem schreef (de "GH" voor de tijd).
    var author: String = ""
    var createdAt: Date = Date()

    init(threadID: String, text: String, author: String) {
        self.threadID = threadID
        self.text = text
        self.author = author
        self.createdAt = .now
    }
}
