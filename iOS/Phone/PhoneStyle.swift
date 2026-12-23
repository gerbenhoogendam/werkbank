import CoreText
import SwiftUI
import WidgetKit

// De iPhone-app in de stijl Etiket (licht): gebroken wit papier, witte kaarten met een haarlijn, inkt, één limoen.
// Diepte is subtiel: kaarten liggen iets boven het papier (zachte slagschaduw), putjes en sporen liggen erin (schaduw
// aan de binnenkant), de gekozen knop in een spoor ligt er weer bovenop. Ontwerp: canvas "Werkbank iOS".

enum Ph {
    /// Het thema Donker: crème wordt bruin (met korrel, `PhGrain`), inkt wordt crème, limoen wordt oranje.
    static var isDark: Bool { PhThemeStore.shared.accent.isDark }
    /// Het thema Glas (licht of donker): grijs met een raster, witte kaarten met ronde hoeken, Geist, glazen knoppen.
    static var isGlas: Bool { PhThemeStore.shared.accent.isGlas }
    /// Glas: knoppen zijn capsules, behalve hoge vlakken (een capsule van 120 hoog is een ovaal).
    static func buttonRadius(_ height: CGFloat) -> CGFloat { height > 64 ? 28 : 999 }
    private static func pick(_ light: UInt32, _ dark: UInt32, glas: UInt32? = nil, glasDark: UInt32? = nil) -> Color {
        if isGlas { return Color(hex: isDark ? (glasDark ?? dark) : (glas ?? light)) }
        return Color(hex: isDark ? dark : light)
    }

    static var paper: Color { pick(0xF6F6F1, 0x1B1914, glas: 0xE8E8EA, glasDark: 0x111214) }
    /// De grond van een opstelscherm. Glas: een egaal, iets lichter vlak zonder raster (een paneel is vlak, het glas
    /// zit op de knoppen); anders het papier.
    static var sheet: Color { isGlas ? Color(hex: isDark ? 0x17181B : 0xF0F0F3) : paper }
    static var card: Color { isDark ? Color(hex: isGlas ? 0x1C1D21 : 0x25221C) : .white }
    static var line: Color { pick(0xDADAD2, 0x3D372E, glas: 0xD9D9DE, glasDark: 0x2E2F35) }
    static var hair: Color { pick(0xECECE6, 0x2C2822, glas: 0xEDEDF0, glasDark: 0x25262B) }
    /// Tekst en iconen (crème in Donker).
    static var ink: Color { pick(0x0B0B0B, 0xEDE8DC, glas: 0x141416, glasDark: 0xF5F5F7) }
    static var ink2: Color { pick(0x55554F, 0xA9A296, glas: 0x5D6068, glasDark: 0xA1A3AA) }
    static var ink3: Color { pick(0x7A7A72, 0x7A7468, glas: 0x8A8D94, glasDark: 0x74777E) }
    /// Zwart dat zwart blijft: de harde balkjes onder knoppen, inktranden van wat naar voren komt, donkere balken.
    static var bar: Color { pick(0x0B0B0B, 0x0B0A08, glas: 0x141416, glasDark: 0x000000) }
    /// De inktlijnen en harde schaduwen van Etiket; in Glas zijn die er niet.
    static var rule: Color { isGlas ? .clear : bar }
    /// Tekst op `bar`.
    static var onBar: Color { pick(0xF6F6F1, 0xEDE8DC, glas: 0xFFFFFF, glasDark: 0xF5F5F7) }
    /// Tekst en iconen op het accent (limoen, blauw, oranje): inkt; in Glas wit op oranje.
    static var onAccent: Color { isGlas ? .white : Color(hex: 0x0B0B0B) }
    /// Schaduwen en dimmen.
    static let shade = Color.black
    /// De rand van een witte knop of vinkje (in Donker een lijn, geen crème).
    static var edge: Color { pick(0x0B0B0B, 0x4A443A, glas: 0xD9D9DE, glasDark: 0x2E2F35) }
    /// Tekst op wat gekozen is (`PhChosen`): inkt op limoen, inkt op de witte lens.
    static var onChosen: Color { isGlas ? ink : onAccent }
    /// Glas: diepblauw voor de handeling (Archiveer, Bewaar, wat aan staat).
    static var action: Color { Color(hex: isDark ? 0x4F80F7 : 0x2A57DB) }
    /// De accentkleur van het thema (Limoen of Blauw, Voorkeuren › Weergave); de naam blijft `lime`.
    static var lime: Color { PhThemeStore.shared.accent.accent }
    /// De donkere bijschriftkleur die bij het accent hoort (olijf of donkerblauw).
    static var olive: Color { PhThemeStore.shared.accent.dark }
    /// De vulling van "schuif om te stoppen": inkt, in donker een donkergrijs dat onder de witte duim zichtbaar blijft.
    static var stopFill: Color { isDark ? Color(hex: 0x4A4B52) : ink }

    /// De voorbeeldtekst van een leeg veld; in Glas geen (de veldnaam staat ernaast).
    static func hint(_ text: String) -> String { isGlas ? "" : text }

    /// Wat er staat als een lijst leeg is; in Glas alleen een streepje (geen zin).
    static func empty(_ text: String) -> String { isGlas ? "–" : text }

    /// Kleine tekst bij iets (een klant, een aantal). In Glas grijs: blauw is daar alleen de ene handeling.
    static var tag: Color { isGlas ? ink2 : olive }
    static var well: Color { pick(0xECECE5, 0x131110, glas: 0xDEDFE3, glasDark: 0x1A1B1F) }
    /// Een pil in een kaart (datum, tijd, sleutel). In donker Glas is `well` bijna de kleur van de kaart: dan zie je de pil
    /// niet en lijkt de tekst erin scheef onder de velden erboven te staan.
    static var pill: Color { isGlas && isDark ? paper : well }
    static var band: Color { pick(0xF0F0E9, 0x1E1B16, glas: 0xF1F1F4, glasDark: 0x232428) }
    static var chosen: Color { PhThemeStore.shared.accent.chosen }
    /// Datum van een mail met ster die blijft liggen: na meer dan 4 dagen, na meer dan 6 dagen.
    /// In Donker is oranje het accent: dan is "laat" crème (vet) en urgent roze.
    static var late: Color { pick(0xFF6A00, 0xEDE8DC, glas: 0xEC5A00, glasDark: 0xFF7A1F) }
    static var urgent: Color { pick(0xFF0055, 0xFF4F6D) }
    static var danger: Color { pick(0xC8003F, 0xFF5A6E) }
    static let claude = Color(hex: 0xD97757)

    /// Koppen en grote cijfers (Bebas Neue, meegeleverd; in Glas Geist, kleiner want breder).
    static func poster(_ size: CGFloat) -> Font {
        isGlas ? .geist((size * 0.8).rounded(), .semibold) : .custom("BebasNeue-Regular", size: size)
    }
    /// Kapitalen in Etiket; in Glas gewone tekst met een hoofdletter.
    static func caps(_ text: String) -> String {
        guard isGlas else { return text.uppercased() }
        // Een adres blijft zoals het is.
        if text.contains("@") { return text }
        // Tekst die al in kapitalen staat ("START") wordt "Start".
        let base = text == text.uppercased() ? text.lowercased() : text
        // De eerste letter (ook na een teken als "+", niet na een getal: "14 dec") wordt een hoofdletter.
        guard let first = base.firstIndex(where: { $0.isLetter || $0.isNumber }), base[first].isLetter else { return base }
        return base[..<first] + base[first...first].uppercased() + base[base.index(after: first)...]
    }

