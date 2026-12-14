import AppKit
import SwiftUI

/// Kleur en tekstkleur van afspraken in de agenda. De dekking stel je in bij Voorkeuren › Agenda's; de tekst
/// wordt wit zodra de afspraak (gemengd met de achtergrond) te donker wordt voor donkere tekst, en andersom.
enum EventStyle {
    static let defaultOpacity = 0.18

    /// `nil`: de gewone tekstkleuren van de app volstaan (licht genoeg, of de kleur is niet te lezen).
    static func textColors(on color: Color, opacity: Double, dark: Bool) -> (primary: Color, secondary: Color) {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else {
            return (ThingsColor.textPrimary, ThingsColor.textSecondary)
        }
        // Achtergrond van de agenda, uit het thema.
        let agenda = ThemeStore.shared.themeColor(.agenda)
        let hex = dark ? agenda.dark : agenda.light
        let background = [Double((hex >> 16) & 0xFF), Double((hex >> 8) & 0xFF), Double(hex & 0xFF)].map { $0 / 255 }
        func mix(_ component: CGFloat, _ channel: Int) -> Double {
            Double(component) * opacity + background[channel] * (1 - opacity)
        }
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(mix(c.redComponent, 0)) + 0.7152 * linear(mix(c.greenComponent, 1))
            + 0.0722 * linear(mix(c.blueComponent, 2))
        // Omslagpunt waar wit en zwart even veel contrast geven (WCAG): ongeveer 0,18.
        if luminance < 0.18 {
            return (.white, .white.opacity(0.78))
        }
        return (Color(white: 0.11), Color(white: 0.11).opacity(0.7))
    }
}

/// Een hele-dag-afspraak boven de agenda.
struct AllDayChip: View {
    let title: String
    let color: Color
    var horizontalPadding: CGFloat = 5

    @AppStorage(SettingsKey.eventOpacity) private var opacity = EventStyle.defaultOpacity
    @AppStorage(SettingsKey.glasEventStyle) private var glasStyle = "agenda"
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if ThemeStore.shared.look == .glas && glasStyle == "agenda" {
            // Zelfde als de afspraken in de stijl Agenda: lichte tint, streep links, letters in een donkere tint.
            let dark = colorScheme == .dark
            let c = GlasEventPalette.color(for: color)
            Text(title)
                .thingsFont(.tag)
                .fontWeight(.semibold)
                .foregroundStyle(GlasEventPalette.ink(c, dark: dark))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, horizontalPadding + 2)
                .padding(.trailing, horizontalPadding)
                .padding(.vertical, 1)
                .background(c.opacity(dark ? 0.28 : 0.16))
                .overlay(alignment: .leading) { Rectangle().fill(c).frame(width: 3) }
                .clipShape(RoundedRectangle(cornerRadius: 3))
        } else {
            plain
        }
    }

    private var plain: some View {
        let fill = min(1, opacity + 0.07)
        return Text(title)
            .thingsFont(.tag)
            .foregroundStyle(EventStyle.textColors(on: color, opacity: fill, dark: colorScheme == .dark).primary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 3).fill(color.opacity(fill)))
    }
}
