import AppKit
import SwiftUI

// Het mailpaneel zoals elk thema het tekent: kop, mailboxtabs en mailrijen.

/// Titel in de kop van het mailpaneel (de knoppen rechts blijven van het paneel zelf).
struct MailHeaderTitle: View {
    let title: String
    let unread: Int
    /// Aantal mails in de lijst (Tischsuper: "12 / 48").
    var total = 0
    /// Naam van de getoonde mailbox (Drukproef: "in Support.").
    var mailbox = ""
    /// Etiket: grootte van de titel (de mailmodus: 43, zodat de hoofdletters zo hoog zijn als de knopjes ernaast).
    var etiketSize: CGFloat = 32

    var body: some View {
        switch ThemeStore.shared.look {
        case .wandklok:
            // Groot en vet zoals het horlogeblad, met een productcode in kapitalen eronder.
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.werk(size: 22, weight: .bold))
                    .kerning(-0.6)
                    .foregroundStyle(ThingsColor.textPrimary)
                Text("\(mailbox.uppercased()) · \(unread) ONGELEZEN")
                    .font(.werk(size: 10))
                    .tracking(0.6)
                    .monospacedDigit()
                    .foregroundStyle(ThingsColor.textSecondary)
            }
        case .tischsuper:
            // De datum groot en dun, zoals het jaartal op de RT 20-pagina; rechts de teller zoals 01 / 08.
            HStack(alignment: .bottom, spacing: 10) {
                Text(Date.now.formatted(.dateTime.day()))
                    .font(.werk(size: 52, weight: .ultraLight))
                    .tracking(-2)
                    .monospacedDigit()
                    .foregroundStyle(ThingsColor.textPrimary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "nl_NL"))))
                        .font(.werk(size: 12))
                        .foregroundStyle(ThingsColor.textPrimary)
                    Text(Date.now.formatted(.dateTime.month(.wide).locale(Locale(identifier: "nl_NL"))))
                        .font(.werk(size: 11))
                        .foregroundStyle(ThingsColor.textSecondary)
                }
                .padding(.bottom, 4)
                Spacer(minLength: 6)
                ThemeParts.counter(unread, total)
                    .padding(.bottom, 4)
            }
        case .drukproef:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(title.uppercased()).font(.werk(size: 11, weight: .medium)).foregroundStyle(ThingsColor.textPrimary)
                    Text("ONGELEZEN (N°\(String(format: "%02d", unread)))").font(.werk(size: 11)).foregroundStyle(ThingsColor.textSecondary)
                }
                // Een kop in drie kleuren zoals op de poster.
                (Text(DutchNumber.word(unread)).foregroundColor(ThingsColor.textPrimary)
                    + Text(" nieuw -").foregroundColor(ThingsColor.today)
                    + Text("\nin \(mailbox).").foregroundColor(ThingsColor.textSecondary))
                    .font(.werk(size: 26, weight: .medium))
                    .kerning(-1.4)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
        case .rekenmachine:
            // Het aantal ongelezen op een klein lcd-schermpje, zoals het geheugen van de rekenmachine.
            HStack(spacing: 8) {
                Text(title.uppercased()).font(.werk(size: 10)).tracking(1).foregroundStyle(ThingsColor.textSecondary)
                LCDPanel(radius: 6) {
                    LCDDigits(text: "\(unread)", size: 12)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                }
                .fixedSize()
                .accessibilityLabel("\(unread) ongelezen")
            }
        case .principes:
            // Twee koppen naast elkaar met elk een regel erboven, zoals de affiche.
            HStack(alignment: .top, spacing: 14) {
                RuledHeading(text: title)
                VStack(alignment: .leading, spacing: 8) {
                    Rectangle().fill(ThemeParts.rule).frame(height: 2)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(unread)").font(.werk(size: 15, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(ThingsColor.textPrimary)
                        Text("ongelezen").font(.werk(size: 11)).foregroundStyle(ThingsColor.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .karmijn:
            // Label erboven, dan groot en rood "INBOX" zoals de kop van de affiche.
            VStack(alignment: .leading, spacing: 3) {
                KarmijnLabel(text: "\(title) / \(unread) ongelezen")
                Text("INBOX")
                    .font(.werkDisplay(size: 40))
                    .foregroundStyle(ThingsColor.today)
                    .displayTight(40)
            }
        case .spark:
            HStack(spacing: 9) {
                Image(systemName: "chevron.down")
                    .font(.werk(size: 8, weight: .bold))
                    .foregroundStyle(ThingsColor.textSecondary)
                Image(systemName: "tray")
                    .font(.werk(size: 13, weight: .medium))
                Text("INBOX").font(.werk(size: 12, weight: .medium)).tracking(0.3)
            }
            .foregroundStyle(ThingsColor.textPrimary)
        case .telemetrie:
            // De titel in oranje smalle kapitalen, eronder de mailbox en het aantal ongelezen als uitlezing.
            VStack(alignment: .leading, spacing: 3) {
                Text(title.uppercased())
                    .font(.werkNumbers(size: 22, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(ThingsColor.today)
                HStack(spacing: 6) {
                    HUDLabel(text: mailbox)
                    HUDDiamond(size: 6, color: unread > 0 ? ThingsColor.running : ThingsColor.textTertiary)
                    HUDLabel(text: "\(unread) ongelezen", color: unread > 0 ? ThingsColor.textPrimary : ThingsColor.textSecondary)
                }
            }
        case .viertakt:
            // Zoals "V8 · Four-Stroke": een rood streepje erboven, de titel met een rode punt en het aantal ongelezen.
            VStack(alignment: .leading, spacing: 5) {
                Rectangle().fill(ThingsColor.today).frame(width: 26, height: 3)
                (Text(title) + Text(" · ").foregroundColor(ThingsColor.today) + Text("\(unread)"))
                    .font(.werk(size: 22, weight: .semibold))
                    .kerning(-0.6)
                    .monospacedDigit()
                    .foregroundStyle(ThingsColor.textPrimary)
                EngineLabel(text: "\(mailbox) · ongelezen")
            }
        case .puls:
            // Vet, met het aantal ongelezen groot en blauw erachter.
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title)
                    .font(.werk(size: 20, weight: .bold))
                    .kerning(-0.3)
                    .foregroundStyle(ThingsColor.textPrimary)
                PulsValue(value: "\(unread)", unit: "ONGELEZEN", size: 18, color: Puls.blauw.big)
            }
        case .etiket:
            // "—— 3 ONGELEZEN" en de naam groot in smalle kapitalen.
            VStack(alignment: .leading, spacing: 5) {
                EtiketEyebrow(text: "\(unread) ongelezen")
                Text(title.uppercased()).font(.werkPoster(size: etiketSize)).foregroundStyle(ThingsColor.textPrimary)
            }
            .lineLimit(1)
        case .diskette:
            // De naam in de schreefletter en het aantal ongelezen cursief in oranje erachter.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.werkTitle(size: 26)).foregroundStyle(ThingsColor.textPrimary)
                Text("\(unread)").font(.werkTitle(size: 26, italic: true)).foregroundStyle(ThingsColor.today)
                DisketteLabel(text: "ongelezen")
            }
            .lineLimit(1)
        case .glas:
            // Zoals de kolomkoppen van het bord, iets kleiner.
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.geist(30, .semibold)).tracking(-1).foregroundStyle(ThingsColor.textPrimary)
                Text("\(unread) ongelezen").font(.geist(12, .medium)).monospacedDigit().foregroundStyle(ThingsColor.textSecondary)
            }
        case .sneeuwwitje, .standaard:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.werk(size: 15, weight: .semibold)).foregroundStyle(ThingsColor.textPrimary)
                Text("\(unread) ongelezen").font(.werk(size: 11)).monospacedDigit().foregroundStyle(ThingsColor.textSecondary)
            }
        }
    }
}

