import Foundation

/// Minuten per kwartier verzetten met de pijltjes van een tijdveld (de afspraak-editor op de Mac).
public enum QuarterStep {
    /// +1 of -1 als de minuten één stap verschoven zijn binnen hetzelfde uur, zoals een pijltje of stepper dat doet
    /// (ook 59 → 0 en 0 → 59); anders nil.
    public static func direction(oldMinute: Int, newMinute: Int) -> Int? {
        switch newMinute - oldMinute {
        case 1, -59: 1
        case -1, 59: -1
        default: nil
        }
    }

    /// Hoeveel minuten erbij of eraf tot het volgende of vorige hele kwartier.
    public static func delta(fromMinute minute: Int, up: Bool) -> Int {
        let rest = minute % 15
        return up ? 15 - rest : -(rest == 0 ? 15 : rest)
    }
}
