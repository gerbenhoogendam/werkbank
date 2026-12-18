import SwiftUI
import WerkbankCore

/// De banen van de tijdlijn, getekend in een Canvas: een dag heeft honderden vensterblokken. Tekent alleen opnieuw als
/// de dag, de zoomstand of de richting verandert, niet als het tijdstip meeloopt met de muis.
struct TimelineLanes: View, Equatable {
    static let thickness: CGFloat = 34

    let model: TimelineModel
    let lanes: [TimelineLane]
    let range: ClosedRange<Date>
    let vertical: Bool

    static func == (lhs: TimelineLanes, rhs: TimelineLanes) -> Bool {
        lhs.model.revision == rhs.model.revision && lhs.lanes == rhs.lanes && lhs.range == rhs.range
            && lhs.vertical == rhs.vertical
    }

    var body: some View {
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

    private func canvas(_ lane: TimelineLane) -> some View {
        Canvas { context, size in
            let track = Path(roundedRect: CGRect(origin: .zero, size: size),
                             cornerRadius: vertical ? min(18, size.width / 2) : size.height / 2, style: .continuous)
            context.fill(track, with: .color(ThingsColor.textPrimary.opacity(0.035)))
            context.clip(to: track)
            switch lane {
            case .windows: draw(model.windows, in: &context, size: size, showsInput: true)
            case .app(let name): draw(model.appBlocks[name] ?? [], in: &context, size: size, showsInput: true)
            case .more: break
            case .teamViewer: draw(model.teamViewer, in: &context, size: size)
            case .calls: draw(model.calls, in: &context, size: size)
            case .agenda: draw(model.agenda, in: &context, size: size)
            case .written:
                draw(model.written, in: &context, size: size)
                drawProposals(in: &context, size: size)
            case .clips: drawClips(in: &context, size: size)
            }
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

    private func draw(_ blocks: [TimelineBlock], in context: inout GraphicsContext, size: CGSize, showsInput: Bool = false) {
        for (index, block) in blocks.enumerated() where block.end > range.lowerBound && block.start < range.upperBound {
            let box = rect(block.start, block.end, size)
            let path = shape(box)
            let tint = TimelineTint.colors(block.client)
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

    /// Voorstellen: oranje gestreept met een rand, "0,75 u ?".
    private func drawProposals(in context: inout GraphicsContext, size: CGSize) {
        for proposal in model.proposals where proposal.end > range.lowerBound && proposal.start < range.upperBound {
            let box = rect(proposal.start, proposal.end, size)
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

    private func drawClips(in context: inout GraphicsContext, size: CGSize) {
        let clips = model.clips.filter { range.contains($0.time) }
        let font = Font.werk(size: 11, weight: .medium, design: .monospaced)
        var pills: [(frame: CGRect, text: GraphicsContext.ResolvedText?, color: Color)] = []
        var dots: [(frame: CGRect, color: Color)] = []
        for (index, clip) in clips.enumerated() {
            let position = offset(clip.time, size)
            let next = index + 1 < clips.count ? offset(clips[index + 1].time, size) : position + 999
            let client = model.windows.last { $0.contains(clip.time) }?.client
            let color = TimelineTint.colors(client).fg
            // Te dicht op de volgende voor een pilletje: alleen een stip (pilletjes over elkaar werden een veeg).
            guard next - position >= (vertical ? 24 : 34) else {
                dots.append((vertical ? CGRect(x: 10, y: position - 5, width: 10, height: 10)
                                      : CGRect(x: position - 5, y: 12, width: 10, height: 10), color))
                continue
            }
            let text = clip.concealed ? "•••••••• verborgen" : clip.text ?? "•••"
            if vertical {
                pills.append(pill(text, in: CGRect(x: 4, y: position - 11, width: size.width - 8, height: 22),
                                  maxWidth: size.width - 8, font: font, color: color, context: context))
            } else {
                let room = min(180, next - position - 4)
                pills.append(pill(text, in: CGRect(x: position, y: 5, width: room, height: 24), maxWidth: room,
                                  font: font, color: color, context: context))
            }
        }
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
