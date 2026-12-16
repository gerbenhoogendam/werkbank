import SwiftUI

/// Een mail verdwijnt uit de lijst: op zijn plek een poef (de regel zwelt op en vervaagt, met een wolkje), daarna
/// schuiven de mails eronder veerkrachtig op (Mac: `MailModeStore.remove`, `PoofForEach`; iPhone: `MailHome`).
struct PoofEffect: ViewModifier {
    let active: Bool
    /// De kleur van het wolkje (op de iPhone `Ph.ink3`).
    var cloud: Color = ThingsColor.textTertiary

    func body(content: Content) -> some View {
        content
            .scaleEffect(active ? 1.05 : 1)
            .blur(radius: active ? 6 : 0)
            .opacity(active ? 0 : 1)
            .animation(.easeOut(duration: 0.22), value: active)
            .overlay { if active { PoofCloud(color: cloud).allowsHitTesting(false) } }
    }
}

private struct PoofCloud: View {
    let color: Color
    @State private var open = false
    private static let puffs: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [
        (-0.32, -0.1, 22), (-0.14, 0.18, 26), (0, -0.16, 30), (0.16, 0.14, 24), (0.33, -0.06, 20), (-0.02, 0.05, 34),
    ]

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack {
                ForEach(Self.puffs.indices, id: \.self) { i in
                    let puff = Self.puffs[i]
                    Circle()
                        .fill(color.opacity(0.35))
                        .frame(width: puff.r * 2, height: puff.r * 2)
                        .blur(radius: 6)
                        .scaleEffect(open ? 1.5 : 0.3)
                        .offset(x: puff.x * w * (open ? 1.25 : 0.6), y: puff.y * h * (open ? 1.5 : 0.6))
                }
            }
            .frame(width: w, height: h)
            .opacity(open ? 0 : 1)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.34)) { open = true } }
    }
}

