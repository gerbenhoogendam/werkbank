import SwiftUI

// Knoppen die het thema volgen. In Glas (op de Mac) is geen knop een knop van het systeem: de handeling van een venster
// is oranje glas, een gewone knop een glazen capsule. In de andere thema's blijven het de knoppen van macOS.

extension View {
    /// De handeling van een venster of blad (Verstuur, Bewaar, Plan).
    @ViewBuilder func werkProminent() -> some View {
        #if os(macOS)
        if ThemeStore.shared.look == .glas {
            buttonStyle(SheetButtonStyle(kind: .primary))
        } else {
            buttonStyle(.borderedProminent)
        }
        #else
        buttonStyle(.borderedProminent)
        #endif
    }

    /// Een gewone knop met een rand (Annuleer naast de handeling).
    @ViewBuilder func werkBordered() -> some View {
        #if os(macOS)
        if ThemeStore.shared.look == .glas {
            buttonStyle(SheetButtonStyle(kind: .secondary))
        } else {
            buttonStyle(.bordered)
        }
        #else
        buttonStyle(.bordered)
        #endif
    }

    /// Glas op de Mac: knoppen zonder eigen stijl binnen deze weergave zijn glazen capsules in plaats van de grijze
    /// knoppen van macOS. Zet dit op de inhoud van elk venster, blad en paneel.
    @ViewBuilder func glasButtons() -> some View {
        #if os(macOS)
        if ThemeStore.shared.look == .glas {
            buttonStyle(SheetButtonStyle(kind: .secondary))
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Het opschrift van een menu (Opvolgen, later versturen): in Glas op de Mac een glazen capsule, of een rondje
    /// bij alleen een icoon, even hoog als de knoppen ernaast.
    @ViewBuilder func glasMenuLabel(round: Bool = false) -> some View {
        #if os(macOS)
        if ThemeStore.shared.look == .glas {
            if round {
                font(.werk(size: 13.5, weight: .medium))
                    .frame(width: 34, height: 34)
                    .background { GlasSheen(shape: Circle(), raised: false, interactive: true) }
            } else {
                font(.werk(size: 13.5, weight: .medium))
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background { GlasSheen(shape: Capsule(), raised: false, interactive: true) }
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}
