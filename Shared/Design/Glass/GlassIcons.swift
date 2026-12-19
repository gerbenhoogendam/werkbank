import SwiftUI

// Iconen van Hugeicons (core-free-icons 4.x, MIT, © 2025 Hugeicons), zoals de site ze gebruikt: 24 × 24, lijn 1,5.
// person, taskCheck, checklist, timeline en calendarBlank zijn zelf getekend in dezelfde stijl (soorten in het zoeken).

enum GlassIcon: CaseIterable {
    case add, archive, arrowLeft, arrowRight, building, calendar, call, car, clock, edit, home, location, mail, more, pause, play, tick
    case person, taskCheck, checklist, timeline, calendarBlank

    fileprivate enum Part {
        case path(String, fill: Bool, stroke: Bool)
        case circle(Double, Double, Double, fill: Bool, stroke: Bool)
    }

    fileprivate var parts: [Part] {
        switch self {
        case .add: [.path("M12.001 4.00101V20.001", fill: false, stroke: true), .path("M20.001 12.001L4.00098 12.001", fill: false, stroke: true)]
        case .archive: [.path("M4.5 8H19.5C19.9647 8 20.197 8 20.3902 7.96157C21.1836 7.80376 21.8038 7.18356 21.9616 6.39018C22 6.19698 22 5.96466 22 5.5C22 5.03534 22 4.80302 21.9616 4.60982C21.8038 3.81644 21.1836 3.19624 20.3902 3.03843C20.197 3 19.9647 3 19.5 3H4.5C4.03534 3 3.80302 3 3.60982 3.03843C2.81644 3.19624 2.19624 3.81644 2.03843 4.60982C2 4.80302 2 5.03534 2 5.5C2 5.96466 2 6.19698 2.03843 6.39018C2.19624 7.18356 2.81644 7.80376 3.60982 7.96157C3.80302 8 4.03534 8 4.5 8Z", fill: false, stroke: true), .path("M14 12H10", fill: false, stroke: true), .path("M3.5 8H20.5L19.9261 15.4602C19.724 18.0883 19.6229 19.4023 18.7603 20.2012C17.8976 21 16.5797 21 13.9438 21H10.0562C7.42032 21 6.10239 21 5.23974 20.2012C4.3771 19.4023 4.27602 18.0883 4.07386 15.4602L3.5 8Z", fill: false, stroke: true)]
        case .arrowLeft: [.path("M5.5 12.002H19", fill: false, stroke: true), .path("M10.9999 18.002C10.9999 18.002 4.99998 13.583 4.99997 12.0019C4.99996 10.4208 11 6.00195 11 6.00195", fill: false, stroke: true)]
        case .arrowRight: [.path("M18.5 12L4.99997 12", fill: false, stroke: true), .path("M13 18C13 18 19 13.5811 19 12C19 10.4188 13 6 13 6", fill: false, stroke: true)]
        case .building: [.path("M16 10L18.1494 10.6448C19.5226 11.0568 20.2092 11.2628 20.6046 11.7942C21 12.3256 21 13.0425 21 14.4761V22", fill: false, stroke: true), .path("M8 9L11 9M8 13L11 13", fill: false, stroke: true), .path("M12 22V19C12 18.0572 12 17.5858 11.7071 17.2929C11.4142 17 10.9428 17 10 17H9C8.05719 17 7.58579 17 7.29289 17.2929C7 17.5858 7 18.0572 7 19V22", fill: false, stroke: true), .path("M2 22L22 22", fill: false, stroke: true), .path("M3 22V6.71724C3 4.20649 3 2.95111 3.79118 2.32824C4.58237 1.70537 5.74742 2.04355 8.07752 2.7199L13.0775 4.17122C14.4836 4.57937 15.1867 4.78344 15.5933 5.33965C16 5.89587 16 6.65344 16 8.16857V22", fill: false, stroke: true)]
        case .calendar: [.path("M16 2V6M8 2V6", fill: false, stroke: true), .path("M13 4H11C7.22876 4 5.34315 4 4.17157 5.17157C3 6.34315 3 8.22876 3 12V14C3 17.7712 3 19.6569 4.17157 20.8284C5.34315 22 7.22876 22 11 22H13C16.7712 22 18.6569 22 19.8284 20.8284C21 19.6569 21 17.7712 21 14V12C21 8.22876 21 6.34315 19.8284 5.17157C18.6569 4 16.7712 4 13 4Z", fill: false, stroke: true), .path("M3 10H21", fill: false, stroke: true), .path("M12.1258 14H12.0008M12.1258 18H12.0008M7.625 14H7.5M7.625 18H7.5M16.625 14H16.5M12.2508 14C12.2508 14.1381 12.1389 14.25 12.0008 14.25C11.8628 14.25 11.7508 14.1381 11.7508 14C11.7508 13.8619 11.8628 13.75 12.0008 13.75C12.1389 13.75 12.2508 13.8619 12.2508 14ZM12.2508 18C12.2508 18.1381 12.1389 18.25 12.0008 18.25C11.8628 18.25 11.7508 18.1381 11.7508 18C11.7508 17.8619 11.8628 17.75 12.0008 17.75C12.1389 17.75 12.2508 17.8619 12.2508 18ZM7.75 14C7.75 14.1381 7.63807 14.25 7.5 14.25C7.36193 14.25 7.25 14.1381 7.25 14C7.25 13.8619 7.36193 13.75 7.5 13.75C7.63807 13.75 7.75 13.8619 7.75 14ZM7.75 18C7.75 18.1381 7.63807 18.25 7.5 18.25C7.36193 18.25 7.25 18.1381 7.25 18C7.25 17.8619 7.36193 17.75 7.5 17.75C7.63807 17.75 7.75 17.8619 7.75 18ZM16.75 14C16.75 14.1381 16.6381 14.25 16.5 14.25C16.3619 14.25 16.25 14.1381 16.25 14C16.25 13.8619 16.3619 13.75 16.5 13.75C16.6381 13.75 16.75 13.8619 16.75 14Z", fill: false, stroke: true)]
        case .call: [.path("M8.04253 9.89057L8.32962 9.54607C9.13196 8.58326 9.53312 8.10186 9.67708 7.56536C9.79932 7.10976 9.79165 6.62904 9.65494 6.17757C9.49394 5.64593 9.07762 5.17757 8.24498 4.24085C7.64122 3.56162 7.33933 3.222 6.97835 3.09096C6.67272 2.98002 6.33952 2.97023 6.0279 3.06303C5.65985 3.17264 5.33854 3.49395 4.69593 4.13656L3.87514 4.95736C3.42449 5.408 3.19917 5.63332 3.08405 5.94695C2.96892 6.26057 2.99192 6.54106 3.03791 7.10204C3.64253 14.477 9.52318 20.3577 16.8981 20.9623C17.4591 21.0083 17.7396 21.0313 18.0532 20.9161C18.3669 20.801 18.5922 20.5757 19.0428 20.125L19.8636 19.3043C20.5062 18.6616 20.8275 18.3403 20.9371 17.9723C21.03 17.6607 21.0202 17.3275 20.9092 17.0218C20.7782 16.6608 20.4386 16.359 19.7593 15.7552C18.8226 14.9226 18.3542 14.5062 17.8226 14.3452C17.3711 14.2085 16.8904 14.2009 16.4348 14.3231C15.8983 14.4671 15.4169 14.8682 14.4541 15.6706L14.1096 15.9577C11.2048 14.9894 9.00786 12.7866 8.04253 9.89057Z", fill: false, stroke: true)]
        case .car: [.path("M2.5 12L4.5 13", fill: false, stroke: true), .path("M21.5 12.5L19.5 13", fill: false, stroke: true), .path("M8 17.5L8.24567 16.8858C8.61101 15.9725 8.79368 15.5158 9.17461 15.2579C9.55553 15 10.0474 15 11.0311 15H12.9689C13.9526 15 14.4445 15 14.8254 15.2579C15.2063 15.5158 15.389 15.9725 15.7543 16.8858L16 17.5", fill: false, stroke: true), .path("M2 17V19.882C2 20.2607 2.24075 20.607 2.62188 20.7764C2.86918 20.8863 3.10538 21 3.39058 21H5.10942C5.39462 21 5.63082 20.8863 5.87812 20.7764C6.25925 20.607 6.5 20.2607 6.5 19.882V18", fill: false, stroke: true), .path("M17.5 18V19.882C17.5 20.2607 17.7408 20.607 18.1219 20.7764C18.3692 20.8863 18.6054 21 18.8906 21H20.6094C20.8946 21 21.1308 20.8863 21.3781 20.7764C21.7592 20.607 22 20.2607 22 19.882V17", fill: false, stroke: true), .path("M20 8.5L21 8", fill: false, stroke: true), .path("M4 8.5L3 8", fill: false, stroke: true), .path("M4.5 9L5.5883 5.73509C6.02832 4.41505 6.24832 3.75503 6.7721 3.37752C7.29587 3 7.99159 3 9.38304 3H14.617C16.0084 3 16.7041 3 17.2279 3.37752C17.7517 3.75503 17.9717 4.41505 18.4117 5.73509L19.5 9", fill: false, stroke: true), .path("M4.5 9H19.5C20.4572 10.0135 22 11.4249 22 12.9996V16.4702C22 17.0407 21.6205 17.5208 21.1168 17.5875L18 18H6L2.88316 17.5875C2.37955 17.5208 2 17.0407 2 16.4702V12.9996C2 11.4249 3.54279 10.0135 4.5 9Z", fill: false, stroke: true)]
        case .clock: [.circle(12, 12, 10, fill: false, stroke: true), .path("M12 8V12L14 14", fill: false, stroke: true)]
        case .edit: [.path("M14.0737 3.88545C14.8189 3.07808 15.1915 2.6744 15.5874 2.43893C16.5427 1.87076 17.7191 1.85309 18.6904 2.39232C19.0929 2.6158 19.4769 3.00812 20.245 3.79276C21.0131 4.5774 21.3972 4.96972 21.6159 5.38093C22.1438 6.37312 22.1265 7.57479 21.5703 8.5507C21.3398 8.95516 20.9446 9.33578 20.1543 10.097L10.7506 19.1543C9.25288 20.5969 8.504 21.3182 7.56806 21.6837C6.63212 22.0493 5.6032 22.0224 3.54536 21.9686L3.26538 21.9613C2.63891 21.9449 2.32567 21.9367 2.14359 21.73C1.9615 21.5234 1.98636 21.2043 2.03608 20.5662L2.06308 20.2197C2.20301 18.4235 2.27297 17.5255 2.62371 16.7182C2.97444 15.9109 3.57944 15.2555 4.78943 13.9445L14.0737 3.88545Z", fill: false, stroke: true), .path("M13 4L20 11", fill: false, stroke: true), .path("M14 22L22 22", fill: false, stroke: true)]
        case .home: [.path("M3 11.9896V14.5C3 17.7998 3 19.4497 4.02513 20.4749C5.05025 21.5 6.70017 21.5 10 21.5H14C17.2998 21.5 18.9497 21.5 19.9749 20.4749C21 19.4497 21 17.7998 21 14.5V11.9896C21 10.3083 21 9.46773 20.6441 8.74005C20.2882 8.01237 19.6247 7.49628 18.2976 6.46411L16.2976 4.90855C14.2331 3.30285 13.2009 2.5 12 2.5C10.7991 2.5 9.76689 3.30285 7.70242 4.90855L5.70241 6.46411C4.37533 7.49628 3.71179 8.01237 3.3559 8.74005C3 9.46773 3 10.3083 3 11.9896Z", fill: false, stroke: true)]
        case .location: [.path("M13.6177 21.367C13.1841 21.773 12.6044 22 12.0011 22C11.3978 22 10.8182 21.773 10.3845 21.367C6.41302 17.626 1.09076 13.4469 3.68627 7.37966C5.08963 4.09916 8.45834 2 12.0011 2C15.5439 2 18.9126 4.09916 20.316 7.37966C22.9082 13.4393 17.599 17.6389 13.6177 21.367Z", fill: false, stroke: true), .path("M15.5 11C15.5 12.933 13.933 14.5 12 14.5C10.067 14.5 8.5 12.933 8.5 11C8.5 9.067 10.067 7.5 12 7.5C13.933 7.5 15.5 9.067 15.5 11Z", fill: false, stroke: true)]
        case .mail: [.path("M21.5 7.99976L14.0518 11.5596C12.747 12.1468 11.253 12.1468 9.94818 11.5596L2.5 7.99976", fill: false, stroke: true), .path("M9 4H15C18.2998 4 19.9497 4 20.9749 5.02513C22 6.05025 22 7.70017 22 11V13C22 16.2998 22 17.9497 20.9749 18.9749C19.9497 20 18.2998 20 15 20H9C5.70017 20 4.05025 20 3.02513 18.9749C2 17.9497 2 16.2998 2 13V11C2 7.70017 2 6.05025 3.02513 5.02513C4.05025 4 5.70017 4 9 4Z", fill: false, stroke: true)]
        case .more: [.path("M6.00449 12.5V12M18.0045 12.5V12M12.0045 12.5V12M7.00449 12.5C7.00449 11.9477 6.55677 11.5 6.00449 11.5C5.4522 11.5 5.00449 11.9477 5.00449 12.5C5.00449 13.0523 5.4522 13.5 6.00449 13.5C6.55677 13.5 7.00449 13.0523 7.00449 12.5ZM19.0045 12.5C19.0045 11.9477 18.5568 11.5 18.0045 11.5C17.4522 11.5 17.0045 11.9477 17.0045 12.5C17.0045 13.0523 17.4522 13.5 18.0045 13.5C18.5568 13.5 19.0045 13.0523 19.0045 12.5ZM13.0045 12.5C13.0045 11.9477 12.5568 11.5 12.0045 11.5C11.4522 11.5 11.0045 11.9477 11.0045 12.5C11.0045 13.0523 11.4522 13.5 12.0045 13.5C12.5568 13.5 13.0045 13.0523 13.0045 12.5Z", fill: false, stroke: true)]
        case .pause: [.path("M4 7C4 5.58579 4 4.87868 4.43934 4.43934C4.87868 4 5.58579 4 7 4C8.41421 4 9.12132 4 9.56066 4.43934C10 4.87868 10 5.58579 10 7V17C10 18.4142 10 19.1213 9.56066 19.5607C9.12132 20 8.41421 20 7 20C5.58579 20 4.87868 20 4.43934 19.5607C4 19.1213 4 18.4142 4 17V7Z", fill: false, stroke: true), .path("M14 7C14 5.58579 14 4.87868 14.4393 4.43934C14.8787 4 15.5858 4 17 4C18.4142 4 19.1213 4 19.5607 4.43934C20 4.87868 20 5.58579 20 7V17C20 18.4142 20 19.1213 19.5607 19.5607C19.1213 20 18.4142 20 17 20C15.5858 20 14.8787 20 14.4393 19.5607C14 19.1213 14 18.4142 14 17V7Z", fill: false, stroke: true)]
        case .play: [.path("M18.8906 12.846C18.5371 14.189 16.8667 15.138 13.5257 17.0361C10.296 18.8709 8.6812 19.7884 7.37983 19.4196C6.8418 19.2671 6.35159 18.9776 5.95624 18.5787C5 17.6139 5 15.7426 5 12C5 8.2574 5 6.3861 5.95624 5.42132C6.35159 5.02245 6.8418 4.73288 7.37983 4.58042C8.6812 4.21165 10.296 5.12907 13.5257 6.96393C16.8667 8.86197 18.5371 9.811 18.8906 11.154C19.0365 11.7084 19.0365 12.2916 18.8906 12.846Z", fill: false, stroke: true)]
        case .tick: [.path("M5 14L8.5 17.5L19 6.5", fill: false, stroke: true)]
        case .person: [.circle(12, 7.5, 3.8, fill: false, stroke: true), .path("M4.5 20.5C5.5 16.8 8.4 14.7 12 14.7C15.6 14.7 18.5 16.8 19.5 20.5", fill: false, stroke: true)]
        case .taskCheck: [.circle(12, 12, 9.5, fill: false, stroke: true), .path("M8 12.4L10.8 15.2L16.2 9.6", fill: false, stroke: true)]
        case .checklist: [.path("M3.5 6.6L5.2 8.3L8.4 5M3.5 15.6L5.2 17.3L8.4 14M12 6.8H20.5M12 15.8H20.5", fill: false, stroke: true)]
        case .timeline: [.path("M3.5 3.5V20.5M8 7H15M10.5 12H20.5M8 17H13.5", fill: false, stroke: true)]
        case .calendarBlank: Array(GlassIcon.calendar.parts.prefix(3))
        }
    }
}

