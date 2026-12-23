import Foundation

/// Welk rond stuk van een logo in een rondje komt: zo groot mogelijk, zonder dat er iets uitsteekt. Een logo met een eigen
/// vlak (een app-icoon) vult het rondje en verliest alleen zijn hoeken. Een los beeldmerk, doorzichtig of op wit, past er
/// met zijn verste punt net in.
public struct LogoWindow: Equatable {
    /// Het midden en de middellijn van het rondje, in delen van het vierkant waar het plaatje passend in staat (y omlaag).
    public private(set) var x = 0.5
    public private(set) var y = 0.5
    public private(set) var diameter = 1.0
    /// De kleur (rood, groen, blauw) waarin het vlak van het logo buiten het plaatje doorloopt; nil = geen.
    public private(set) var background: [UInt8]?

    /// Zover van het midden mag een beeldmerk komen (deel van de straal); de rest is lucht.
    private static let reach = 0.88

    /// Het rondje dat precies in het hele vierkant past.
    public init() {}

    /// - Parameter rgba: het plaatje, passend in een vierkant van `side` bij `side` pixels, van boven naar onder, de kleuren
    ///   vermenigvuldigd met alfa.
    public init(rgba: [UInt8], side: Int) {
        let pixels = Pixels(rgba: rgba, side: side)
        guard var box = pixels.box(where: pixels.isSolid) else { return }
        var body = pixels.isSolid
        // Een effen wit vlak is papier, geen logo.
        var paper: [UInt8]?
        if let edge = pixels.edgeColor(box, where: body), edge.allSatisfy({ $0 > 235 }) {
            let mark = { (x: Int, y: Int) in pixels.isInside(x, y, pixels.isSolid) && pixels.differs(x, y, from: edge) }
            guard let inner = pixels.box(where: mark) else { return }
            (box, body, paper) = (inner, mark, edge)
        }
        let size = Double(side)
        x = box.centerX / size
        y = box.centerY / size
        let edge = pixels.edgeColor(box, where: body)
        guard pixels.fillsCircle(box, where: body) || (edge != nil && pixels.edge(box).allSatisfy(body)) else {
            diameter = max(0.5, 2 * pixels.farthest(in: box, where: body) / Self.reach / size)
            background = paper
            return
        }
        // Net iets krapper dan het vlak, zodat er geen rafelrand in beeld komt.
        diameter = 0.97 * Double(min(box.width, box.height)) / size
        // Op een effen vlak: snijdt het rondje iets van het beeldmerk af, dan een groter rondje in de kleur van het vlak.
        guard let edge else { return }
        let mark = pixels.farthest(in: box) { pixels.isInside($0, $1, body) && pixels.differs($0, $1, from: edge) }
        let whole = 2 * mark / Self.reach / size
        if whole > diameter { (diameter, background) = (whole, edge) }
    }
}

private struct Box {
    var minX: Int, minY: Int, maxX: Int, maxY: Int
    var width: Int { maxX - minX + 1 }
    var height: Int { maxY - minY + 1 }
    var centerX: Double { Double(minX + maxX + 1) / 2 }
    var centerY: Double { Double(minY + maxY + 1) / 2 }
}

private struct Pixels {
    typealias Test = (Int, Int) -> Bool
    let rgba: [UInt8]
    let side: Int

    /// Dekkend genoeg om mee te tellen. De kleuren zijn vermenigvuldigd met alfa: vanaf 215 scheelt de zachte rand van een
    /// wit vlak nog geen 40 met wit, dus telt hij niet als beeldmerk (`differs`).
    func isSolid(_ x: Int, _ y: Int) -> Bool { rgba[(y * side + x) * 4 + 3] >= 215 }

    func differs(_ x: Int, _ y: Int, from color: [UInt8], by limit: Int = 40) -> Bool {
        let start = (y * side + x) * 4
        return abs(Int(rgba[start]) - Int(color[0])) > limit || abs(Int(rgba[start + 1]) - Int(color[1])) > limit
            || abs(Int(rgba[start + 2]) - Int(color[2])) > limit
    }

    /// Niet aan de rand van het vlak: daar zitten rafels en dunne lijstjes.
    func isInside(_ x: Int, _ y: Int, _ test: Test) -> Bool {
        x > 1 && y > 1 && x < side - 2 && y < side - 2 && test(x, y)
            && test(x - 2, y) && test(x + 2, y) && test(x, y - 2) && test(x, y + 2)
    }

    func box(where test: Test) -> Box? {
        var box: Box?
        for y in 0..<side {
            for x in 0..<side where test(x, y) {
                guard let old = box else { box = Box(minX: x, minY: y, maxX: x, maxY: y); continue }
                box = Box(minX: min(old.minX, x), minY: old.minY, maxX: max(old.maxX, x), maxY: y)
            }
        }
        return box
    }

    /// Hoe ver het beeldmerk van het midden van het vak komt, in pixels.
    func farthest(in box: Box, where test: Test) -> Double {
        var far = 0.0
        for y in box.minY...box.maxY {
            for x in box.minX...box.maxX where test(x, y) {
                far = max(far, hypot(Double(x) + 0.5 - box.centerX, Double(y) + 0.5 - box.centerY))
            }
        }
        return far
    }

    /// Ongeveer vierkant, en het rondje dat erin past is langs zijn rand (bijna) helemaal gevuld.
    func fillsCircle(_ box: Box, where test: Test) -> Bool {
        let radius = Double(min(box.width, box.height)) / 2
        guard radius > 4, Double(max(box.width, box.height)) / 2 < radius * 1.1 else { return false }
        return (0..<90).filter { step in
            let angle = Double(step) * .pi / 45
            return test(Int(box.centerX + cos(angle) * radius * 0.92), Int(box.centerY + sin(angle) * radius * 0.92))
        }.count >= 87
    }

    func edge(_ box: Box) -> [(Int, Int)] {
        (box.minX...box.maxX).flatMap { [($0, box.minY), ($0, box.maxY)] }
            + (box.minY...box.maxY).flatMap { [(box.minX, $0), (box.maxX, $0)] }
    }

    /// De kleur van de rand als die (bijna) overal hetzelfde is; bij een verloop of een foto nil.
    func edgeColor(_ box: Box, where test: Test) -> [UInt8]? {
        guard min(box.width, box.height) > 8 else { return nil }
        let points = edge(Box(minX: box.minX + 2, minY: box.minY + 2, maxX: box.maxX - 2, maxY: box.maxY - 2))
            .filter { isInside($0.0, $0.1, test) }
        guard !points.isEmpty else { return nil }
        let middle = (0..<3).map { channel in
            points.map { rgba[($0.1 * side + $0.0) * 4 + channel] }.sorted()[points.count / 2]
        }
        return points.filter { !differs($0.0, $0.1, from: middle, by: 14) }.count * 100 >= points.count * 92 ? middle : nil
    }
}