/// Glas: een knop in de mail zoals de rest van Glas, op een vlak met kleur `surface` (`ThemeStore.rgb`). Met `width`
/// een rond icoon, anders icoon en tekst; `tinted` is getint glas in het accent.
struct MailGlassButton<Label: View>: View {
    var surface: SIMD3<Double>
    var tinted = false
    var height: CGFloat = 28
    var width: CGFloat? = nil
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        GlassHost(material: tinted ? .tinted(ThemeStore.shared.rgb(.accent)) : .clear(tint: 0.6), height: height, width: width,
                  action: action) { _ in
            label
                .labelStyle(.titleAndIcon)
                .font(.werk(size: 12, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, width == nil ? (height * 0.45).rounded() : 0)
                .foregroundStyle(tinted ? ThingsColor.onAccent : ThingsColor.textPrimary)
        }
        .glassSurface(surface)
    }
}

/// Eén mailbox in de tabs bovenin.
struct MailboxTab: View {
    let title: String
    let isOn: Bool
    var color: Color = .clear
    var count: Int?
    /// Zo breed als de naam (de werkbalk van de mailmodus) in plaats van de breedte te delen (het Mail-paneel).
    var fitsContent = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder var body: some View {
        if ThemeStore.shared.look == .glas {
            // Glas: aan getint in het accent, uit helder glas.
            MailGlassButton(surface: ThemeStore.shared.rgb(.mailHeader), tinted: isOn, height: 26, action: action) {
                Text(title)
            }
        } else {
            Button(action: action) {
                label
                    .lineLimit(1)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var label: some View {
        switch ThemeStore.shared.look {
        case .wandklok, .sneeuwwitje:
            HStack(spacing: 6) {
                // Sneeuwwitje: een houten streepje bij de gekozen mailbox.
                if isOn && ThemeStore.shared.look == .sneeuwwitje {
                    RoundedRectangle(cornerRadius: 1.5).fill(ThemeParts.elm).frame(width: 3, height: 12)
                }
                name(size: 11, on: .semibold, off: .regular)
                    .foregroundStyle(isOn ? ThingsColor.textPrimary : ThingsColor.textSecondary)
            }
                .padding(.horizontal, fitsContent ? 0 : 8)
                .tabWidth(fitsContent)
                .padding(.vertical, 5)
                .background {
                    if isOn {
                        Capsule().fill(ThingsColor.cardBackground)
                            .shadow(color: ThingsColor.cardShadow, radius: 4, y: 2)
                    }
                }
        case .tischsuper:
            if fitsContent {
                // Op het hout van de mailmodus: een leesbaar knopje, gekozen oranje.
                name(size: 12, on: .semibold, off: .medium)
                    .foregroundStyle(isOn ? Color(hex: 0x1C1C1C) : ThemeParts.creme)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(isOn ? ThemeParts.orange : Color.black.opacity(0.3)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(isOn ? 0 : 0.16), lineWidth: 1))
            } else {
                // Een pianotoets van de platenspeler met het label eronder; de gekozen mailbox is oranje.
                PianoKey(title: title, fill: isOn ? ThemeParts.orange : Color(hex: 0x303030),
                         ink: isOn ? ThingsColor.textPrimary : ThingsColor.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        case .principes:
            name(size: 11, on: .medium, off: .regular)
                .foregroundStyle(isOn ? Color.white : ThingsColor.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(isOn ? ThingsColor.accent : .clear))
                .overlay(Capsule().strokeBorder(isOn ? Color.clear : ThingsColor.separator, lineWidth: 1))
        case .rekenmachine:
            Text(title)
                .font(.werk(size: 11))
                .foregroundStyle(ThingsColor.textPrimary)
                .padding(.horizontal, fitsContent ? 0 : 8)
                .tabWidth(fitsContent)
                .padding(.vertical, 7)
                .background {
                    if isOn {
                        Capsule().fill(Color.black.opacity(scheme == .dark ? 0.35 : 0.08))
                            .overlay(Capsule().stroke(Color.black.opacity(0.3), lineWidth: 2).blur(radius: 1.5)
                                .offset(y: 1).mask(Capsule()))
                    } else {
                        Capsule().fill(ThingsColor.cardBackground)
                            .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.15), radius: 1.5, y: 1)
                    }
                }
        case .drukproef:
            name(size: 16, on: .medium, off: .regular)
                .tracking(-0.5)
                .foregroundStyle(isOn ? ThingsColor.textPrimary : ThingsColor.textSecondary)
        case .spark:
            // Een rij in de donkerblauwe kop: kleurstreepje, naam en teller.
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3, height: 15)
                Text(title).font(.werk(size: 12.5))
                Spacer(minLength: 4)
                if let count, count > 0 { CountBadge(count: count) }
            }
            .foregroundStyle(ThingsColor.textPrimary)
            .padding(.leading, 24)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isOn ? Color.white.opacity(0.1) : .clear))
        case .karmijn:
            // Kapitalen; de gekozen mailbox krijgt een rode lijn eronder.
            KarmijnLabel(text: title, color: isOn ? ThingsColor.textPrimary : ThingsColor.textSecondary, size: 11)
                .padding(.bottom, 3)
                .overlay(alignment: .bottom) {
                    if isOn { Rectangle().fill(ThemeParts.karmijn).frame(height: 1) }
                }
        case .telemetrie:
            // Kapitalen; de gekozen mailbox oranje tussen zoekerhoekjes.
            HUDLabel(text: title, color: isOn ? ThingsColor.running : ThingsColor.textSecondary, size: 10.5)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .overlay {
                    if isOn { CornerBrackets(length: 5).stroke(ThingsColor.running, lineWidth: 1) }
                }
        case .viertakt:
            EngineChip(text: title, style: isOn ? .selected : .plain)
        case .puls:
            // Een gesegmenteerde keuze: de gekozen mailbox als verhoogd vlakje op het grijze spoor.
            Text(title)
                .font(.werk(size: 12, weight: .semibold))
                .foregroundStyle(isOn ? ThingsColor.textPrimary : ThingsColor.textSecondary)
                .padding(.horizontal, fitsContent ? 0 : 8)
                .tabWidth(fitsContent)
                .padding(.vertical, 5)
                .background {
                    if isOn {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Puls.segment)
                            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.12), radius: 1.5, y: 1)
                    }
                }
        case .diskette:
            DisketteChip(text: title, isOn: isOn)
        case .etiket:
            // Kleine kapitalen; de gekozen mailbox op een limoen vlak.
            Text(title.uppercased())
                .font(.werk(size: 11, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(isOn ? Etiket.ink : ThingsColor.textSecondary)
                .padding(.horizontal, 8)
                .tabWidth(fitsContent, padding: 4)
                .padding(.vertical, 5)
                .background(Rectangle().fill(isOn ? Etiket.lime : Color.clear))
        case .glas, .standaard:
            name(size: 11.5, on: .semibold, off: .regular)
                .foregroundStyle(isOn ? Color.white : ThingsColor.textSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(isOn ? ThingsColor.accent : Color.clear))
        }
    }

    /// De naam, altijd zo breed als hij gekozen (vetter) is: kiezen laat de knoppen ernaast niet verschuiven.
    private func name(size: CGFloat, on: Font.Weight, off: Font.Weight) -> some View {
        ZStack {
            Text(title).font(.werk(size: size, weight: on)).hidden()
            Text(title).font(.werk(size: size, weight: isOn ? on : off))
        }
    }
}