    /// Bebas Neue zit in de app (Shared/Fonts) maar staat niet in Info.plist: één keer aanmelden bij het opstarten,
    /// anders valt elke kop terug op de systeemletter.
    static func registerFonts() {
        guard let url = Bundle.main.url(forResource: "BebasNeue-Regular", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
    /// In Glas Geist; kleine kapitalen worden daar gewone tekst, dus iets groter.
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        isGlas ? .geist(size < 12.5 ? size + 1.5 : size, weight) : .system(size: size, weight: weight)
    }
    /// De letter van mailtekst.
    static func mail(_ size: CGFloat) -> Font { .custom("Helvetica", size: size) }
}

// MARK: - Maten

/// Glas: de maten van de onderdelen, gemeten aan liquidglass.onemorethink.dev (knoppen sm 32, md 40, lg 48 hoog met
/// 13, 14 en 15 punts halfvet; een venster dat over de pagina opent heeft een straal van 38, een kaart 28; 8 tussen
/// bedieningen in een rij, 12 tussen rijen en vlakken, 16 binnen een vlak; titel 17 halfvet, tekst 15, bijschrift 13).
enum PhSize {
    /// De hoogte van een rij bedieningen: alles in één rij is even hoog.
    static let row: CGFloat = 48
    static let rowSmall: CGFloat = 40
    static let gap: CGFloat = 8
    static let rowGap: CGFloat = 12
    static let pad: CGFloat = 16
    static let pane: CGFloat = 38
    static let card: CGFloat = 28
    static let title: CGFloat = 17
    static let body: CGFloat = 15
    static let label: CGFloat = 14
    static let caption: CGFloat = 13
}

// MARK: - Beweging

/// Glas: hoe de glazen onderdelen bewegen, naar de veren en tijden van liquidglass.onemorethink.dev (MIT, `engine.ts`:
/// SPRINGS, MENU en QUICK), iets vlotter waar de eigenaar dat vroeg. Etiket gebruikt deze niet.
enum PhMotion {
    /// Een druk: het glas zwelt onder de vinger en veert terug (ω 16, ζ 0,6).
    static let press = Animation.spring(response: 0.24, dampingFraction: 0.6)
    /// Hoeveel een knop zwelt onder een druk.
    static let swell: CGFloat = 1.05
    /// Een lens die naar de nieuwe keuze glijdt (ω 14, ζ 0,75; hier iets korter).
    static let slide = Animation.spring(response: 0.28, dampingFraction: 0.75)
    /// Een vlak dat uit zijn knop groeit (Menu op tempo vlot: 0,4 s, iets voorbij en terug) en er weer in krimpt (0,27 s).
    static let open = Animation.spring(duration: 0.32, bounce: 0.2)
    // Geen veer: die is pas "klaar" als hij helemaal stilstaat, waardoor het scherm na het sluiten nog even bleef hangen.
    static let close = Animation.easeOut(duration: 0.18)
    /// Wat op het glas ligt is bij sluiten in 0,12 s weg (MENU.closeFade).
    static let contentOut = Animation.easeOut(duration: 0.08)
    /// Iets dat verschijnt (een melding, het volgende scherm): het komt op terwijl het groeit, iets voorbij en terug.
    static let arrive = Animation.spring(duration: 0.26, bounce: 0.22)
    /// Iets dat gaat: in een zevende seconde vervaagt het terwijl het iets groeit (Toast).
    static let leave = Animation.easeOut(duration: 0.12)

    /// Een balk of melding tonen en weghalen: in Glas als hierboven, anders zoals het was.
    static var show: Animation { Ph.isGlas ? arrive : .easeOut(duration: 0.2) }
    static var hide: Animation { Ph.isGlas ? leave : .easeOut(duration: 0.2) }
}

/// Glas: opkomen vanaf 80% (iets voorbij en terug), weggaan door te vervagen en iets te groeien.
private struct PhArriveEffect: ViewModifier {
    let scale: CGFloat
    let opacity: Double
    let blur: CGFloat

    func body(content: Content) -> some View {
        content.scaleEffect(scale).opacity(opacity).blur(radius: blur)
    }
}

extension AnyTransition {
    /// Een melding of balk: in Glas groeit hij op en vervaagt hij weg; anders schuift hij van onderen in.
    static var phArrive: AnyTransition {
        guard Ph.isGlas else { return .move(edge: .bottom).combined(with: .opacity) }
        return .asymmetric(
            insertion: .modifier(active: PhArriveEffect(scale: 0.8, opacity: 0, blur: 0),
                                 identity: PhArriveEffect(scale: 1, opacity: 1, blur: 0)),
            removal: .modifier(active: PhArriveEffect(scale: 1.05, opacity: 0, blur: 6),
                               identity: PhArriveEffect(scale: 1, opacity: 1, blur: 0)))
    }
}

// MARK: - Tekst

/// "—— 12 ONGELEZEN": streepje en kleine kapitalen in olijf.
struct PhEyebrow: View {
    let text: String
    var color: Color = Ph.olive

    var body: some View {
        HStack(spacing: 10) {
            if !Ph.isGlas { Rectangle().fill(color).frame(width: 24, height: 1).accessibilityHidden(true) }
            Text(text.phCaps)
                .font(Ph.text(11, .semibold))
                .phTracking(2)
                .foregroundStyle(Ph.isGlas ? Ph.ink2 : color)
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
        Text(text.phCaps)
            .font(Ph.text(size, .semibold))
            .phTracking(size * 0.15)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// De kop van een scherm: bijschrift en grote titel, rechts eventueel knoppen.
struct PhHeader<Trailing: View>: View {
    let eyebrow: String?
    let title: String
    var size: CGFloat = 52
    /// Een eigen kleur voor de titel (het accent, voor de naam van waar je in zit).
    var tint: Color? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                if let eyebrow { PhEyebrow(text: eyebrow) }
                Text(title.phCaps)
                    .font(Ph.poster(size))
                    .tracking(Ph.isGlas ? -size * 0.032 : 0)
                    .foregroundStyle(tint ?? Ph.ink)
                    .contentTransition(.opacity)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.bottom, Ph.isGlas ? 0 : -size * 0.12)
            }
            Spacer(minLength: 8)
            trailing()
        }
        // Glas: de kop lijnt met de kaarten eronder.
        .padding(.horizontal, Ph.isGlas ? PhSize.pad : 20)
    }
}

extension PhHeader where Trailing == EmptyView {
    init(eyebrow: String?, title: String, size: CGFloat = 52) {
        self.init(eyebrow: eyebrow, title: title, size: size) { EmptyView() }
    }
}

// MARK: - Vlakken

