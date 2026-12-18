import SwiftUI
import WerkbankCore

/// Eén onderdeel in de banen: een blok (index in de lijst van zijn baan), een voorstel of iets gekopieerds.
enum TimelineItem: Hashable {
    case block(TimelineLane, Int)
    case proposal(Int)
    case clip(Int)
}

/// Waar een onderdeel getekend is (in het vlak van zijn baan) en wat de muis erover laat zien.
struct TimelineHit {
    enum Look { case block(bg: Color, fg: Color), away, proposal, clip(Color), dot(Color) }
    let item: TimelineItem
    let rect: CGRect
    let text: String
    let look: Look
}

/// Wat er getekend is, per baan: de banen schrijven het bij het tekenen, de muis zoekt erin. Zo klopt een klik altijd
/// met wat er staat, ook bij stippen en ingekorte afspraken.
@MainActor final class TimelineHitMap {
    static let space = "tijdlijnbanen"
    var lanes: [TimelineLane: CGRect] = [:]
    var hits: [TimelineLane: [TimelineHit]] = [:]

    /// Wat bovenaan ligt op `point` (in het vlak van alle banen), met de plek van zijn baan.
    func hit(at point: CGPoint) -> (hit: TimelineHit, lane: CGRect)? {
        guard let (lane, frame) = lanes.first(where: { $0.value.contains(point) }) else { return nil }
        let local = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
        guard let hit = hits[lane]?.last(where: { $0.rect.insetBy(dx: -2, dy: -2).contains(local) }) else { return nil }
        return (hit, frame)
    }

    /// Een baan die verdwijnt (apps dicht, rechtop gezet) mag geen klik meer vangen met zijn oude plek.
    func keep(_ shown: [TimelineLane]) {
        lanes = lanes.filter { shown.contains($0.key) }
        hits = hits.filter { shown.contains($0.key) }
    }
}

/// De banen van de tijdlijn, getekend in een Canvas: een dag heeft honderden vensterblokken. Tekent alleen opnieuw als
/// de dag, de zoomstand, de richting of wat aangeklikt is verandert, niet als het tijdstip of de muis beweegt.
struct TimelineLanes: View, Equatable {
    static let thickness: CGFloat = 34

    let model: TimelineModel
    let lanes: [TimelineLane]
    let range: ClosedRange<Date>
    let vertical: Bool
    /// Alleen in het hoofdvenster: daar zijn de onderdelen aan te wijzen en aan te klikken.
    var hitMap: TimelineHitMap? = nil
    var selection: TimelineItem? = nil

    static func == (lhs: TimelineLanes, rhs: TimelineLanes) -> Bool {
        lhs.model.revision == rhs.model.revision && lhs.lanes == rhs.lanes && lhs.range == rhs.range
            && lhs.vertical == rhs.vertical && lhs.selection == rhs.selection
    }

    var body: some View {
        Group {
            if vertical {
                GeometryReader { geo in
                    let widths = TimelineWindow.widths(lanes.map(\.weight), total: geo.size.width - CGFloat(lanes.count - 1) * 6)
                    HStack(spacing: 6) {
                        ForEach(Array(lanes.enumerated()), id: \.element) { index, lane in
                            canvas(lane).frame(width: widths[index])
                        }
                    }
                }
            } else {
                VStack(spacing: 6) {
                    ForEach(lanes, id: \.self) { lane in
                        if lane == .more {
                            Color.clear.frame(height: lane.height)
                        } else {
                            canvas(lane).frame(height: lane.height)
                        }
                    }
                }
            }
        }
        .onChange(of: lanes, initial: true) { hitMap?.keep(lanes) }
    }

