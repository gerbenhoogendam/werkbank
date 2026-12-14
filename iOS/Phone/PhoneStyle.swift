import CoreText
import SwiftUI
import WidgetKit

// De iPhone-app in de stijl Etiket (licht): gebroken wit papier, witte kaarten met een haarlijn, inkt, één limoen.
// Diepte is subtiel: kaarten liggen iets boven het papier (zachte slagschaduw), putjes en sporen liggen erin (schaduw
// aan de binnenkant), de gekozen knop in een spoor ligt er weer bovenop. Ontwerp: canvas "Werkbank iOS".

enum Ph {
    /// Het thema Donker: crème wordt bruin (met korrel, `PhGrain`), inkt wordt crème, limoen wordt oranje.
    static var isDark: Bool { PhThemeStore.shared.accent.isDark }
    private static func pick(_ light: UInt32, _ dark: UInt32) -> Color { Color(hex: isDark ? dark : light) }

    static var paper: Color { pick(0xF6F6F1, 0x1B1914) }
    static var card: Color { isDark ? Color(hex: 0x25221C) : .white }
    static var line: Color { pick(0xDADAD2, 0x3D372E) }
    static var hair: Color { pick(0xECECE6, 0x2C2822) }
    /// Tekst en iconen (crème in Donker).
    static var ink: Color { pick(0x0B0B0B, 0xEDE8DC) }
    static var ink2: Color { pick(0x55554F, 0xA9A296) }
    static var ink3: Color { pick(0x7A7A72, 0x7A7468) }
    /// Zwart dat zwart blijft: de harde balkjes onder knoppen, inktranden van wat naar voren komt, donkere balken.
    static var bar: Color { pick(0x0B0B0B, 0x0B0A08) }
    /// Tekst op `bar`.
    static var onBar: Color { pick(0xF6F6F1, 0xEDE8DC) }
    /// Tekst en iconen op het accent (limoen, blauw, oranje): altijd inkt.
    static let onAccent = Color(hex: 0x0B0B0B)
    /// Schaduwen en dimmen.
    static let shade = Color.black
    /// De rand van een witte knop of vinkje (in Donker een lijn, geen crème).
    static var edge: Color { pick(0x0B0B0B, 0x4A443A) }
    /// De accentkleur van het thema (Limoen of Blauw, Voorkeuren › Weergave); de naam blijft `lime`.
    static var lime: Color { PhThemeStore.shared.accent.accent }
    /// De donkere bijschriftkleur die bij het accent hoort (olijf of donkerblauw).
    static var olive: Color { PhThemeStore.shared.accent.dark }
    static var well: Color { pick(0xECECE5, 0x131110) }
    static var band: Color { pick(0xF0F0E9, 0x1E1B16) }
    static var chosen: Color { PhThemeStore.shared.accent.chosen }
    /// Datum van een mail met ster die blijft liggen: na meer dan 4 dagen, na meer dan 6 dagen.
    /// In Donker is oranje het accent: dan is "laat" crème (vet) en urgent roze.
    static var late: Color { pick(0xFF6A00, 0xEDE8DC) }
    static var urgent: Color { pick(0xFF0055, 0xFF4F6D) }
    static var danger: Color { pick(0xC8003F, 0xFF5A6E) }
    static let claude = Color(hex: 0xD97757)

    /// Koppen en grote cijfers (Bebas Neue, meegeleverd).
    static func poster(_ size: CGFloat) -> Font { .custom("BebasNeue-Regular", size: size) }

