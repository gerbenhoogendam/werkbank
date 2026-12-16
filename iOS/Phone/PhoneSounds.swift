import AudioToolbox
import Foundation

/// Vouw na versturen en Plof na een nieuwe afspraak, dezelfde bestanden als op de Mac (`macOS/Sounds`). Als
/// systeemgeluid: volgt de stilschakelaar en laat de audiosessie van het inspreken met rust.
@MainActor
enum PhSounds {
    static let sent = "Vouw"
    static let added = "Plof"
    /// Zo lang na het begin valt de plof (zelfde waarden als `MailSounds` op de Mac).
    static let sentThump = 0.2
    static let addedThump = 0.16
    private static var ids: [String: SystemSoundID] = [:]

    static func play(_ name: String, after delay: Double = 0) {
        Task { @MainActor in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if ids[name] == nil, let url = Bundle.main.url(forResource: name, withExtension: "wav") {
                var id: SystemSoundID = 0
                if AudioServicesCreateSystemSoundID(url as CFURL, &id) == noErr { ids[name] = id }
            }
            if let id = ids[name] { AudioServicesPlaySystemSound(id) }
        }
    }
}
