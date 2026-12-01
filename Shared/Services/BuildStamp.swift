import Foundation

/// Het commit waaruit deze build komt en wanneer hij gebouwd is ("5436d0d · 29-11 17:02"); een `*` achter het commit:
/// gebouwd met lokale wijzigingen. iPhone: klein rechtsboven (`PhBuildStamp`); Mac: Over Werkbank.
enum BuildStamp {
    static let text: String = {
        let commit = Bundle.main.object(forInfoDictionaryKey: "WerkbankCommit") as? String ?? "?"
        let built = Bundle.main.executableURL
            .flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date }
        let when = built?.formatted(.dateTime.day(.twoDigits).month(.twoDigits).hour(.twoDigits(amPM: .omitted))
            .minute(.twoDigits)) ?? ""
        return when.isEmpty ? commit : "\(commit) · \(when)"
    }()
}