    /// Bebas Neue zit in de app (Shared/Fonts) maar staat niet in Info.plist: één keer aanmelden bij het opstarten,
    /// anders valt elke kop terug op de systeemletter.
    static func registerFonts() {
        guard let url = Bundle.main.url(forResource: "BebasNeue-Regular", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
    /// De letter van mailtekst.
    static func mail(_ size: CGFloat) -> Font { .custom("Helvetica", size: size) }
}

// MARK: - Tekst

/// "—— 12 ONGELEZEN": streepje en kleine kapitalen in olijf.
struct PhEyebrow: View {
    let text: String
    var color: Color = Ph.olive

    var body: some View {
        HStack(spacing: 10) {
            Rectangle().fill(color).frame(width: 24, height: 1).accessibilityHidden(true)
            Text(text.uppercased())
                .font(Ph.text(11, .semibold))
                .tracking(2)
                .foregroundStyle(color)
                .lineLimit(1)
        }
    }
}

/// Kleine kapitalen met letterafstand (knoppen, veldnamen).
struct PhCaps: View {
    let text: String
    var size: CGFloat = 11
    var color: Color = Ph.ink2

    var body: some View {
        Text(text.uppercased())
            .font(Ph.text(size, .semibold))
            .tracking(size * 0.15)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// De kop van een scherm: bijschrift en grote titel, rechts eventueel knoppen.
struct PhHeader<Trailing: View>: View {
    let eyebrow: String?
    let title: String
    var size: CGFloat = 52
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                if let eyebrow { PhEyebrow(text: eyebrow) }
                Text(title.uppercased())
                    .font(Ph.poster(size))
                    .foregroundStyle(Ph.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.bottom, -size * 0.12)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 20)
    }
}

extension PhHeader where Trailing == EmptyView {
    init(eyebrow: String?, title: String, size: CGFloat = 52) {
        self.init(eyebrow: eyebrow, title: title, size: size) { EmptyView() }
    }
}

// MARK: - Vlakken

extension View {
    /// Een witte kaart met haarlijn die iets boven het papier ligt.
    func phCard(border: Color? = nil) -> some View {
        background(
            Rectangle().fill(Ph.card)
                .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.4 : 0.04), radius: 0, y: 1)
                .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.35 : 0.05), radius: 5, y: 3)
        )
        .overlay(Rectangle().strokeBorder(border ?? Ph.line, lineWidth: 1))
    }

    /// Een kaart die naar voren komt: inktrand en een harde schaduw eronder (de geopende mail).
    func phRaisedCard() -> some View {
        background(
            Rectangle().fill(Ph.card)
                .background(Rectangle().fill(Ph.bar).offset(y: 3))
                .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.4 : 0.08), radius: 10, y: 8)
        )
        .overlay(Rectangle().strokeBorder(Ph.bar, lineWidth: 2))
    }

    /// Een putje: ligt in het papier (velden, sporen van keuzeknoppen, de band met sterren).
    func phWell(_ color: Color? = nil) -> some View {
        background(Rectangle().fill((color ?? Ph.well)
            .shadow(.inner(color: Ph.shade.opacity(Ph.isDark ? 0.55 : 0.12), radius: 1.5, y: 1))))
    }

    /// De achtergrond van elk scherm (in Donker met korrel).
    func phScreen() -> some View {
        background(PhPaper().ignoresSafeArea())
    }
}

/// Het papier: crème, of bruin met lichte korrel (Donker).
struct PhPaper: View {
    var body: some View {
        ZStack {
            Ph.paper
            if Ph.isDark { PhGrain() }
        }
    }
}

