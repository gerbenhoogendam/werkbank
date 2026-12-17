#if KLANT
import SwiftUI
import WerkbankCore

/// Klantversie: de licentie is een sleutel op het Google-domein van de klant (`License` in WerkbankCore, te maken met
/// `Scripts/licentie.sh`). De app opent pas met een geldige sleutel en een Gmail-account van dat domein; een account van
/// een ander domein weigert `GmailSession.signIn`.
enum KlantLicentie {
    static let opslag = "klant.licentie"

    /// De domeinen van `sleutel` als die klopt bij de publieke sleutel in de app (LICENTIE_SLEUTEL, Info.plist).
    static func domeinen(_ sleutel: String) -> [String]? {
        License.domains(fromKey: sleutel, publicKey: Bundle.main.object(forInfoDictionaryKey: "LicentieSleutel") as? String ?? "")
    }

    static var domeinen: [String]? { domeinen(UserDefaults.standard.string(forKey: opslag) ?? "") }
}

/// Toont `inhoud` pas met een geldige licentie en een Gmail-account van het domein (in de testmodus volstaat de sleutel:
/// die heeft op de Mac geen Gmail).
struct LicentiePoort<Inhoud: View>: View {
    private let inhoud: () -> Inhoud
    @AppStorage(KlantLicentie.opslag) private var sleutel = ""
    @State private var invoer = ""
    @State private var fout: String?
    @Environment(\.openWindow) private var openWindow
    private let gmail = GmailSession.shared

    init(@ViewBuilder inhoud: @escaping () -> Inhoud) { self.inhoud = inhoud }

    var body: some View {
        poort.onAppear { WindowRouter.install(openWindow) }
    }

    @ViewBuilder private var poort: some View {
        if let domeinen = KlantLicentie.domeinen(sleutel) {
            if TestMode.isOn || gmail.accounts.contains(where: { License.allows(email: $0, domains: domeinen) }) {
                inhoud()
            } else {
                scherm {
                    label("Licentie")
                    Text(domeinen.joined(separator: ", ")).font(.werk(size: 15, weight: .semibold)).foregroundStyle(ThingsColor.textPrimary)
                    knop("Inloggen bij Google") { Task { await gmail.signIn() } }
                        .disabled(gmail.state == .signingIn)
                    if let error = gmail.lastError { melding(error) }
                }
            }
        } else {
            scherm {
                label("Licentie")
                TextField("", text: $invoer)
                    .entryField()
                    .onSubmit(controleer)
                knop("Openen", actie: controleer)
                    .disabled(invoer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let fout { melding(fout) }
            }
        }
    }

    private func controleer() {
        let tekst = invoer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard KlantLicentie.domeinen(tekst) != nil else {
            fout = "Deze licentie klopt niet."
            return
        }
        fout = nil
        sleutel = tekst
    }

    private func scherm(@ViewBuilder _ regels: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12, content: regels)
            .frame(width: 420)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ThingsColor.window)
    }

    /// De ene handeling van het scherm, in de stijl van de app (glas onder macOS 26).
    @ViewBuilder private func knop(_ titel: String, actie: @escaping () -> Void) -> some View {
        let button = Button(action: actie) {
            Text(titel)
                .font(.werk(size: 13, weight: .semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
        }
        // In Glas is alles rond: een capsule, ook bij de terugval.
        if #available(macOS 26.0, *) {
            button.buttonStyle(.glassProminent).buttonBorderShape(.capsule).tint(ThingsColor.accent)
        } else {
            button.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(ThingsColor.accent)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.werk(size: 12, weight: .semibold)).foregroundStyle(Color.fieldLabel)
    }

    private func melding(_ text: String) -> some View {
        Text(text).font(.werk(size: 12)).foregroundStyle(ThingsColor.deadline)
    }
}
#endif
