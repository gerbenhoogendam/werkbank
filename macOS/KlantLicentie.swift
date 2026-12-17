#if KLANT
import SwiftUI
import WerkbankCore

/// Klantversie: alleen Google-accounts van de domeinen in de build (`KLANT_DOMEINEN` in Config/Local.xcconfig, in de
/// Info.plist als KlantDomeinen). De app opent pas met zo'n account; een account van een ander domein weigert
/// `GmailSession.signIn`.
enum KlantLicentie {
    static let domeinen = License.domains(Bundle.main.object(forInfoDictionaryKey: "KlantDomeinen") as? String ?? "")
}

/// Toont `inhoud` pas met een Gmail-account van een toegestaan domein (in de testmodus meteen: die heeft op de Mac geen
/// Gmail).
struct LicentiePoort<Inhoud: View>: View {
    private let inhoud: () -> Inhoud
    @Environment(\.openWindow) private var openWindow
    private let gmail = GmailSession.shared

    init(@ViewBuilder inhoud: @escaping () -> Inhoud) { self.inhoud = inhoud }

    var body: some View {
        poort.onAppear { WindowRouter.install(openWindow) }
    }

    @ViewBuilder private var poort: some View {
        if TestMode.isOn || gmail.accounts.contains(where: { License.allows(email: $0, domains: KlantLicentie.domeinen) }) {
            inhoud()
        } else {
            scherm {
                label("Google-account")
                Text(KlantLicentie.domeinen.joined(separator: ", "))
                    .font(.werk(size: 15, weight: .semibold))
                    .foregroundStyle(ThingsColor.textPrimary)
                knop("Inloggen bij Google") { Task { await gmail.signIn() } }
                    .disabled(gmail.state == .signingIn || KlantLicentie.domeinen.isEmpty)
                if let error = gmail.lastError { melding(error) }
            }
        }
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