/// Lichte korrel over het bruin: een tegel met willekeurige donkere en lichte stipjes van één pixel, zo sterk als in
/// het voorbeeld (standaardafwijking ongeveer 3,5 op 255).
struct PhGrain: View {
    private static let tile: UIImage? = {
        let side = 192
        var pixels = [UInt8](repeating: 0, count: side * side)
        var generator = SystemRandomNumberGenerator()
        for index in pixels.indices { pixels[index] = UInt8.random(in: 0...64, using: &generator) }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: image, scale: 3, orientation: .up)
    }()

    var body: some View {
        if let tile = Self.tile {
            Rectangle()
                .fill(ImagePaint(image: Image(uiImage: tile).interpolation(.none), scale: 1))
                .opacity(0.19)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Knoppen

/// Limoen met inktrand en een harde schaduw eronder; ingedrukt zakt hij erin.
struct PhPrimaryStyle: ButtonStyle {
    var height: CGFloat = 52

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(Ph.text(13, .semibold))
            .tracking(1.8)
            .foregroundStyle(Ph.onAccent)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(
                Rectangle().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                    .background(Rectangle().fill(Ph.bar).offset(y: pressed ? 0 : 3))
            )
            .overlay(Rectangle().strokeBorder(Ph.bar, lineWidth: 2))
            .offset(y: pressed ? 2 : 0)
            .contentShape(Rectangle())
    }
}

/// Wit met een inktrand.
struct PhSecondaryStyle: ButtonStyle {
    var height: CGFloat = 48
    /// nil = inkt met de gewone rand.
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Ph.text(11.5, .semibold))
            .tracking(1.4)
            .foregroundStyle(tint ?? Ph.ink)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(Rectangle().fill(configuration.isPressed ? Ph.band : Ph.card)
                .shadow(color: Ph.shade.opacity(0.08), radius: 0, y: 1))
            .overlay(Rectangle().strokeBorder(tint ?? Ph.edge, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

/// Inkt met licht erop (Archiveer, Stop).
struct PhInkStyle: ButtonStyle {
    var height: CGFloat = 48

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Ph.text(11.5, .semibold))
            .tracking(1.4)
            .foregroundStyle(Ph.onBar)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(Rectangle().fill(Ph.bar)
                .shadow(color: Ph.ink.opacity(configuration.isPressed ? 0 : 0.25), radius: 2, y: 2))
            .contentShape(Rectangle())
    }
}

/// Een vierkant knopje met een icoon (zoeken, mappen, voorkeuren).
struct PhIconButtonStyle: ButtonStyle {
    var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Ph.ink)
            .frame(width: size, height: size)
            .background(Rectangle().fill(configuration.isPressed ? Ph.band : Ph.card)
                .shadow(color: Ph.ink.opacity(0.08), radius: 0, y: 1)
                .shadow(color: Ph.ink.opacity(0.06), radius: 3, y: 2))
            .overlay(Rectangle().strokeBorder(Ph.edge, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

// MARK: - Keuzes

/// Een spoor met knoppen; de gekozen ligt er limoen bovenop. Met `isOn` en `onLongPress` kunnen er meer tegelijk aan
/// staan: tikken kiest, lang drukken voegt toe of haalt weg.
struct PhSegmented<Value: Hashable>: View {
    struct Item {
        let value: Value
        let title: String
        var count: Int? = nil
        /// Een icoon in plaats van de titel (de titel blijft de toegankelijke naam).
        var icon: String? = nil
    }

    let items: [Item]
    @Binding var selection: Value
    var height: CGFloat = 38
    var isOn: ((Value) -> Bool)? = nil
    var onLongPress: ((Value) -> Void)? = nil

    var body: some View {
        // Elk vak zo breed als zijn tekst, de rest van de ruimte eerlijk verdeeld; een icoon (Alle) blijft smal.
        PhSegmentLayout(spacing: 3) {
            ForEach(items, id: \.value) { item in
                let on = isOn?(item.value) ?? (item.value == selection)
                Group {
                    if let onLongPress {
                        cell(item, on: on)
                            .onTapGesture { choose(item.value) }
                            .onLongPressGesture(minimumDuration: 0.35) {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                withAnimation(.easeOut(duration: 0.15)) { onLongPress(item.value) }
                            }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityAction(named: on ? "Uit de combinatie" : "Toevoegen aan combinatie") {
                                onLongPress(item.value)
                            }
                    } else {
                        Button { choose(item.value) } label: { cell(item, on: on) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .layoutValue(key: PhSegmentFixed.self, value: item.icon != nil)
            }
        }
        .padding(3)
        .phWell()
    }

    private func choose(_ value: Value) {
        withAnimation(.easeOut(duration: 0.15)) { selection = value }
    }

    private func cell(_ item: Item, on: Bool) -> some View {
        HStack(spacing: 5) {
            if let icon = item.icon {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 30)
                    .accessibilityLabel(item.title)
            } else {
                Text(item.title.uppercased())
                    .font(Ph.text(11.5, .semibold))
                    .tracking(1.3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if let count = item.count, count > 0 {
                Text("\(count)")
                    .font(Ph.text(10.5, .semibold))
                    .foregroundStyle(on ? Ph.onAccent : Ph.olive)
            }
        }
        .foregroundStyle(on ? Ph.onAccent : Ph.ink2)
        .frame(maxWidth: .infinity, minHeight: height)
        .background {
            if on {
                Rectangle().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                    .shadow(color: Ph.ink.opacity(0.18), radius: 0, y: 1)
                    .shadow(color: Ph.ink.opacity(0.12), radius: 2, y: 2)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Een vierkant vinkje: limoen met inkt als het aan staat, anders een putje met inktrand.
struct PhCheck: View {
    let isOn: Bool
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            if isOn {
                Rectangle().fill(Ph.lime).shadow(color: Ph.ink.opacity(0.25), radius: 0, y: 1)
                Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(Ph.onAccent)
            } else {
                Rectangle().fill(Ph.card.shadow(.inner(color: Ph.shade.opacity(0.12), radius: 1, y: 1)))
                Rectangle().strokeBorder(Ph.edge, lineWidth: 1)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Een schakelaar in de stijl: rechthoekig, limoen als hij aan staat.
struct PhToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { configuration.isOn.toggle() }
        } label: {
            HStack {
                configuration.label
                Spacer(minLength: 8)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Rectangle().fill((configuration.isOn ? Ph.lime : Ph.line)
                        .shadow(.inner(color: Ph.ink.opacity(0.25), radius: 1.5, y: 1)))
                    Rectangle().fill(configuration.isOn ? Ph.bar : Ph.card)
                        .frame(width: 20, height: 20)
                        .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                        .padding(3)
                }
                .frame(width: 46, height: 26)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "Aan" : "Uit")
    }
}

/// Een chip: inkt als hij aan staat (ingedrukt), anders wit met een haarlijn.
struct PhChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title.uppercased())
                .font(Ph.text(11, .semibold))
                .tracking(1.2)
                .foregroundStyle(isOn ? Ph.onAccent : Ph.ink3)
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background {
                    if isOn {
                        Rectangle().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                            .shadow(color: Ph.ink.opacity(0.18), radius: 0, y: 1)
                    } else {
                        Rectangle().fill(Ph.well.shadow(.inner(color: Ph.ink.opacity(0.12), radius: 1.5, y: 1.5)))
                    }
                }
                .overlay(Rectangle().strokeBorder(isOn ? Ph.bar : Ph.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Kleine onderdelen

/// Het logo van de afzender in een wit rondje (zoals op de Mac), anders de initialen in een rondje dat in het
/// papier ligt. Freemail en sites zonder bruikbaar icoon houden de initialen.
struct PhAvatar: View {
    let name: String
    var size: CGFloat = 34
    var isMe = false
    /// Het mailadres (mag met naam ervoor); leeg = alleen initialen.
    var address: String = ""

    @AppStorage(SettingsKey.mailLogos) private var showLogos = true
    @State private var logo: UIImage?

    private var key: String { "sender:" + address.lowercased() }

    var body: some View {
        Group {
            if showLogos, !isMe, !address.isEmpty, let image = logo ?? DecodedLogos.image(for: key) {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(size * 0.14)
                    .frame(width: size, height: size)
                    .background(Circle().fill(Ph.card))
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Ph.line, lineWidth: 1))
                    .accessibilityHidden(true)
            } else {
                initialsView
            }
        }
        .task(id: address) {
            guard showLogos, !isMe, !address.isEmpty, DecodedLogos.image(for: key) == nil else { return }
            guard let data = await SenderLogoService.shared.logo(forAddress: address) else { return }
            logo = DecodedLogos.image(from: data, for: key)
        }
    }

    private var initials: String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "|" }).prefix(2)
        let letters = words.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    private var initialsView: some View {
        Text(initials)
            .font(Ph.text(size * 0.32, .semibold))
            .foregroundStyle(isMe ? Ph.lime : Ph.ink)
            .frame(width: size, height: size)
            .background(Circle().fill((isMe ? Ph.bar : Ph.well)
                .shadow(.inner(color: Ph.ink.opacity(0.12), radius: 1, y: 1))))
            .accessibilityHidden(true)
    }
}

/// De ster van Werkbank: limoen, verzonken (schaduw aan de binnenkant).
struct PhStar: View {
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: "star.fill")
            .font(.system(size: size))
            .foregroundStyle(Ph.lime.shadow(.inner(color: Ph.ink2, radius: 0.6, x: 0.35, y: 0.9)))
    }
}

/// De vonk van Claude.
struct PhSpark: View {
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: "sparkle")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Ph.claude)
    }
}

/// Een label met de mailbox ("SUPP").
struct PhBoxTag: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(Ph.text(10, .semibold))
            .tracking(1.2)
            .foregroundStyle(Ph.ink2)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Ph.band)
    }
}

