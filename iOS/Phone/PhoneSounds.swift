import AudioToolbox
import Foundation
import WerkbankCore

/// Vouw na versturen en Plof na een nieuwe afspraak, dezelfde bestanden als op de Mac (`macOS/Sounds`). Als
/// systeemgeluid: volgt de stilschakelaar en het volume van de beltoon, en laat de audiosessie van het inspreken met rust.
@MainActor
enum PhSounds {
    static let sent = "Vouw"
    static let added = "Plof"
    /// Zo lang na het begin valt de plof (zelfde waarden als `MailSounds` op de Mac).
    static let sentThump = 0.2
    static let addedThump = 0.16
    /// Archiveren in Glas: in het water (Plons) en uit de lijst (Poef); `splashHit` zoals `MailSounds`.
    static let splash = "Plons"
    static let poof = "Poef"
    static let splashHit = 0.12

    /// Hoe hard, per geluid te kiezen in Voorkeuren: 0…1 (`WAVVolume`). Hij begint op de helft.
    static let standardVolume = 0.5
    static func volumeKey(_ name: String) -> String { "phone.sound.volume." + name }

    private static var sounds: [String: (volume: Double, id: SystemSoundID)] = [:]

    static func play(_ name: String, hittingWaterAfter contact: Double) {
        play(name, after: max(0, contact - splashHit))
    }

    static func play(_ name: String, after delay: Double = 0) {
        let volume = UserDefaults.standard.object(forKey: volumeKey(name)) as? Double ?? standardVolume
        guard volume > 0, let id = sound(name, volume: volume) else { return }
        Task { @MainActor in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            AudioServicesPlaySystemSound(id)
        }
    }

    private static func sound(_ name: String, volume: Double) -> SystemSoundID? {
        if let made = sounds[name], made.volume == volume { return made.id }
        // Elke stand een eigen bestand: iOS kan het vorige nog aan het afspelen zijn.
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(Int(volume * 100)).wav")
        var id: SystemSoundID = 0
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav"), let wav = try? Data(contentsOf: url),
              let quiet = WAVVolume.copy(of: wav, volume: volume), (try? quiet.write(to: copy)) != nil,
              AudioServicesCreateSystemSoundID(copy as CFURL, &id) == noErr else { return nil }
        if let old = sounds[name] { AudioServicesDisposeSystemSoundID(old.id) }
        sounds[name] = (volume, id)
        return id
    }
}