/// Rechthoekig in Etiket, met ronde hoeken in Glas (een grote straal wordt een capsule).
struct PhRect: InsettableShape {
    var radius: CGFloat = 14
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: inset, dy: inset)
        guard Ph.isGlas else { return Rectangle().path(in: box) }
        let corner = min(radius, min(box.width, box.height) / 2)
        return RoundedRectangle(cornerRadius: max(0, corner), style: .continuous).path(in: box)
    }

    func inset(by amount: CGFloat) -> PhRect { PhRect(radius: radius, inset: inset + amount) }
}

/// Glas: het glazen vlak van de Mac (verloop, lichtrand boven, zachte schaduw). Ook in donker.
struct PhGlass: View {
    var radius: CGFloat = 999
    var lifted = true

    var body: some View {
        let shape = PhRect(radius: radius)
        let dark = Ph.isDark
        shape
            .fill(LinearGradient(colors: dark
                    ? [Color(hex: 0x3C3E44).opacity(0.75), Color(hex: 0x1E1F23).opacity(0.7), Color(hex: 0x2A2B30).opacity(0.72)]
                    : [.white.opacity(0.8), Color(hex: 0xEAEBEF).opacity(0.6), Color(hex: 0xFAFAFC).opacity(0.75)],
                startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.22 : 1), .white.opacity(dark ? 0.04 : 0.5)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .overlay(shape.stroke(Ph.shade.opacity(dark ? 0.6 : 0.14), lineWidth: 0.5))
            .shadow(color: Ph.shade.opacity(lifted ? (dark ? 0.5 : 0.12) : 0), radius: 8, y: 5)
    }
}

/// Wat in een spoor gekozen is: limoen (Etiket) of een witte lens (Glas). Tekst erop: `Ph.onChosen`.
struct PhChosen: View {
    var body: some View {
        if Ph.isGlas {
            Capsule().fill(Ph.isDark ? Color(hex: 0x3A3B41) : .white)
                .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.5 : 0.14), radius: 4, y: 2)
        } else {
            PhRect().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                .shadow(color: Ph.shade.opacity(0.18), radius: 0, y: 1)
                .shadow(color: Ph.shade.opacity(0.12), radius: 2, y: 2)
        }
    }
}

/// Een spoor onder keuzeknoppen: een putje (Etiket) of een glazen capsule (Glas).
struct PhTrack: ViewModifier {
    func body(content: Content) -> some View {
        if Ph.isGlas { content.background(PhGlass(lifted: false)) } else { content.phWell() }
    }
}

/// Glas: het diepblauwe vlak van een handeling.
struct PhDeepBlue: View {
    var radius: CGFloat = 999

    var body: some View {
        let shape = PhRect(radius: radius)
        shape
            .fill(LinearGradient(colors: [Color(hex: 0x4F80F7), Color(hex: 0x3366EC), Color(hex: 0x2A57DB)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.5), Color(hex: 0xAAC6FF).opacity(0.7)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: Color(hex: 0x2450DC).opacity(0.32), radius: 7, y: 4)
    }
}

extension String {
    /// Kapitalen in Etiket, gewone tekst met een hoofdletter in Glas.
    var phCaps: String { Ph.caps(self) }
}

extension Text {
    /// Letterafstand voor kapitalen; in Glas (gewone tekst) geen.
    func phTracking(_ amount: CGFloat) -> Text { tracking(Ph.isGlas ? 0 : amount) }
}

extension View {
    func phTracking(_ amount: CGFloat) -> some View { tracking(Ph.isGlas ? 0 : amount) }
}

extension View {
    /// Een witte kaart met haarlijn die iets boven het papier ligt.
    /// De lijn onder een rij in een kaart. Glas: ingesprongen en net onder de rij, zodat `phFieldCard` de laatste
    /// wegknipt (anders staat er een losse lijn onder de kaart).
    func phRowLine() -> some View {
        overlay(alignment: .bottom) {
            Rectangle().fill(Ph.hair).frame(height: 1)
                .padding(.leading, Ph.isGlas ? 20 : 0)
                .offset(y: Ph.isGlas ? 1 : 0)
        }
    }

    /// Een kaart met `PhFieldRow`s: in Glas geknipt op de ronde hoeken, zonder lijn onder de laatste rij.
    func phFieldCard() -> some View {
        // 24: bij één regel van 48 hoog is de kaart een capsule.
        phNameScope().clipShape(PhRect(radius: Ph.isGlas ? 24 : 0)).phCard(radius: 24)
    }

    /// `radius` geldt in Glas (Etiket is rechthoekig): 18 voor een gewone kaart, groter voor een veld dat rond moet ogen.
    func phCard(border: Color? = nil, radius: CGFloat = PhSize.card) -> some View {
        Group {
            if Ph.isGlas {
                background(PhRect(radius: radius).fill(Ph.card)
                    .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.4 : 0.04), radius: 1, y: 1)
                    .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.35 : 0.06), radius: 10, y: 4))
                .overlay(PhRect(radius: radius).strokeBorder(border ?? Ph.shade.opacity(Ph.isDark ? 0.5 : 0.06),
                                                             lineWidth: border == nil ? 0.5 : 1))
            } else {
                etiketCard(border: border)
            }
        }
    }

    private func etiketCard(border: Color?) -> some View {
        background(
            Rectangle().fill(Ph.card)
                .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.4 : 0.04), radius: 0, y: 1)
                .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.35 : 0.05), radius: 5, y: 3)
        )
        .overlay(Rectangle().strokeBorder(border ?? Ph.line, lineWidth: 1))
    }

    /// Een kaart die naar voren komt: inktrand en een harde schaduw eronder (de geopende mail).
    func phRaisedCard() -> some View {
        Group {
            if Ph.isGlas {
                background(PhRect(radius: 24).fill(Ph.card)
                    .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.55 : 0.16), radius: 18, y: 12))
                .overlay(PhRect(radius: 24).strokeBorder(Ph.shade.opacity(Ph.isDark ? 0.5 : 0.06), lineWidth: 0.5))
            } else {
                etiketRaisedCard()
            }
        }
    }

    private func etiketRaisedCard() -> some View {
        background(
            Rectangle().fill(Ph.card)
                .background(Rectangle().fill(Ph.bar).offset(y: 3))
                .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.4 : 0.08), radius: 10, y: 8)
        )
        .overlay(Rectangle().strokeBorder(Ph.bar, lineWidth: 2))
    }

    /// Een putje: ligt in het papier (velden, sporen van keuzeknoppen, de band met sterren).
    func phWell(_ color: Color? = nil, radius: CGFloat = 22) -> some View {
        // Glas: een ruime ronding (een laag putje wordt vanzelf een capsule); Etiket is rechthoekig.
        background(PhRect(radius: radius).fill((color ?? Ph.well)
            .shadow(.inner(color: Ph.shade.opacity(Ph.isDark ? 0.55 : (Ph.isGlas ? 0.08 : 0.12)), radius: 1.5, y: 1))))
    }

    /// De achtergrond van een opstelscherm (`Ph.sheet`; buiten Glas het papier, in Donker met korrel).
    @ViewBuilder func phSheet() -> some View {
        if Ph.isGlas { background(Ph.sheet.ignoresSafeArea()) } else { phScreen() }
    }

    /// De achtergrond van elk scherm (in Donker met korrel).
    func phScreen() -> some View {
        background(PhPaper().ignoresSafeArea())
    }
}