/// Een veld met een naam ervoor, als regel in een witte kaart.
struct PhFieldRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 10) {
            PhCaps(text: label, size: 11)
                .fixedSize()
                .frame(minWidth: 96, alignment: .leading)
            content()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
        .overlay(alignment: .bottom) { Rectangle().fill(Ph.hair).frame(height: 1) }
    }
}

/// Knoppen naast elkaar die doorlopen op de volgende regel, links uitgelijnd met vaste tussenruimte.
struct PhFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        let proposed = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        return CGSize(width: proposed ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            var row = rows[rows.count - 1]
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width && !row.indices.isEmpty {
                let y = row.y + row.height + spacing
                rows.append(Row(indices: [index], y: y, width: size.width, height: size.height))
                continue
            }
            row.indices.append(index)
            row.width = needed
            row.height = max(row.height, size.height)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

/// Een vak in `PhSegmented` dat niet meegroeit (het icoon voor Alle).
struct PhSegmentFixed: LayoutValueKey {
    static let defaultValue = false
}

/// De vakken van `PhSegmented` naast elkaar: elk zo breed als zijn inhoud plus een gelijk deel van wat er overblijft
/// (vaste vakken krijgen niets extra). Past het niet, dan krimpt alles naar verhouding (de tekst verkleint dan).
struct PhSegmentLayout: Layout {
    var spacing: CGFloat = 3
    /// Lucht links en rechts in elk vak dat meegroeit.
    var inset: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let height = ideal.map(\.height).max() ?? 0
        let width = proposal.width ?? widths(available: .infinity, subviews: subviews).reduce(0, +)
            + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let available = bounds.width - spacing * CGFloat(max(0, subviews.count - 1))
        var x = bounds.minX
        for (index, width) in widths(available: available, subviews: subviews).enumerated() {
            subviews[index].place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }

    private func widths(available: CGFloat, subviews: Subviews) -> [CGFloat] {
        let fixed = subviews.map { $0[PhSegmentFixed.self] }
        let ideal = subviews.enumerated().map { index, view in
            view.sizeThatFits(.unspecified).width + (fixed[index] ? 0 : inset * 2)
        }
        let total = ideal.reduce(0, +)
        guard available.isFinite else { return ideal }
        if total > available, total > 0 {
            return ideal.map { $0 * available / total }
        }
        let growing = fixed.filter { !$0 }.count
        let extra = growing > 0 ? (available - total) / CGFloat(growing) : 0
        return ideal.enumerated().map { index, width in width + (fixed[index] ? 0 : extra) }
    }
}

// MARK: - Thema

/// Het kleurthema: alles blijft Etiket, alleen limoen, het olijf van de bijschriften en de tint van een gekozen rij
/// wisselen. Blauw is B2 van het canvas (bord "Thema Etiket blauw").
enum PhAccent: String, CaseIterable {
    case limoen, blauw, donker

    var title: String {
        switch self {
        case .limoen: "Limoen"
        case .blauw: "Blauw"
        case .donker: "Donker"
        }
    }

    /// Donker: bruin met korrel en oranje (bord "Donker" op het canvas).
    var isDark: Bool { self == .donker }

    var accent: Color {
        switch self {
        case .limoen: Color(hex: 0xD4FF1E)
        case .blauw: Color(hex: 0x2EC5FF)
        case .donker: Color(hex: 0xFF6A01)
        }
    }

    /// Het accent als tekst of lijn op het papier (op licht donker, op bruin het oranje zelf).
    var dark: Color {
        switch self {
        case .limoen: Color(hex: 0x4F5E00)
        case .blauw: Color(hex: 0x004E73)
        case .donker: Color(hex: 0xFF6A01)
        }
    }

    var chosen: Color {
        switch self {
        case .limoen: Color(hex: 0xF3F6E4)
        case .blauw: Color(hex: 0xE4F5FC)
        case .donker: Color(hex: 0x33261A)
        }
    }
}

/// Het gekozen thema. Views die `Ph.lime` lezen tekenen vanzelf opnieuw als het wisselt (Observation).
/// Staat het systeem op donker, dan is de kleur Donker; terug naar licht zet de eigen keuze terug. Het app-icoon wisselt
/// iOS zelf: elke iconenset heeft het Donker-icoon als donkere variant.
@Observable
final class PhThemeStore {
    static let shared = PhThemeStore()
    static let key = "phone.theme"
    /// Het icoon dat in Voorkeuren gekozen is ("" is Papier).
    static let iconKey = "phone.icon"

    /// De kleur uit Voorkeuren, voor licht (Limoen of Blauw). Donker is geen keuze meer: dat komt vanzelf met het
    /// systeem; een oude keuze Donker wordt Limoen.
    private(set) var chosen: PhAccent = PhThemeStore.lightChoice(UserDefaults.standard.string(forKey: PhThemeStore.key))
    private(set) var systemDark = false
    @ObservationIgnored private var poll: Timer?

    /// De kleuren om uit te kiezen (voor licht).
    static let lightChoices: [PhAccent] = [.limoen, .blauw]

    private static func lightChoice(_ raw: String?) -> PhAccent {
        let accent = PhAccent(rawValue: raw ?? "") ?? .limoen
        return lightChoices.contains(accent) ? accent : .limoen
    }

    var accent: PhAccent { systemDark ? .donker : chosen }

    static var chosenIcon: String {
        get { UserDefaults.standard.string(forKey: iconKey) ?? (UIApplication.shared.alternateIconName ?? "") }
        set { UserDefaults.standard.set(newValue, forKey: iconKey) }
    }

    func set(_ accent: PhAccent) {
        chosen = accent
        UserDefaults.standard.set(accent.rawValue, forKey: Self.key)
        shareWithWidgets()
    }

    /// Na het ophalen van de voorkeuren via iCloud.
    func reload() {
        let stored = Self.lightChoice(UserDefaults.standard.string(forKey: Self.key))
        if stored != chosen { chosen = stored }
        shareWithWidgets()
    }

    /// Licht of donker van het systeem. Het scherm, niet de scène of het venster: die staan via `preferredColorScheme`
    /// vast op het thema en melden daarom ook geen wissel. Bij het starten, elke keer dat de app vooraan komt (ook na
    /// het Bedieningspaneel) en elke halve minuut zolang de app open staat (iOS wisselt bij zonsondergang; het scherm
    /// meldt dat niet, `registerForTraitChanges` bestaat niet voor `UIScreen`).
    @MainActor
    func followSystem() {
        guard let screen = PhFold.window?.windowScene?.screen else { return }
        let dark = screen.traitCollection.userInterfaceStyle == .dark
        if dark != systemDark { systemDark = dark }
        if poll == nil {
            poll = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard UIApplication.shared.applicationState == .active else { return }
                    PhThemeStore.shared.followSystem()
                }
            }
        }
        applyIcon()
    }

    /// Zet het gekozen icoon terug als een oudere build het in donker op Donker had gezet (eenmalig, iOS meldt het).
    /// Het Donker-icoon is geen keuze meer (de andere hebben het als donkere variant): dat wordt Papier.
    @MainActor
    func applyIcon() {
        let app = UIApplication.shared
        guard app.supportsAlternateIcons, app.applicationState == .active else { return }
        if UserDefaults.standard.string(forKey: Self.iconKey) == nil { Self.chosenIcon = Self.chosenIcon }
        if Self.chosenIcon == "AppIconDonker" { Self.chosenIcon = "" }
        let target = Self.chosenIcon
        guard target != (app.alternateIconName ?? "") else { return }
        app.setAlternateIconName(target.isEmpty ? nil : target)
    }

    /// De widgets lezen het thema uit de gedeelde map.
    func shareWithWidgets() {
        // Donker lezen de widgets zelf uit het systeem (dynamische kleuren in `W`); hier alleen de eigen keuze voor licht.
        guard WidgetShare.defaults?.string(forKey: Self.key) != chosen.rawValue else { return }
        WidgetShare.defaults?.set(chosen.rawValue, forKey: Self.key)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