    private func canvas(_ lane: TimelineLane) -> some View {
        Canvas { context, size in
            let track = Path(roundedRect: CGRect(origin: .zero, size: size),
                             cornerRadius: vertical ? min(18, size.width / 2) : size.height / 2, style: .continuous)
            context.fill(track, with: .color(ThingsColor.textPrimary.opacity(0.035)))
            context.clip(to: track)
            var hits: [TimelineHit] = []
            switch lane {
            case .windows: draw(model.windows, lane: lane, in: &context, size: size, hits: &hits, showsInput: true)
            case .app(let name): draw(model.appBlocks[name] ?? [], lane: lane, in: &context, size: size, hits: &hits, showsInput: true)
            case .more: break
            case .teamViewer: draw(model.teamViewer, lane: lane, in: &context, size: size, hits: &hits)
            case .calls: draw(model.calls, lane: lane, in: &context, size: size, hits: &hits)
            case .agenda: draw(model.agenda, lane: lane, in: &context, size: size, hits: &hits)
            case .written:
                draw(model.written, lane: lane, in: &context, size: size, hits: &hits)
                drawProposals(in: &context, size: size, hits: &hits)
            case .clips: drawClips(in: &context, size: size, hits: &hits)
            }
            // Wat aangeklikt is: een oranje rand.
            if let selection, let hit = hits.last(where: { $0.item == selection }) {
                let ring: Path = if case .dot = hit.look { Path(ellipseIn: hit.rect.insetBy(dx: -2.5, dy: -2.5)) }
                    else { shape(hit.rect.insetBy(dx: -1, dy: -1)) }
                context.stroke(ring, with: .color(ThingsColor.accent), lineWidth: 2)
            }
            hitMap?.hits[lane] = hits
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(TimelineHitMap.space)) } action: { frame in
            hitMap?.lanes[lane] = frame
        }
        .accessibilityLabel(lane.title)
    }

    // MARK: Plaats

    private var span: TimeInterval { range.upperBound.timeIntervalSince(range.lowerBound) }

    private func offset(_ date: Date, _ size: CGSize) -> CGFloat {
        CGFloat(date.timeIntervalSince(range.lowerBound) / span) * (vertical ? size.height : size.width)
    }

    /// Het vak van een blok: over de lengte van de tijd, 3 pt van de rand van de baan.
    private func rect(_ from: Date, _ to: Date, _ size: CGSize) -> CGRect {
        let a = offset(from, size), b = max(offset(to, size), a + 2)
        return vertical ? CGRect(x: 3, y: a, width: size.width - 6, height: b - a)
            : CGRect(x: a, y: 3, width: b - a, height: size.height - 6)
    }

    private func shape(_ rect: CGRect) -> Path {
        let radius = vertical ? min(12, rect.width / 2, rect.height / 2) : min(rect.height, rect.width) / 2
        return Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
    }

    // MARK: Blokken

    private func draw(_ blocks: [TimelineBlock], lane: TimelineLane, in context: inout GraphicsContext, size: CGSize,
                      hits: inout [TimelineHit], showsInput: Bool = false) {
        for (index, block) in blocks.enumerated() where block.end > range.lowerBound && block.start < range.upperBound {
            let box = rect(block.start, block.end, size)
            let path = shape(box)
            let tint = TimelineTint.colors(block.client)
            hits.append(TimelineHit(item: .block(lane, index), rect: box, text: Self.hoverText(block, lane: lane),
                                    look: block.away ? .away : .block(bg: tint.bg, fg: tint.fg)))
            if block.away {
                hatch(path, box, in: &context)
            } else if showsInput {
                // Open: de hele balk licht; invoer: de delen met muis of toetsenbord donkerder.
                context.fill(path, with: .color(tint.bg.opacity(0.45)))
                context.drawLayer { layer in
                    layer.clip(to: path)
                    for input in block.input where input.upperBound > range.lowerBound && input.lowerBound < range.upperBound {
                        let part = rect(input.lowerBound, input.upperBound, size)
                        let full = vertical ? CGRect(x: 0, y: part.minY, width: size.width, height: part.height)
                            : CGRect(x: part.minX, y: 0, width: part.width, height: size.height)
                        layer.fill(Path(full), with: .color(tint.bg))
                        layer.fill(Path(full), with: .color(tint.fg.opacity(0.28)))
                    }
                }
            } else {
                context.fill(path, with: .color(tint.bg))
            }
            // Begint het volgende blok erin (afspraken over elkaar), dan loopt de tekst tot daar, met …, en niet eronder.
            var room = box
            if index + 1 < blocks.count, blocks[index + 1].start > block.start, blocks[index + 1].start < block.end {
                let cut = offset(blocks[index + 1].start, size)
                if vertical { room.size.height = max(0, cut - box.minY) } else { room.size.width = max(0, cut - box.minX) }
            }
            label(block.label, in: room, color: block.away ? ThingsColor.textTertiary : tint.fg, context: &context)
        }
    }

    /// Wat de muis over een blok laat doorlopen: meer dan op de baan past (bij Geschreven ook klant en omschrijving).
    private static func hoverText(_ block: TimelineBlock, lane: TimelineLane) -> String {
        guard lane == .written else { return block.label }
        return [block.label, block.client, block.detail.isEmpty ? block.title : block.detail]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Voorstellen: oranje gestreept met een rand, "0,75 u ?".
    private func drawProposals(in context: inout GraphicsContext, size: CGSize, hits: inout [TimelineHit]) {
        for (index, proposal) in model.proposals.enumerated() where proposal.end > range.lowerBound && proposal.start < range.upperBound {
            let box = rect(proposal.start, proposal.end, size)
            hits.append(TimelineHit(item: .proposal(index), rect: box,
                                    text: [Billing.formatHours(TimelineModel.hours(proposal)) + " u ?", proposal.client, proposal.what]
                                        .filter { !$0.isEmpty }.joined(separator: " · "),
                                    look: .proposal))
            let path = shape(box)
            context.fill(path, with: .color(ThingsColor.accent.opacity(0.05)))
            hatch(path, box, color: ThingsColor.accent.opacity(0.16), in: &context)
            context.stroke(shape(box.insetBy(dx: 0.5, dy: 0.5)), with: .color(ThingsColor.accent.opacity(0.55)), lineWidth: 1)
            label(Billing.formatHours(TimelineModel.hours(proposal)) + " u ?", in: box, color: Color.fieldLabel,
                  context: &context)
        }
    }

    /// Weg van de Mac (en voorstellen): schuine streepjes.
    private func hatch(_ path: Path, _ box: CGRect, color: Color = ThingsColor.textPrimary.opacity(0.06),
                       in context: inout GraphicsContext) {
        context.drawLayer { layer in
            layer.clip(to: path)
            var stripes = Path()
            var x = box.minX - box.height
            while x < box.maxX + box.height {
                stripes.move(to: CGPoint(x: x, y: box.maxY))
                stripes.addLine(to: CGPoint(x: x + box.height, y: box.minY))
                x += 10
            }
            if vertical {
                stripes = Path()
                var y = box.minY - box.width
                while y < box.maxY + box.width {
                    stripes.move(to: CGPoint(x: box.minX, y: y + box.width))
                    stripes.addLine(to: CGPoint(x: box.maxX, y: y))
                    y += 10
                }
            }
            layer.stroke(stripes, with: .color(color), lineWidth: 5)
        }
    }

    private func label(_ text: String, in box: CGRect, color: Color, context: inout GraphicsContext) {
        let font = Font.werk(size: 11.5, weight: .semibold)
        if vertical {
            guard box.height >= 18, box.width > 24 else { return }
            // Smalle kolom (een app): één regel met …, niet letter voor letter afbreken.
            if box.width < 80 {
                if let line = fitted(text, width: box.width - 12, font: font, color: color, context: context) {
                    context.draw(line, at: CGPoint(x: box.minX + 6, y: box.minY + 10), anchor: .leading)
                }
                return
            }
            let resolved = context.resolve(Text(text).font(font).foregroundStyle(color))
            context.drawLayer { layer in
                layer.clip(to: Path(box))
                layer.draw(resolved, in: box.insetBy(dx: 8, dy: 4))
            }
        } else {
            guard box.width >= 44, let resolved = fitted(text, width: box.width - 20, font: font, color: color, context: context)
            else { return }
            context.draw(resolved, at: CGPoint(x: box.minX + 10, y: box.midY), anchor: .leading)
        }
    }

    /// Eén regel, met … als hij niet past; nil als er niets zinnigs overblijft.
    private func fitted(_ text: String, width: CGFloat, font: Font, color: Color,
                        context: GraphicsContext) -> GraphicsContext.ResolvedText? {
        let unlimited = CGSize(width: CGFloat.greatestFiniteMagnitude, height: 100)
        var shown = text
        var resolved = context.resolve(Text(shown).font(font).foregroundStyle(color))
        var measured = resolved.measure(in: unlimited).width
        var tries = 0
        while measured > width, tries < 6 {
            let keep = Int(Double(shown.count) * Double(width / measured)) - 1
            guard keep >= 2 else { return nil }
            shown = String(text.prefix(keep)) + "…"
            resolved = context.resolve(Text(shown).font(font).foregroundStyle(color))
            measured = resolved.measure(in: unlimited).width
            tries += 1
        }
        return measured <= width ? resolved : nil
    }

    // MARK: Klembord

    private func drawClips(in context: inout GraphicsContext, size: CGSize, hits: inout [TimelineHit]) {
        let clips = model.clips.indices.filter { range.contains(model.clips[$0].time) }
        let font = Font.werk(size: 11, weight: .medium, design: .monospaced)
        var pills: [(frame: CGRect, text: GraphicsContext.ResolvedText?, color: Color)] = []
        var dots: [(frame: CGRect, color: Color)] = []
        var pillHits: [TimelineHit] = []
        for (index, modelIndex) in clips.enumerated() {
            let clip = model.clips[modelIndex]
            let position = offset(clip.time, size)
            let next = index + 1 < clips.count ? offset(model.clips[clips[index + 1]].time, size) : position + 999
            let client = model.windows.last { $0.contains(clip.time) }?.client
            let color = TimelineTint.colors(client).fg
            let text = clip.concealed ? "•••••••• verborgen" : clip.text ?? "•••"
            // Te dicht op de volgende voor een pilletje: alleen een stip (pilletjes over elkaar werden een veeg).
            guard next - position >= (vertical ? 24 : 34) else {
                let dot = vertical ? CGRect(x: 10, y: position - 5, width: 10, height: 10)
                    : CGRect(x: position - 5, y: 12, width: 10, height: 10)
                dots.append((dot, color))
                hits.append(TimelineHit(item: .clip(modelIndex), rect: dot, text: text, look: .dot(color)))
                continue
            }
            if vertical {
                pills.append(pill(text, in: CGRect(x: 4, y: position - 11, width: size.width - 8, height: 22),
                                  maxWidth: size.width - 8, font: font, color: color, context: context))
            } else {
                let room = min(180, next - position - 4)
                pills.append(pill(text, in: CGRect(x: position, y: 5, width: room, height: 24), maxWidth: room,
                                  font: font, color: color, context: context))
            }
            pillHits.append(TimelineHit(item: .clip(modelIndex), rect: pills[pills.count - 1].frame, text: text, look: .clip(color)))
        }
        // Pilletjes liggen boven de stippen.
        hits += pillHits
        // Eerst alle witte randen, dan de stippen: stippen over elkaar geven zo geen sikkeltjes.
        for dot in dots {
            context.fill(Path(ellipseIn: dot.frame.insetBy(dx: -2, dy: -2)), with: .color(ThingsColor.cardBackground))
        }
        for dot in dots { context.fill(Path(ellipseIn: dot.frame), with: .color(dot.color)) }
        // Eén schaduwlaag voor alle pilletjes: een laag met schaduw per pilletje kostte bij elk beeld van zoomen en
        // schuiven een eigen tekenronde.
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.12), radius: 1.5, y: 1))
            for pill in pills {
                layer.fill(Path(roundedRect: pill.frame, cornerRadius: pill.frame.height / 2, style: .continuous),
                           with: .color(ThingsColor.cardBackground))
            }
        }
        for pill in pills {
            var icon = context.resolve(Image(systemName: "doc.on.clipboard"))
            icon.shading = .color(pill.color)
            context.draw(icon, in: CGRect(x: pill.frame.minX + 7, y: pill.frame.midY - 5.5, width: 11, height: 11))
            if let resolved = pill.text {
                context.drawLayer { layer in
                    layer.clip(to: Path(roundedRect: pill.frame, cornerRadius: pill.frame.height / 2, style: .continuous))
                    layer.draw(resolved, at: CGPoint(x: pill.frame.minX + 7 + 11 + 5, y: pill.frame.midY), anchor: .leading)
                }
            }
        }
    }

    /// Een wit pilletje met het klembordicoon en de tekst, zo breed als nodig (hooguit `maxWidth`).
    private func pill(_ text: String, in box: CGRect, maxWidth: CGFloat, font: Font, color: Color,
                      context: GraphicsContext) -> (frame: CGRect, text: GraphicsContext.ResolvedText?, color: Color) {
        let textRoom = maxWidth - 7 - 11 - 5 - 9
        let resolved = textRoom > 8 ? fitted(text, width: textRoom, font: font, color: color, context: context) : nil
        let textWidth = resolved?.measure(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 100)).width ?? 0
        let width = min(maxWidth, 7 + 11 + (resolved == nil ? 7 : 5 + textWidth + 9))
        return (CGRect(x: box.minX, y: box.minY, width: vertical ? maxWidth : width, height: box.height), resolved, color)
    }
}
