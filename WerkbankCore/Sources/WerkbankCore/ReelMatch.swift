import Foundation

/// Typen in een rol: welke rij er past bij wat je typte.
public enum ReelMatch {
    /// De rij waarvan een woord begint met wat je typte (cijfers: hetzelfde getal, "9" past op "09"): de eerste vanaf
    /// `near` (de komende maandag), anders de laatste ervoor.
    public static func index(typed: String, labels: [String], near: Int) -> Int? {
        let number = Int(typed)
        func fits(_ label: String) -> Bool {
            label.split(whereSeparator: { $0 == " " || $0 == ":" }).contains { word in
                if let number, let value = Int(word) { return value == number || word.hasPrefix(typed) }
                return word.hasPrefix(typed)
            }
        }
        let hits = labels.indices.filter { fits(labels[$0]) }
        return hits.first { $0 >= near } ?? hits.last
    }

    /// Het getal in de rol dat het dichtst bij het getypte ligt.
    public static func nearestNumber(typed: String, numbers: [Int]) -> Int? {
        guard let value = Int(typed) else { return nil }
        return numbers.indices.min { abs(numbers[$0] - value) < abs(numbers[$1] - value) }
    }
}
