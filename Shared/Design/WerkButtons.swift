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

    /// Een rij aan/uit-knopjes (de werkdagen). In Glas een capsule die oranje is als hij aan staat; anders de knop
    /// van macOS.
    @ViewBuilder func werkChipToggle() -> some View {
        #if os(macOS)
        if ThemeStore.shared.look == .glas {
            toggleStyle(GlasChipToggleStyle())
        } else {
            toggleStyle(.button)
        }
        #else
        toggleStyle(.button)
        #endif
    }

    /// Glas op de Mac: knoppen en schakelaars zonder eigen stijl binnen deze weergave zijn van glas in plaats van de
    /// grijze onderdelen van macOS. Zet dit op de inhoud van elk venster, blad en paneel.
    @ViewBuilder func glasButtons() -> some View {
        #if os(macOS)
        if ThemeStore.shared.look == .glas {
            // Ook wat van macOS blijft (schuiven, keuzelijsten, gekozen regels) krijgt het accent in plaats van blauw.
            buttonStyle(SheetButtonStyle(kind: .secondary))
                .toggleStyle(GlasSwitchToggleStyle())
                .tint(ThingsColor.running)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Een schakelaar die het thema volgt (waar eerst `.toggleStyle(.switch)` stond).
    @ViewBuilder func werkSwitch() -> some View {
        #if os(macOS)
        if ThemeStore.shared.look == .glas {
            toggleStyle(GlasSwitchToggleStyle())
        } else {
            toggleStyle(.switch)
        }
        #else
        toggleStyle(.switch)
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

#if os(macOS)
extension View {
    /// Een vinkje dat het thema volgt (waar eerst `.toggleStyle(.checkbox)` stond): in Glas het ronde glazen vinkje.
    @ViewBuilder func werkCheckbox() -> some View {
        if ThemeStore.shared.look == .glas {
            toggleStyle(ThemedCheckboxStyle())
        } else {
            toggleStyle(.checkbox)
        }
    }
}

/// Glas op de Mac: de schakelaar van glas (de knop zwelt onderweg op tot een lens), met het opschrift ervoor zoals in
/// een formulier.
struct GlasSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent {
            GlassSwitch(isOn: configuration.$isOn, height: 22)
        } label: {
            configuration.label
        }
    }
}
#endif

/// Een keuze uit een paar, naast elkaar. Glas op de Mac: een glazen spoor met een lens die naar de keuze glijdt
/// (`GlassTabs`); anders de segmentknop van het systeem.
struct WerkSegmented<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    /// Zonder opschrift ervoor (de keuze staat op zichzelf).
    var hidesLabel = false

    var body: some View {
        #if os(macOS)
        if ThemeStore.shared.look == .glas {
            if hidesLabel {
                GlassTabs(options: options, selection: $selection, size: .sm)
                    .accessibilityLabel(title)
            } else {
                LabeledContent(title) { GlassTabs(options: options, selection: $selection, size: .sm) }
            }
        } else {
            system
        }
        #else
        system
        #endif
    }

    @ViewBuilder private var system: some View {
        let picker = Picker(title, selection: $selection) {
            ForEach(options, id: \.value) { option in Text(option.label).tag(option.value) }
        }
        .pickerStyle(.segmented)
        if hidesLabel { picker.labelsHidden() } else { picker }
    }
}

#if os(macOS)
/// Glas: een aan/uit-knopje als capsule; aan is oranje met wit (het accent: wat aan staat).
struct GlasChipToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .font(.werk(size: 12, weight: .semibold))
                .foregroundStyle(configuration.isOn ? Color.white : ThingsColor.textSecondary)
                .padding(.horizontal, 12)
                .frame(minWidth: 40, minHeight: 28)
                .background(Capsule().fill(configuration.isOn ? ThingsColor.running : ThingsColor.textPrimary.opacity(0.06)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}
#endif