private extension View {
    /// Een mailboxtab: in het paneel delen de tabs de breedte, in de werkbalk zo breed als de naam met ruimte ernaast.
    @ViewBuilder func tabWidth(_ fitsContent: Bool, padding: CGFloat = 12) -> some View {
        if fitsContent {
            self.padding(.horizontal, padding)
        } else {
            self.frame(maxWidth: .infinity)
        }
    }
}

/// Vooraan een rij in de maillijst: het logo van de website achter het domein van de afzender, anders de initialen
/// in de vorm van het thema (freemail-adressen en sites zonder bruikbaar icoon houden de initialen).
struct MailSenderIcon: View {
    let name: String
    let address: String
    var size: CGFloat = 30

    @State private var logo: NSImage?

    private var key: String { "sender:" + address }

    var body: some View {
        let look = ThemeStore.shared.look
        // Karmijn: recht, zoals de rest van dat thema; elders rond.
        let shape = RoundedRectangle(cornerRadius: look == .karmijn ? 0 : size / 2, style: .continuous)
        Group {
            if let logo = logo ?? DecodedLogos.image(for: key) {
                shape.fill(look == .karmijn ? ThemeParts.creme : Color.white)
                    .overlay(Image(nsImage: logo).resizable().interpolation(.high).scaledToFit().padding(size * 0.14))
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(ThingsColor.separator, lineWidth: 1))
            } else {
                Text(MailLook.initials(name))
                    .font(.werk(size: 11, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                    .frame(width: size, height: size)
                    .background {
                        switch look {
                        case .rekenmachine: RoundKey()
                        case .karmijn: shape.strokeBorder(ThingsColor.separator, lineWidth: 1)
                        default: shape.fill(ThingsColor.tagBackground)
                        }
                    }
            }
        }
        .frame(width: size, height: size)
        .task(id: address) {
            if let cached = DecodedLogos.image(for: key) {
                logo = cached
                return
            }
            logo = nil
            guard !address.isEmpty, let data = await SenderLogoService.shared.logo(forAddress: address) else { return }
            logo = DecodedLogos.image(from: data, for: key)
        }
        .accessibilityHidden(true)
    }
}

enum MailLook {
    /// Rijen als losse kaartjes (gekozen rij als witte kaart) in plaats van rijen met haarlijnen.
    static var cardRows: Bool {
        switch ThemeStore.shared.look {
        case .wandklok, .tischsuper, .sneeuwwitje, .rekenmachine, .viertakt, .puls: true
        default: false
        }
    }