/// Het papier: crème, of bruin met lichte korrel (Donker).
struct PhPaper: View {
    /// Als invoer, niet alleen gelezen in `body`: op de telefoon bleef het papier onder de tabbalk licht staan terwijl de
    /// knoppen erop al donker waren. Zo tekent het altijd opnieuw als wat erop ligt dat doet.
    var accent = PhThemeStore.shared.accent

    var body: some View {
        ZStack {
            Ph.paper
            if accent.isGlas { PhGrid(dark: accent.isDark) } else if accent.isDark { PhGrain() }
        }
    }
}

/// Glas: het raster op de grond, bovenin het sterkst (zoals op de Mac).
struct PhGrid: View {
    let dark: Bool

    var body: some View {
        Canvas { context, size in
            var path = Path()
            for x in stride(from: 0, through: size.width, by: 40) { path.addRect(CGRect(x: x, y: 0, width: 1, height: size.height)) }
            for y in stride(from: 0, through: size.height, by: 40) { path.addRect(CGRect(x: 0, y: y, width: size.width, height: 1)) }
            context.fill(path, with: .color(dark ? .white.opacity(0.05) : Color(hex: 0x14161E).opacity(0.075)))
        }
        .mask(RadialGradient(colors: [.black, .black.opacity(0)], center: UnitPoint(x: 0.5, y: 0.12),
                             startRadius: 60, endRadius: 520))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
        if Ph.isGlas {
            // De gewone hoogte (52 in Etiket) is in Glas die van een rij: 48.
            configuration.label
                .font(Ph.text(PhSize.body, .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: height == 52 ? PhSize.row : height)
                .background(PhDeepBlue(radius: Ph.buttonRadius(height)))
                .scaleEffect(pressed ? 1.03 : 1)
                .animation(PhMotion.press, value: pressed)
                .contentShape(PhRect(radius: Ph.buttonRadius(height)))
        } else {
            etiket(configuration.label, pressed: pressed)
        }
    }

    private func etiket(_ label: Configuration.Label, pressed: Bool) -> some View {
        label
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
        if Ph.isGlas {
            configuration.label
                .font(Ph.text(PhSize.body, .semibold))
                .foregroundStyle(tint ?? Ph.ink)
                .frame(maxWidth: .infinity, minHeight: height == 52 ? PhSize.row : height)
                .background(PhGlass(radius: Ph.buttonRadius(height)))
                .scaleEffect(configuration.isPressed ? 1.03 : 1)
                .animation(PhMotion.press, value: configuration.isPressed)
                .contentShape(PhRect(radius: Ph.buttonRadius(height)))
        } else {
            etiket(configuration)
        }
    }

    private func etiket(_ configuration: Configuration) -> some View {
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
        if Ph.isGlas {
            configuration.label
                .font(Ph.text(14, .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: height)
                .background(PhDeepBlue())
                .scaleEffect(configuration.isPressed ? 1.03 : 1)
                .animation(PhMotion.press, value: configuration.isPressed)
                .contentShape(Capsule())
        } else {
            etiket(configuration)
        }
    }

    private func etiket(_ configuration: Configuration) -> some View {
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
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        if Ph.isGlas {
            configuration.label
                // De gewone maat (44 in Etiket) is in Glas die van een rij: 48.
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(enabled ? Ph.ink : Ph.ink3)
                .frame(width: size == 44 ? PhSize.row : size, height: size == 44 ? PhSize.row : size)
                .background(PhGlass())
                .scaleEffect(configuration.isPressed ? 1.1 : 1)
                .animation(PhMotion.press, value: configuration.isPressed)
                .contentShape(Circle())
        } else {
            etiket(configuration)
        }
    }

    private func etiket(_ configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(enabled ? Ph.ink : Ph.ink3)
            .frame(width: size, height: size)
            .background(Rectangle().fill(configuration.isPressed ? Ph.band : Ph.card)
                .shadow(color: Ph.ink.opacity(0.08), radius: 0, y: 1)
                .shadow(color: Ph.ink.opacity(0.06), radius: 3, y: 2))
            .overlay(Rectangle().strokeBorder(Ph.edge, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

/// Glas, liggend: ruimte rechts naast de inhoud voor de ronde knop rechtsonder, zodat die geen gegevens afdekt.
/// (Staand is daar de hoogte voor: de knop zweeft onder de laatste regels.)
struct PhFabClearance: ViewModifier {
    @Environment(\.verticalSizeClass) private var verticalSize

    func body(content: Content) -> some View {
        content.padding(.trailing, Ph.isGlas && verticalSize == .compact ? 76 : 0)
    }
}

extension View {
    func phFabClearance() -> some View { modifier(PhFabClearance()) }
}

/// Een keuze in een keuzepaneel: de naam, of hij gekozen is, en wat een tik doet.
struct PhChoice: Identifiable {
    let id = UUID()
    var title: String
    var isOn: Bool
    /// Een kleurstip voor de naam (een agenda).
    var dot: Color? = nil
    var action: () -> Void
}

/// Het keuzepaneel van Glas, in plaats van een systeemmenu: per regel de naam met erachter een glazen vinkje; de hele
/// regel is de knop.
struct PhChoicePanel: View {
    let choices: [PhChoice]
    /// Blijft open na een tik (meer dan één keuze kan aan staan).
    var keepsOpen = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ForEach(choices) { choice in
                Button {
                    withAnimation(PhMotion.press) { choice.action() }
                    if !keepsOpen { dismiss() }
                } label: {
                    HStack(spacing: 10) {
                        if let dot = choice.dot { Circle().fill(dot).frame(width: 10, height: 10) }
                        Text(choice.title)
                            .font(.geist(PhSize.title, choice.isOn ? .semibold : .regular))
                            .foregroundStyle(Ph.ink)
                            .lineLimit(1)
                        Spacer(minLength: 24)
                        PhCheck(isOn: choice.isOn, size: 28)
                    }
                    .padding(.horizontal, 20)
                    .frame(height: PhSize.row + 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(choice.isOn ? .isSelected : [])
            }
        }
        .padding(.vertical, 8)
        .frame(minWidth: 250)
        .presentationCompactAdaptation(.popover)
    }
}

extension View {
    /// Hangt het keuzepaneel aan deze knop.
    func phChoices(isPresented: Binding<Bool>, keepsOpen: Bool = false,
                   _ choices: @escaping () -> [PhChoice]) -> some View {
        popover(isPresented: isPresented, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            PhChoicePanel(choices: choices(), keepsOpen: keepsOpen)
        }
    }
}

/// Een knop die één van een rij laat kiezen: in Glas het keuzepaneel, anders het systeemmenu.
struct PhPickButton<Label: View>: View {
    let choices: [PhChoice]
    @ViewBuilder let label: () -> Label
    @State private var open = false

    var body: some View {
        if Ph.isGlas {
            Button { open = true } label: { label() }
                .buttonStyle(.plain)
                .phChoices(isPresented: $open) { choices }
        } else {
            Menu {
                ForEach(choices) { choice in Button(choice.title, action: choice.action) }
            } label: { label() }
        }
    }
}

/// Glas: een knop met een eigen vlak die onder de vinger zwelt en terugveert.
struct PhSwellStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 1.08 : 1)
            .animation(PhMotion.press, value: configuration.isPressed)
    }
}

/// Glas: schuiven om iets bewust te starten of te stoppen (Slide to Confirm van liquidglass.onemorethink.dev). De baan
/// is inkt op 6%, de duim wit matglas; de opdracht staat gedimd rechts van de duim en er trekt een band licht overheen.
/// De duim trekt de vulling achter zich aan; aan het eind gaat hij af zonder los te laten, eerder loslaten veert terug.
struct PhSlideToConfirm: View {
    let label: String
    var icon = "chevron.right"
    /// De vulling achter de duim (oranje voor starten, inkt voor stoppen).
    var fill: Color = Ph.lime
    var height: CGFloat = PhSize.row
    var enabled = true
    let confirm: () -> Void

    @State private var offset: CGFloat = 0
    @State private var held = false
    @State private var done = false
    @State private var shine = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let inset: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            let thumb = height - inset * 2
            let travel = max(proxy.size.width - thumb - inset * 2, 1)
            let progress = min(max(offset / travel, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Ph.ink.opacity(0.06))
                Capsule().fill(fill)
                    .frame(width: offset + thumb + inset * 2)
                    .opacity(progress > 0.01 || done ? 1 : 0)
                Text(label)
                    .font(.geist(height >= 56 ? 16 : PhSize.body, .medium))
                    .foregroundStyle(Ph.ink3)
                    .overlay {
                        // De band licht die over de opdracht trekt.
                        if enabled, !reduceMotion {
                            Text(label)
                                .font(.geist(height >= 56 ? 16 : PhSize.body, .medium))
                                .foregroundStyle(Ph.ink)
                                .mask {
                                    GeometryReader { text in
                                        LinearGradient(colors: [.clear, .black, .clear], startPoint: .leading,
                                                       endPoint: .trailing)
                                            .frame(width: text.size.width * 0.5)
                                            .offset(x: shine ? text.size.width : -text.size.width * 0.5)
                                    }
                                }
                        }
                    }
                    .lineLimit(1)
                    .opacity(1 - Double(progress) * 2)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, thumb + inset * 2)
                    .padding(.trailing, inset * 2)
                Image(systemName: done ? "checkmark" : icon)
                    .font(.system(size: thumb * 0.38, weight: .semibold))
                    // De duim is altijd wit, dus het icoon altijd donker (ook in de donkere weergave).
                    .foregroundStyle(held || done ? fill : Color(hex: 0x141416))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: thumb, height: thumb)
                    .background(Circle().fill(.white.opacity(held ? 0.82 : 1))
                        .shadow(color: Ph.shade.opacity(0.24), radius: held ? 7 : 3, y: held ? 3 : 1.5))
                    .scaleEffect(held ? 1.06 : 1)
                    .offset(x: inset + offset)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard enabled, !done else { return }
                            if !held { withAnimation(PhMotion.press) { held = true } }
                            offset = min(max(value.translation.width, 0), travel)
                            // Het eind zelf bevestigt, zonder los te laten.
                            if offset >= travel { finish(travel) }
                        }
                        .onEnded { _ in
                            guard enabled, !done else { return }
                            if offset >= travel * 0.9 { finish(travel) } else {
                                withAnimation(PhMotion.press) { offset = 0; held = false }
                            }
                        })
            }
        }
        .frame(height: height)
        .opacity(enabled ? 1 : 0.6)
        .onAppear {
            withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) { shine = true }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if enabled { confirm() } }
    }

    private func finish(_ travel: CGFloat) {
        guard !done else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(PhMotion.press) { offset = travel; held = false; done = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            confirm()
            withAnimation(PhMotion.close) { offset = 0; done = false }
        }
    }
}

