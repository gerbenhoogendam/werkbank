import Foundation
import Testing
@testable import WerkbankCore

struct WAVVolumeTests {
    /// Een wav van 16 bit mono: kop van 44 bytes met "data" en de lengte aan het eind, dan de waarden.
    private func wav(_ samples: [Int16]) -> Data {
        var data = Data("RIFF".utf8) + Data(count: 32) + Data("data".utf8) + Data(count: 4)
        for sample in samples { withUnsafeBytes(of: sample.littleEndian) { data.append(contentsOf: $0) } }
        return data
    }

    @Test func helftKlinktHalfZoHard() throws {
        let original = wav([0, 10_000, -10_000, .max, .min])
        // 10 dB zachter: 0,316 keer de uitslag.
        #expect(try #require(WAVVolume.copy(of: original, volume: 0.5)) == wav([0, 3164, -3164, 10_368, -10_369]))
        #expect(WAVVolume.copy(of: original, volume: 1) == original)
        #expect(WAVVolume.copy(of: original, volume: 0) == wav([0, 0, 0, 0, 0]))
    }

    @Test func geenGeluid() {
        #expect(WAVVolume.copy(of: Data("geen geluid".utf8), volume: 0.5) == nil)
        #expect(WAVVolume.copy(of: wav([]), volume: 0.5) == wav([]))
    }
}