    static var unreadDot: Color {
        switch ThemeStore.shared.look {
        case .standaard, .principes: ThingsColor.accent
        case .drukproef, .rekenmachine: ThingsColor.today
        case .puls: Puls.blauw.solid
        default: ThingsColor.running
        }
    }

    /// Een afzender die een machine is (noreply, notificaties): Spark toont dan een belletje in plaats van een persoontje.
    static func isNotification(_ address: String?) -> Bool {
        guard let local = address?.lowercased().split(separator: "@").first else { return false }
        return ["noreply", "no-reply", "donotreply", "do-not-reply", "notification", "notify", "alert", "mailer-daemon",
                "bounce", "newsletter"].contains { local.contains($0) }
    }

    static func initials(_ name: String) -> String {
        firstLetters(withoutNote(name).split(whereSeparator: { $0 == " " || $0 == "." || $0 == "@" }).prefix(2).map(String.init),
                     else: name)
    }

    /// Een naam zonder wat tussen haakjes staat ("Lonneke (alice)" → "Lonneke"): dat is een aantekening, geen naam.
    static func withoutNote(_ name: String) -> String {
        name.replacingOccurrences(of: #"\([^)]*\)?"#, with: " ", options: .regularExpression)
    }

    /// De eerste letter of cijfer van elk woord, zonder leestekens ("(Agent" geeft geen "(").
    static func firstLetters(_ words: [String], else name: String) -> String {
        let letters = words.compactMap { $0.first { $0.isLetter || $0.isNumber }.map(String.init) }.joined()
        return (letters.isEmpty ? String(name.prefix(1)) : letters).uppercased()
    }
}

/// Segmenten naast elkaar die samen de breedte vullen: elk zo breed als zijn inhoud, wat over is gelijk verdeeld. Past
/// het niet, dan krimpen ze naar verhouding (de langste namen worden het eerst afgekort).
struct SegmentRow: Layout {
    var spacing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: proposal.width ?? natural, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let ideals = subviews.map { $0.sizeThatFits(.unspecified).width }
        let natural = ideals.reduce(0, +)
        let available = max(0, bounds.width - spacing * CGFloat(subviews.count - 1))
        let extra = (available - natural) / CGFloat(subviews.count)
        var x = bounds.minX
        for (index, subview) in subviews.enumerated() {
            let width = extra >= 0 ? ideals[index] + extra : ideals[index] * available / max(1, natural)
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                          proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}