/// Glas: de ene handeling van een scherm als ronde blauwe knop met een icoon. Kan hij nog niet, dan is hij een
/// grijs putje (niet de blauwe knop doorzichtig gemaakt).
struct PhActionCircleStyle: ButtonStyle {
    var enabled = true
    var size: CGFloat = PhSize.row
    /// Het accent (oranje) in plaats van blauw: afvinken, zoals het rondje in de lijst.
    var accent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(enabled ? .white : Ph.ink3)
            .frame(width: size, height: size)
            .background {
                if !enabled {
                    Circle().fill(Ph.well)
                } else if accent {
                    Circle().fill(Ph.lime)
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                        .shadow(color: Ph.lime.opacity(0.35), radius: 7, y: 4)
                } else {
                    PhDeepBlue()
                }
            }
            .scaleEffect(configuration.isPressed ? 1.1 : 1)
            .animation(PhMotion.press, value: configuration.isPressed)
            .animation(.easeOut(duration: 0.2), value: enabled)
            .contentShape(Circle())
    }
}

/// Glas: de naam van een opstelscherm, bovenaan in het midden (met eventueel een getal eronder, zoals de duur).
struct PhSheetTitle: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(spacing: 1) {
            Text(title)
                .font(Ph.text(17, .semibold))
                .foregroundStyle(Ph.ink)
            if let detail {
                Text(detail)
                    .font(Ph.text(PhSize.caption, .medium))
                    .monospacedDigit()
                    .foregroundStyle(Ph.ink2)
                    .contentTransition(.numericText())
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Glas: de knoppen van een opstelscherm, onderaan bij de duim. Links een klein kruisje, rechts de ene handeling als
/// ronde blauwe knop (zonder `actionIcon` geen knop); `extra` staat daar links van (de microfoon).
struct PhSheetBar<Extra: View>: View {
    var closeIcon = "xmark"
    var closeLabel = "Annuleer"
    var actionIcon: String? = nil
    var actionLabel = ""
    var enabled = true
    var accent = false
    let close: () -> Void
    var action: () -> Void = {}
    @ViewBuilder var extra: () -> Extra
    @Environment(\.phInCover) private var inCover

    var body: some View {
        HStack(spacing: 8) {
            Button(action: close) {
                Image(systemName: closeIcon).font(.system(size: 15, weight: .semibold))
            }
            .buttonStyle(PhIconButtonStyle(size: 48))
            .accessibilityLabel(closeLabel)
            Spacer(minLength: 8)
            extra()
            if let actionIcon {
                Button(action: action) { Image(systemName: actionIcon) }
                    .buttonStyle(PhActionCircleStyle(enabled: enabled, accent: accent))
                    .disabled(!enabled)
                    .accessibilityLabel(actionLabel)
            }
        }
        // De knoppen lijnen met de kaarten erboven.
        .padding(.horizontal, PhSize.pad)
        .padding(.top, 10)
        // In een opstelscherm van de app loopt de kaart door tot de onderrand: zelf ruimte houden boven de thuisbalk.
        .padding(.bottom, inCover ? 22 : 8)
    }
}

extension PhSheetBar where Extra == EmptyView {
    init(closeIcon: String = "xmark", closeLabel: String = "Annuleer", actionIcon: String? = nil,
         actionLabel: String = "", enabled: Bool = true, accent: Bool = false,
         close: @escaping () -> Void, action: @escaping () -> Void = {}) {
        self.init(closeIcon: closeIcon, closeLabel: closeLabel, actionIcon: actionIcon, actionLabel: actionLabel,
                  enabled: enabled, accent: accent, close: close, action: action) { EmptyView() }
    }
}

/// De inhoud van een opstelscherm. Glas: zo hoog als hij is, zodat het scherm onderaan ligt, bij de duim; past hij
/// niet, dan schuift hij. Met `fills` (een schrijfvlak, zoals een mail) en buiten Glas vult hij de ruimte.
struct PhSheetBody<Content: View>: View {
    var fills = false
    @ViewBuilder var content: () -> Content
    /// nil tot de inhoud gemeten is; een lege inhoud is 0 hoog (dan geen schermvullend leeg vlak).
    @State private var height: CGFloat?
    /// Hoe hoog het schuifvlak nu is: wat de inhoud daarboven uitkomt past nog niet (zie `PhSheetFrame`).
    @State private var viewport: CGFloat = 0
    @State private var atTop = true

    var body: some View {
        if Ph.isGlas && !fills {
            ScrollView {
                content().phNameScope()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            // Altijd een stuitertje: zo voel je dat er niets meer onder zit.
            .scrollBounceBehavior(.always)
            .frame(maxHeight: height)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewport = $0 }
            .phFollowsCaret()
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y <= -geometry.contentInsets.top + 1
                    || geometry.contentSize.height <= geometry.containerSize.height
            } action: {
                atTop = $1
            }
            .preference(key: PhSheetOverflowKey.self, value: viewport > 0 ? max(0, (height ?? 0) - viewport) : 0)
            .preference(key: PhSheetAtTopKey.self, value: atTop)
        } else {
            ScrollView { content() }.phFollowsCaret()
        }
    }
}

extension View {
    /// Op het schuifvlak van een blad: een vak groeit mee met de tekst, en de regel waarop je typt blijft in beeld.
    func phFollowsCaret() -> some View {
        onReceive(NotificationCenter.default.publisher(for: UITextView.textDidChangeNotification)) { note in
            guard let field = note.object as? UITextView else { return }
            // Na de opmaakronde: dan is het vak gegroeid.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { field.phShowCaret() }
        }
        // Als het toetsenbord er staat: het hele vak, anders zit de onderkant achter de knoppen.
        .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextView else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if field.isFirstResponder { field.phShowCaret(whole: true) }
            }
        }
    }
}

