import SwiftUI

/// Heel klein rechtsboven: het commit en de bouwtijd (`BuildStamp`).
struct PhBuildStamp: View {
    private static let text = BuildStamp.text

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
