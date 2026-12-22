import Foundation

/// Een zachtere kopie van een geluid. Systeemgeluiden op de iPhone hebben zelf geen volumeknop.
public enum WAVVolume {
    /// `wav`: 16 bit PCM. `volume` 0…1 zoals het oor het hoort: 1 is het origineel, de helft klinkt half zo hard (10 dB
    /// zachter), 0 is stil. Geen wav: nil.
    public static func copy(of wav: Data, volume: Double) -> Data? {
        guard wav.starts(with: Data("RIFF".utf8)), let label = wav.range(of: Data("data".utf8)) else { return nil }
        let gain = pow(min(1, max(0, volume)), 1.66)
        var quiet = wav
        quiet.withUnsafeMutableBytes { bytes in
            // Na "data" staat eerst de lengte (vier bytes).
            for i in stride(from: label.upperBound - wav.startIndex + 4, to: bytes.count - 1, by: 2) {
                let sample = Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: i, as: Int16.self))
                bytes.storeBytes(of: Int16(Double(sample) * gain).littleEndian, toByteOffset: i, as: Int16.self)
            }
        }
        return quiet
    }
}
