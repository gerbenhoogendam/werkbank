import AppKit
import SwiftUI
import UserNotifications

/// De eigen geluiden van Werkbank (`macOS/Sounds`, zelf gesynthetiseerd): te kiezen per mailbox en voor een gesprek
/// met ster, Druppel na verplaatsen naar een andere mailbox (aan of uit) en Vouw na versturen (altijd; in Glas valt zijn plof
/// samen met de drukgolf van de vlucht, `SendFlight`).
@MainActor
enum MailSounds {
    static let choices = ["Echo", "Lampje", "Tik", "Octaaf", "Kwart", "Bubbel", "Hout"]
    static let none = "-"
    static let moved = "Druppel"
    static let sent = "Vouw"
    /// Zo lang na het begin van Vouw valt de plof (`maak.py` in het geluidenvoorstel).
    static let sentThump = 0.2
    /// Na een nieuwe afspraak (altijd): zakt naar zijn plek en stuitert na; de plof valt `addedThump` na het begin,
    /// in Glas op het moment dat de afspraak in de agenda landt (`SendFlight.land`).
    static let added = "Plof"
    static let addedThump = 0.16
    /// Archiveren in Glas: de mail zakt in het water (Plons), een contact bewaard (Kaart: plons en een belletje), een
    /// mail uit de lijst (Poef). `splashHit`: zo lang na het begin raakt het water (`Scripts/maak-watergeluiden.py`).
    static let splash = "Plons"
    static let cardSaved = "Kaart"
    static let poof = "Poef"
    static let splashHit = 0.12

    /// Speelt `name` zo dat de klap op het water valt op `contact` seconden na nu.
    static func play(_ name: String, hittingWaterAfter contact: Double) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, contact - splashHit)))
            play(name)
        }
    }
    static let mailDefault = "Kwart"
    static let starDefault = "Lampje"
    /// Per mailbox het geluid ([adres: naam]), het geluid bij ster en of verplaatsen klinkt; gaan mee naar je andere Macs.
    nonisolated static let mailboxKey = "mail.notifySounds"
    nonisolated static let starKey = "mail.notifyStarSound"
    nonisolated static let moveKey = "mail.moveSound"

    static func sound(for account: String) -> String {
        (UserDefaults.standard.dictionary(forKey: mailboxKey) as? [String: String])?[account] ?? mailDefault
    }

    static func setSound(_ name: String, for account: String) {
        var stored = UserDefaults.standard.dictionary(forKey: mailboxKey) as? [String: String] ?? [:]
        stored[account] = name
        UserDefaults.standard.set(stored, forKey: mailboxKey)
        play(name)
    }

    static var starSound: String { UserDefaults.standard.string(forKey: starKey) ?? starDefault }

    /// Het geluid op een melding: dat van de ster, anders dat van de mailbox. Een melding vindt het bestand in de app.
    static func notification(starred: Bool, account: String) -> UNNotificationSound? {
        let name = starred ? starSound : sound(for: account)
        return name == none ? nil : UNNotificationSound(named: UNNotificationSoundName(name + ".wav"))
    }

    static func play(_ name: String) {
        guard name != none, let sound = NSSound(named: name) else { return }
        sound.stop()
        sound.play()
    }

    static func playMoved() {
        if UserDefaults.standard.object(forKey: moveKey) as? Bool ?? true { play(moved) }
    }
}

/// Voorkeuren › Meldingen: per mailbox meldingen aan of uit met een eigen geluid, het geluid bij ster en het geluid
/// na verplaatsen. Kiezen laat het geluid horen; het knopje ernaast speelt het nog eens.
struct NotificationPreferences: View {
    private let gmail = GmailSession.shared
    @State private var notifyAccounts: Set<String> = []
    @State private var denied = false
    /// Het gekozen geluid per mailbox (bijgewerkt bij kiezen, zodat het menu het meteen toont).
    @State private var sounds: [String: String] = [:]
    @AppStorage(MailSounds.starKey) private var starSound = MailSounds.starDefault
    @AppStorage(MailSounds.moveKey) private var moveSound = true

    var body: some View {
        Form {
            Section("Mailboxen") {
                ForEach(gmail.accounts, id: \.self) { email in
                    LabeledContent(email) {
                        HStack(spacing: 8) {
                            soundMenu(sounds[email] ?? MailSounds.mailDefault) { name in
                                sounds[email] = name
                                MailSounds.setSound(name, for: email)
                            }
                                .disabled(!notifyAccounts.contains(email))
                            Toggle("", isOn: Binding(
                                get: { notifyAccounts.contains(email) },
                                set: { on in
                                    if on { notifyAccounts.insert(email) } else { notifyAccounts.remove(email) }
                                    MailNotifier.set(email, notifies: on)
                                }))
                                .labelsHidden()
                                .werkSwitch()
                                .controlSize(.small)
                        }
                    }
                }
                if denied, !notifyAccounts.isEmpty {
                    LabeledContent("Meldingen staan uit in Systeeminstellingen") {
                        Button("Openen") { MailNotifier.openSystemSettings() }
                    }
                }
            }
            Section("Ster") {
                LabeledContent("Nieuwe mail in een gesprek met ster") {
                    soundMenu(starSound) { name in
                        starSound = name
                        MailSounds.play(name)
                    }
                }
            }
            Section("Geluiden") {
                LabeledContent("Verplaatst naar een andere mailbox") {
                    HStack(spacing: 8) {
                        playButton(MailSounds.moved)
                        Toggle("", isOn: $moveSound).labelsHidden().werkSwitch().controlSize(.small)
                    }
                }
                LabeledContent("Verstuurd") { playButton(MailSounds.sent) }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            notifyAccounts = Set(MailNotifier.accounts)
            sounds = Dictionary(uniqueKeysWithValues: gmail.accounts.map { ($0, MailSounds.sound(for: $0)) })
            Task { denied = await MailNotifier.isDenied() }
        }
    }

    private func soundMenu(_ current: String, choose: @escaping (String) -> Void) -> some View {
        HStack(spacing: 4) {
            Picker("", selection: Binding(get: { current }, set: choose)) {
                ForEach(MailSounds.choices, id: \.self) { Text($0).tag($0) }
                Divider()
                Text("Geen").tag(MailSounds.none)
            }
            .labelsHidden()
            .fixedSize()
            playButton(current)
        }
    }

    private func playButton(_ name: String) -> some View {
        Button { MailSounds.play(name) } label: { Image(systemName: "play.circle") }
            .buttonStyle(.borderless)
            .disabled(name == MailSounds.none)
            .accessibilityLabel("\(name) afspelen")
    }
}
