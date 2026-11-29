import SwiftUI

/// Heel klein rechtsboven: het commit waaruit deze build komt en wanneer hij gebouwd is ("5436d0d · 29-11 17:02").
/// Een `*` achter het commit: gebouwd met lokale wijzigingen.
struct PhBuildStamp: View {
    private static let text: String = {
        let commit = Bundle.main.object(forInfoDictionaryKey: "WerkbankCommit") as? String ?? "?"
        let built = Bundle.main.executableURL
            .flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date }
        let when = built?.formatted(.dateTime.day(.twoDigits).month(.twoDigits).hour(.twoDigits(amPM: .omitted))
            .minute(.twoDigits)) ?? ""
        return when.isEmpty ? commit : "\(commit) · \(when)"
    }()

    var body: some View {
        Text(Self.text)
            .font(.system(size: 7.5, weight: .medium, design: .monospaced))
            .foregroundStyle(Ph.ink3.opacity(0.8))
            .padding(.trailing, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .allowsHitTesting(false)
            .accessibilityLabel("Build \(Self.text)")
    }
}