private extension UITextView {
    /// Schuift het blad tot de cursor (of het hele vak, als dat past) in beeld staat, met de onderrand van zijn kaart
    /// erbij (30).
    func phShowCaret(whole: Bool = false) {
        guard let end = selectedTextRange?.end else { return }
        let caret = caretRect(for: end)
        var parent = superview
        while let view = parent, !(view is UIScrollView) { parent = view.superview }
        guard caret.maxY.isFinite, let sheet = parent as? UIScrollView else { return }
        sheet.layoutIfNeeded()
        let shown = whole && bounds.height + 60 < sheet.bounds.height ? bounds : caret
        sheet.scrollRectToVisible(convert(shown, to: sheet).insetBy(dx: 0, dy: -30), animated: true)
    }
}

/// De inhoud van een blad staat bovenaan (niet doorgeschoven): omlaag vegen sluit het blad dan (`PhFlipIn`).
struct PhSheetAtTopKey: PreferenceKey {
    static let defaultValue = true
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value && nextValue() }
}

/// Hoeveel van de inhoud van een opstelscherm nog niet past (dan moet het blad hoger).
private struct PhSheetOverflowKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct PhInCoverKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Het scherm staat in een opstelscherm van de app (`phFlipCover`), niet in een blad van iOS.
    var phInCover: Bool {
        get { self[PhInCoverKey.self] }
        set { self[PhInCoverKey.self] = newValue }
    }
}

private struct PhSheetFrame: ViewModifier {
    @Environment(\.phInCover) private var inCover
    /// De hoogte van de inhoud: zo hoog wordt een blad van iOS.
    @State private var height: CGFloat = 0
    @State private var overflow: CGFloat = 0
    @State private var detent: PresentationDetent = .medium

    /// Zo hoog als de inhoud nodig heeft: wat er nu staat plus wat nog niet past. Pas gezet als beide maten van
    /// dezelfde opmaakronde binnen zijn (anders telt een oude rest even dubbel en schiet het blad te hoog).
    @State private var needed: CGFloat = 0

    private func settle() {
        DispatchQueue.main.async {
            let value = (height + overflow).rounded(.up)
            guard value > 0, value != needed else { return }
            needed = value
            detent = .height(value)
        }
    }

    func body(content: Content) -> some View {
        // In een opstelscherm van de app is de kaart zelf zo hoog als de inhoud. Een blad van iOS krijgt die hoogte als
        // enige stand, zodat er geen leeg vlak boven de inhoud staat; de inhoud ligt onderaan. Zonder Groot: daar springt
        // iOS heen zodra het toetsenbord komt.
        if Ph.isGlas && !inCover {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    height = $0
                    settle()
                }
                .onPreferenceChange(PhSheetOverflowKey.self) {
                    overflow = $0
                    settle()
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .presentationDetents(needed > 0 ? [.height(needed)] : [.medium], selection: $detent)
                .presentationDragIndicator(.visible)
        } else {
            content
        }
    }
}

private struct PhDetents: ViewModifier {
    let detents: Set<PresentationDetent>

    func body(content: Content) -> some View {
        // Glas bepaalt de hoogte zelf (`phSheetFrame`).
        if Ph.isGlas { content } else { content.presentationDetents(detents) }
    }
}

extension View {
    /// Glas: de inhoud van een blad onderaan, bij de duim.
    func phSheetFrame() -> some View { modifier(PhSheetFrame()) }

    /// De standen van een blad buiten Glas (in Glas is het blad zo hoog als zijn inhoud).
    func phDetents(_ detents: Set<PresentationDetent>) -> some View { modifier(PhDetents(detents: detents)) }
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
    @Namespace private var lens

    /// Glas met één keuze: één lens die naar de nieuwe keuze glijdt (met meer tegelijk aan heeft elk vak zijn eigen).
    private var travels: Bool { Ph.isGlas && isOn == nil }