/// Een icoon in de huidige voorgrondkleur, `size` punten in het vierkant.
struct GlassIconView: View {
    var icon: GlassIcon
    var size: CGFloat = 16
    /// Lijndikte op het 24-raster.
    var weight: CGFloat = 1.5

    var body: some View {
        Canvas { ctx, box in
            let k = box.width / 24
            ctx.scaleBy(x: k, y: k)
            let style = StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round)
            for part in icon.parts {
                switch part {
                case let .path(d, fill, stroke):
                    let p = SVGPath.parse(d)
                    if fill { ctx.fill(p, with: .foreground) }
                    if stroke { ctx.stroke(p, with: .foreground, style: style) }
                case let .circle(x, y, r, fill, stroke):
                    let p = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                    if fill { ctx.fill(p, with: .foreground) }
                    if stroke { ctx.stroke(p, with: .foreground, style: style) }
                }
            }
        }
        .frame(width: size, height: size)
    }
}

/// Alleen de opdrachten die deze iconen gebruiken: M, L, H, V, C en Z (absoluut).
enum SVGPath {
    static func parse(_ d: String) -> Path {
        var path = Path()
        var numbers: [Double] = []
        var command: Character = " "
        var current = CGPoint.zero
        func flush() {
            var i = 0
            func next() -> Double { defer { i += 1 }; return i < numbers.count ? numbers[i] : 0 }
            repeat {
                switch command {
                case "M": current = CGPoint(x: next(), y: next()); path.move(to: current); command = "L"
                case "L": current = CGPoint(x: next(), y: next()); path.addLine(to: current)
                case "H": current.x = next(); path.addLine(to: current)
                case "V": current.y = next(); path.addLine(to: current)
                case "C":
                    let c1 = CGPoint(x: next(), y: next()), c2 = CGPoint(x: next(), y: next())
                    current = CGPoint(x: next(), y: next())
                    path.addCurve(to: current, control1: c1, control2: c2)
                case "Z": path.closeSubpath()
                default: break
                }
            } while i < numbers.count
            numbers.removeAll()
        }
        var token = ""
        func endToken() { if let v = Double(token) { numbers.append(v) }; token = "" }
        for ch in d {
            if ch.isLetter {
                endToken(); if command != " " { flush() }; command = ch
            } else if ch == "-" {
                if !token.isEmpty && token.last != "e" { endToken() }
                token.append(ch)
            } else if ch == "." && token.contains(".") {
                endToken(); token = "."
            } else if ch == "," || ch == " " {
                endToken()
            } else {
                token.append(ch)
            }
        }
        endToken(); flush()
        return path
    }
}
