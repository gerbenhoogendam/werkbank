import SwiftUI
import WerkbankCore

/// Klantveld in Etiket-stijl: logo, het veld met inktrand en eronder klantnamen als knopjes (uit de klantenlijst en
/// eerdere tijdregels). Gebruikt door het stopblad en Tijd schrijven op de iPhone.
struct PhClientField: View {
    @Binding var text: String
    var autofocus = false

    @State private var known: [String] = []
    @FocusState private var focused: Bool

    private var suggestions: [String] {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return [] }
        return ClientDirectory.shared.suggestions(for: typed, known: known, limit: 6).map(\.name)
            .filter { $0.caseInsensitiveCompare(typed) != .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if !text.isEmpty { ClientLogo(name: text, size: 20) }
                TextField("", text: $text)
                    .font(Ph.text(Ph.isGlas ? 17 : 15))
                    .foregroundStyle(Ph.ink)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .focused($focused)
            }
            .padding(.horizontal, Ph.isGlas ? 20 : 12)
            .frame(minHeight: Ph.isGlas ? 56 : 46)
            .phTapFocus()
            .phCard(border: Ph.edge)
            let list = suggestions
            if !list.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(list, id: \.self) { name in
                            PhChip(title: name, isOn: false) { text = name }
                        }
                    }
                    .padding(3)
                }
                .scrollIndicators(.never)
                .phWell()
            }
        }
        .task {
            if known.isEmpty { known = WhisperModel.knownClients() }
            if autofocus { focused = true }
            await ClientDirectory.shared.refresh()
        }
    }
}