    var body: some View {
        // Elk vak zo breed als zijn tekst, de rest van de ruimte eerlijk verdeeld; een icoon (Alle) blijft smal.
        PhSegmentLayout(spacing: 3) {
            ForEach(items, id: \.value) { item in
                let on = isOn?(item.value) ?? (item.value == selection)
                Group {
                    if let onLongPress {
                        cell(item, on: on)
                            .onTapGesture { choose(item.value) }
                            .onLongPressGesture(minimumDuration: 0.5) {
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
        .background {
            if travels {
                Capsule().fill(Ph.isDark ? Color(hex: 0x3A3B41) : .white)
                    .shadow(color: Ph.shade.opacity(Ph.isDark ? 0.5 : 0.14), radius: 4, y: 2)
                    .matchedGeometryEffect(id: selection, in: lens, isSource: false)
            }
        }
        .padding(3)
        .background { if Ph.isGlas { PhGlass(lifted: false) } }
        .modifier(PhEtiketWell())
        .animation(travels ? PhMotion.slide : nil, value: selection)
    }

    private func choose(_ value: Value) {
        withAnimation(travels ? PhMotion.slide : .easeOut(duration: 0.15)) { selection = value }
    }

    private func cell(_ item: Item, on: Bool) -> some View {
        HStack(spacing: 5) {
            if let icon = item.icon {
                // Glas: zo breed als hoog, dan is de lens een rondje en geen staand ovaal.
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: Ph.isGlas ? height : 30)
                    .accessibilityLabel(item.title)
            } else {
                Text(Ph.isGlas ? item.title : item.title.uppercased())
                    .font(Ph.isGlas ? .geist(PhSize.label, .semibold) : Ph.text(11.5, .semibold))
                    .phTracking(1.3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if let count = item.count, count > 0 {
                Text("\(count)")
                    .font(Ph.text(10.5, .semibold))
                    .foregroundStyle(Ph.isGlas ? (on && !travels ? .white.opacity(0.85) : Ph.ink2)
                                               : (on ? Ph.onAccent : Ph.olive))
            }
        }
        // Glas, meer tegelijk te kiezen: wat aan staat is oranje met wit (één keuze: de witte lens).
        .foregroundStyle(Ph.isGlas ? (on ? (travels ? Ph.ink : .white) : Ph.ink2) : (on ? Ph.onAccent : Ph.ink2))
        .frame(maxWidth: .infinity, minHeight: height)
        .matchedGeometryEffect(id: item.value, in: lens, isSource: true)
        .background {
            if travels {
                EmptyView()
            } else if on && Ph.isGlas {
                Capsule().fill(Ph.lime)
                    .shadow(color: Ph.lime.opacity(0.35), radius: 4, y: 2)
            } else if on {
                Rectangle().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                    .shadow(color: Ph.ink.opacity(0.18), radius: 0, y: 1)
                    .shadow(color: Ph.ink.opacity(0.12), radius: 2, y: 2)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Het putje van een spoor in Etiket (in Glas ligt er een glazen capsule onder).
struct PhEtiketWell: ViewModifier {
    func body(content: Content) -> some View {
        if Ph.isGlas { content } else { content.phWell() }
    }
}

/// Een vierkant vinkje: limoen met inkt als het aan staat, anders een putje met inktrand.
struct PhCheck: View {
    let isOn: Bool
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            if Ph.isGlas {
                if isOn {
                    Circle().fill(Ph.lime).shadow(color: Ph.lime.opacity(0.4), radius: 3, y: 1)
                    Image(systemName: "checkmark").font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(.white)
                } else {
                    PhGlass(lifted: false)
                }
            } else if isOn {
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
        if Ph.isGlas {
            PhGlasSwitch(configuration: configuration)
        } else {
            etiket(configuration)
        }
    }

    private func etiket(_ configuration: Configuration) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { configuration.isOn.toggle() }
        } label: {
            HStack {
                configuration.label
                Spacer(minLength: 8)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    PhRect(radius: 99).fill((configuration.isOn ? Ph.lime : Ph.line)
                        .shadow(.inner(color: Ph.ink.opacity(0.25), radius: 1.5, y: 1)))
                    PhRect(radius: 99).fill(configuration.isOn && !Ph.isGlas ? Ph.bar : (Ph.isGlas ? .white : Ph.card))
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

/// Glas: de schakelaar. De knop zwelt onderweg op tot een brede lens en krimpt weer als hij aankomt (Switch).
private struct PhGlasSwitch: View {
    let configuration: ToggleStyleConfiguration
    @State private var crossing = false

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.1)) { crossing = true }
            withAnimation(PhMotion.slide) { configuration.isOn.toggle() }
            withAnimation(PhMotion.press.delay(0.14)) { crossing = false }
        } label: {
            HStack {
                configuration.label
                Spacer(minLength: 8)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill((configuration.isOn ? Ph.lime : Ph.line)
                        .shadow(.inner(color: Ph.ink.opacity(0.2), radius: 1.5, y: 1)))
                    Capsule().fill(.white.opacity(crossing ? 0.82 : 1))
                        .frame(width: crossing ? 30 : 22, height: crossing ? 26 : 22)
                        .shadow(color: .black.opacity(0.25), radius: crossing ? 4 : 1.5, y: 1)
                        .padding(crossing ? 1 : 3)
                }
                .frame(width: 48, height: 28)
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
    /// De naam precies zoals gegeven (een mailbox heet "gh", niet "Gh").
    var plain = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(plain && Ph.isGlas ? title : title.phCaps)
                .font(Ph.isGlas ? .geist(PhSize.label, .semibold) : Ph.text(11, .semibold))
                .phTracking(1.2)
                .foregroundStyle(isOn ? (Ph.isGlas ? .white : Ph.onAccent) : (Ph.isGlas ? Ph.ink2 : Ph.ink3))
                .padding(.horizontal, Ph.isGlas ? 14 : 12)
                .frame(minHeight: 40)
                .background {
                    if Ph.isGlas {
                        if isOn {
                            Capsule().fill(Ph.lime).shadow(color: Ph.lime.opacity(0.35), radius: 3, y: 1)
                        } else {
                            PhGlass(lifted: false)
                        }
                    } else if isOn {
                        Rectangle().fill(Ph.lime.shadow(.inner(color: .white.opacity(0.6), radius: 0, y: 1)))
                            .shadow(color: Ph.ink.opacity(0.18), radius: 0, y: 1)
                    } else {
                        Rectangle().fill(Ph.well.shadow(.inner(color: Ph.ink.opacity(0.12), radius: 1.5, y: 1.5)))
                    }
                }
                .overlay(Rectangle().strokeBorder(Ph.isGlas ? .clear : (isOn ? Ph.bar : Ph.line), lineWidth: 1))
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

    var body: some View {
        SenderLogo(address: showLogos && !isMe ? address : "", size: size) { initialsView }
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
    var size: CGFloat = 10

    var body: some View {
        Text(Ph.isGlas ? text.lowercased() : text.uppercased())
            .font(Ph.text(size, .semibold))
            .phTracking(1.2)
            .foregroundStyle(Ph.ink2)
            .padding(.horizontal, Ph.isGlas ? (size > 10 ? 9 : 7) : 5)
            .padding(.vertical, Ph.isGlas ? (size > 10 ? 3 : 1) : 2)
            .background(PhRect(radius: 99).fill(Ph.isGlas ? Ph.pill : Ph.band))
    }
}

extension EnvironmentValues {
    /// Hoe breed de kolom met veldnamen hier is.
    @Entry fileprivate var phNameWidth: CGFloat = 0
}

private struct PhNameWidth: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// De veldnamen hierbinnen krijgen één kolom, zo breed als de langste: elk veld begint er vlak achter en de velden lijnen
/// onder elkaar. Per kaart (`phFieldCard`), en op een blad over al zijn kaarten samen (`PhSheetBody`).
private struct PhNameScope: ViewModifier {
    @Environment(\.phNameWidth) private var outer
    @State private var longest: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.phNameWidth, max(outer, longest))
            .onPreferenceChange(PhNameWidth.self) { longest = $0 }
    }
}

private struct PhNameColumn: ViewModifier {
    @Environment(\.phNameWidth) private var width

    func body(content: Content) -> some View {
        content
            // Een lange naam (Onderwerp) telt niet mee: die duwt alleen zijn eigen veld op.
            .background(GeometryReader { geo in
                Color.clear.preference(key: PhNameWidth.self, value: geo.size.width < 64 ? geo.size.width : 0)
            })
            .frame(minWidth: width, alignment: .leading)
            .fixedSize()
    }
}

extension View {
    func phNameScope() -> some View { modifier(PhNameScope()) }

    /// Een veldnaam vóór zijn veld, in de kolom van `phNameScope`.
    func phNameColumn() -> some View { modifier(PhNameColumn()) }
}

/// Een veld met een naam ervoor, als regel in een witte kaart.
struct PhFieldRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 12) {
            PhFieldLabel(text: label).phNameColumn()
            content()
        }
        .padding(.horizontal, Ph.isGlas ? 20 : 14)
        .frame(minHeight: Ph.isGlas ? PhSize.row : 46)
        .phTapFocus()
        .phRowLine()
    }
}

/// Tikken waar dan ook in de regel (veldnaam, rand, lege ruimte) zet de cursor in het tekstveld van die regel.
private struct PhTapFocus: ViewModifier {
    @State private var probe = Probe()

    final class Probe {
        weak var view: UIView?

        @MainActor func focus() {
            guard let view, let window = view.window else { return }
            let row = view.convert(view.bounds, to: window)
            func field(in parent: UIView) -> UIView? {
                for child in parent.subviews where !child.isHidden {
                    if child is UITextField || (child as? UITextView)?.isEditable == true,
                       row.contains(child.convert(CGPoint(x: child.bounds.midX, y: child.bounds.midY), to: window)) {
                        return child
                    }
                    if let found = field(in: child) { return found }
                }
                return nil
            }
            field(in: window)?.becomeFirstResponder()
        }
    }

    struct Marker: UIViewRepresentable {
        let probe: Probe
        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            probe.view = view
            return view
        }
        func updateUIView(_ view: UIView, context: Context) {}
    }

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .background(Marker(probe: probe))
            .onTapGesture { probe.focus() }
    }
}

extension View {
    /// Zet dit op de regel of het vak rond een tekstveld, ná de opvulling: het hele vlak zet de cursor.
    func phTapFocus() -> some View { modifier(PhTapFocus()) }
}

/// De naam van een veld, links in de regel. Glas: 14 punts medium (het opschrift van een veld op de site).
struct PhFieldLabel: View {
    let text: String

    var body: some View {
        Group {
            if Ph.isGlas {
                Text(text).font(.geist(PhSize.label, .medium)).foregroundStyle(Ph.ink2).lineLimit(1)
            } else {
                PhCaps(text: text, size: 11)
            }
        }
        .fixedSize()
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
    case limoen, blauw, donker, glas, glasDonker

    var title: String {
        switch self {
        case .limoen: "Limoen"
        case .blauw: "Blauw"
        case .donker: "Donker"
        case .glas: "Glas"
        case .glasDonker: "Glas donker"
        }
    }

    /// Donker: bruin met korrel en oranje (bord "Donker" op het canvas). Glas donker: bijna zwart.
    var isDark: Bool { self == .donker || self == .glasDonker }
    /// Glas (canvas "Werkbank iOS", pagina Glas): geen Etiket maar de glazen stijl van de Mac.
    var isGlas: Bool { self == .glas || self == .glasDonker }

    var accent: Color {
        switch self {
        case .limoen: Color(hex: 0xD4FF1E)
        case .blauw: Color(hex: 0x2EC5FF)
        case .donker: Color(hex: 0xFF6A01)
        case .glas: Color(hex: 0xFF6900)
        case .glasDonker: Color(hex: 0xFF7A1F)
        }
    }

    /// Het accent als tekst of lijn op het papier (op licht donker, op bruin het oranje zelf).
    var dark: Color {
        switch self {
        case .limoen: Color(hex: 0x4F5E00)
        case .blauw: Color(hex: 0x004E73)
        case .donker: Color(hex: 0xFF6A01)
        case .glas: Color(hex: 0x2A57DB)
        case .glasDonker: Color(hex: 0x8AA8FF)
        }
    }

    var chosen: Color {
        switch self {
        case .limoen: Color(hex: 0xF3F6E4)
        case .blauw: Color(hex: 0xE4F5FC)
        case .donker: Color(hex: 0x33261A)
        // Glas: wat gekozen is krijgt een zweem van het accent (oranje), niet van blauw.
        case .glas: Color(hex: 0xFFF1E6)
        case .glasDonker: Color(hex: 0x33261A)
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
    /// Het icoon dat in Voorkeuren gekozen is ("" is Glas, het gewone icoon van de app).
    static let iconKey = "phone.icon"

    /// De kleur uit Voorkeuren, voor licht (Limoen of Blauw). Donker is geen keuze meer: dat komt vanzelf met het
    /// systeem; een oude keuze Donker wordt Limoen.
    private(set) var chosen: PhAccent = PhThemeStore.lightChoice(UserDefaults.standard.string(forKey: PhThemeStore.key))
    /// Meteen goed bij het starten: anders wisselt het thema midden in het opbouwen van het eerste beeld.
    private(set) var systemDark = UITraitCollection.current.userInterfaceStyle == .dark
    @ObservationIgnored private var poll: Timer?

    /// De kleuren om uit te kiezen (voor licht).
    static let lightChoices: [PhAccent] = [.limoen, .blauw, .glas]

    private static func lightChoice(_ raw: String?) -> PhAccent {
        let accent = PhAccent(rawValue: raw ?? "") ?? .limoen
        return lightChoices.contains(accent) ? accent : .limoen
    }

    var accent: PhAccent { systemDark ? (chosen.isGlas ? .glasDonker : .donker) : chosen }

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
    /// het Bedieningspaneel) en elke seconde zolang de app open staat (het scherm meldt een wissel niet,
    /// `registerForTraitChanges` bestaat niet voor `UIScreen`). Bij het openen loopt het scherm soms nog achter: met elke
    /// halve minuut bleef de app dan zo lang licht terwijl iOS al donker was.
    @MainActor
    func followSystem() {
        readSystem()
        if poll == nil {
            poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard UIApplication.shared.applicationState == .active else { return }
                    PhThemeStore.shared.readSystem()
                }
            }
        }
        applyIcon()
    }

    @MainActor
    private func readSystem() {
        guard let screen = PhFold.window?.windowScene?.screen else { return }
        let dark = screen.traitCollection.userInterfaceStyle == .dark
        if dark != systemDark { systemDark = dark }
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
