import SwiftUI

/// Rond avatar bij een mail: het logo van de afzender als dat er is, anders de eerste letter.
struct SenderAvatar: View {
    let name: String
    let address: String
    var isSent = false
    var size: CGFloat = 30

    var body: some View {
        SenderLogo(address: address, size: size) {
            Text(String(name.prefix(1)).uppercased())
                .font(.werk(size: size * 0.43, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(isSent ? ThingsColor.accent : ThingsColor.textTertiary.opacity(0.5), in: Circle())
        }
    }
}
