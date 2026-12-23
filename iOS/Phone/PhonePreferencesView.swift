import SwiftData
import SwiftUI

/// Voorkeuren op de iPhone. Wat ook op de Mac geldt (namen van mailboxen, handtekening, sterren, model van Claude)
/// komt via iCloud; wat alleen voor de iPhone is (vegen, aantal sterregels) staat hier ook en gaat mee via iCloud.
struct PhonePreferencesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    private let gmail = PhoneGmail.shared
    private let sync = PhonePreferencesSync.shared

    @AppStorage(PhoneMailSettings.starRowsKey) private var starRows = 3
    @AppStorage(PhoneMailSettings.lateDaysKey) private var lateDays = 4
    @AppStorage(PhoneMailSettings.urgentDaysKey) private var urgentDays = 6
    @AppStorage("phone.mail.newFrom") private var newFrom = ""
    @AppStorage(PhoneClaude.modelKey) private var model = "claude-sonnet-5-5"
    @AppStorage(PhoneMailSettings.densityKey) private var density = "ruim"
    @AppStorage(SettingsKey.mailLogos) private var mailLogos = true
    @AppStorage(PhoneMailSettings.swipeLeftKey) private var swipeLeft = "archief"
    @AppStorage(PhoneMailSettings.swipeRightKey) private var swipeRight = "gelezen"
    @AppStorage(PhoneMailSettings.afterArchiveKey) private var afterArchive = "lijst"
    @AppStorage(PhoneMailSettings.imagesKey) private var images = "altijd"
    @AppStorage(PhoneMailSettings.clientTimerKey) private var clientTimer = false
    @AppStorage(PhoneMailSettings.hiddenInAllKey) private var hiddenRaw = ""
    @AppStorage(PhoneLock.enabledKey) private var faceID = false
    @AppStorage(PhoneTimeReminder.enabledKey) private var reminder = false
    @AppStorage(PhoneTimeReminder.hoursKey) private var reminderHours = 6
    @AppStorage(PhoneNavigationApp.key) private var navigationApp = PhoneNavigationApp.waze.rawValue

    @State private var claudeKey = ""
    @State private var icon = PhThemeStore.chosenIcon
    @State private var iconError: String?
    @State private var hasKey = PhoneClaude.apiKey != nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                PhHeader(eyebrow: syncLine, title: "Voorkeuren", size: 46) {
                    if Ph.isGlas {
                        // Klaar is een rond vinkje.
                        Button { dismiss() } label: { Image(systemName: "checkmark") }
                            .buttonStyle(PhIconButtonStyle())
                            .accessibilityLabel("Klaar")
                    } else {
                    Button(Ph.caps("KLAAR")) { dismiss() }
                        .font(Ph.text(12, .semibold))
                        .phTracking(1.6)
                        .foregroundStyle(Ph.ink)
                        .frame(height: 44)
                    }
                }
                .padding(.top, 18)
                .padding(.bottom, 12)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        mailboxes
                        pages
                        privacy
                        agenda
                        time
                        claude
                    }
                    .padding(.horizontal, 16)
                }
                // Op het schuifvlak, niet op de inhoud: zo staat het sleutelveld ook vrij van het toetsenbord.
                .safeAreaPadding(.bottom, 24)
            }
            .phScreen()
            .toolbar(.hidden, for: .navigationBar)
            .background(PhSwipeBack())
            .navigationDestination(for: String.self) { account in
                PhoneMailboxPreferences(account: account)
            }
            .navigationDestination(for: Page.self) { page in
                PhonePreferencesPage(title: page.title) {
                    switch page {
                    case .inbox: inbox
                    case .sound: sounds
                    case .look: appIcon
                    }
                }
            }
        }
        .onChange(of: starRows) { _, value in sync.set(value, forKey: PhoneMailSettings.starRowsKey) }
        .onChange(of: lateDays) { _, value in sync.set(value, forKey: PhoneMailSettings.lateDaysKey) }
        .onChange(of: urgentDays) { _, value in sync.set(value, forKey: PhoneMailSettings.urgentDaysKey) }
        .onChange(of: density) { _, value in sync.set(value, forKey: PhoneMailSettings.densityKey) }
        .onChange(of: swipeLeft) { _, value in sync.set(value, forKey: PhoneMailSettings.swipeLeftKey) }
        .onChange(of: swipeRight) { _, value in sync.set(value, forKey: PhoneMailSettings.swipeRightKey) }
        .onChange(of: afterArchive) { _, value in sync.set(value, forKey: PhoneMailSettings.afterArchiveKey) }
        .onChange(of: images) { _, value in sync.set(value, forKey: PhoneMailSettings.imagesKey) }
        .onChange(of: clientTimer) { _, value in sync.set(value, forKey: PhoneMailSettings.clientTimerKey) }
        .onChange(of: faceID) { _, value in sync.set(value, forKey: PhoneLock.enabledKey) }
        .onChange(of: reminder) { _, value in
            sync.set(value, forKey: PhoneTimeReminder.enabledKey)
            if value { Task { await PhoneTimeReminder.requestPermission() } }
            PhoneTimeReminder.update(in: context)
        }
        .onChange(of: reminderHours) { _, value in
            sync.set(value, forKey: PhoneTimeReminder.hoursKey)
            PhoneTimeReminder.update(in: context)
        }
    }

    // MARK: Onderdelen

    /// Onderdelen met veel opties hebben een eigen scherm.
    private enum Page: CaseIterable {
        case inbox, sound, look

        var title: String {
            switch self {
            case .inbox: "Inbox"
            case .sound: "Geluid"
            case .look: "Weergave"
            }
        }

        var icon: String {
            switch self {
            case .inbox: "tray"
            case .sound: "speaker.wave.2"
            case .look: "circle.lefthalf.filled"
            }
        }
    }

    private var pages: some View {
        VStack(spacing: 0) {
            ForEach(Page.allCases, id: \.self) { page in
                NavigationLink(value: page) {
                    HStack(spacing: 12) {
                        Image(systemName: page.icon).font(.system(size: 16, weight: .medium)).frame(width: 24)
                        Text(page.title).font(Ph.text(15))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Ph.ink3)
                    }
                    .foregroundStyle(Ph.ink)
                    .padding(.horizontal, Ph.isGlas ? 20 : 14)
                    .frame(minHeight: 50)
                    .contentShape(PhRect())
                    .phRowLine()
                }
                .buttonStyle(.plain)
            }
        }
        .phFieldCard()
        .padding(.top, 10)
    }

    private var mailboxes: some View {
        let hidden = PhoneMailSettings.hiddenInAll(hiddenRaw)
        return VStack(alignment: .leading, spacing: 8) {
            section("Mailboxen")
            VStack(spacing: 0) {
                ForEach(gmail.accounts, id: \.self) { account in
                    NavigationLink(value: account) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                // Glas: de naam zoals hij overal staat, zonder hoofdletter erbij.
                                if Ph.isGlas {
                                    Text(gmail.displayName(account)).font(.geist(PhSize.body, .semibold)).foregroundStyle(Ph.ink)
                                } else {
                                    PhCaps(text: gmail.displayName(account), size: 13, color: Ph.ink)
                                }
                                Text(account).font(Ph.text(12.5)).foregroundStyle(Ph.ink2)
                            }
                            Spacer()
                            if hidden.contains(account) {
                                PhCaps(text: "Niet in Alle", size: 10, color: Ph.ink3)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Ph.ink3)
                        }
                        .padding(.horizontal, Ph.isGlas ? 20 : 14)
                        .frame(minHeight: 56)
                        .contentShape(PhRect())
                        .phRowLine()
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    Task { await gmail.signIn() }
                } label: {
                    HStack {
                        Image(systemName: "plus")
                        if !Ph.isGlas {
                            Text(Ph.caps("MAILBOX TOEVOEGEN")).font(Ph.text(12, .semibold)).phTracking(1.4)
                        }
                        Spacer()
                        if gmail.isSigningIn { ProgressView().tint(Ph.ink) }
                    }
                    .foregroundStyle(Ph.ink)
                    .padding(.horizontal, Ph.isGlas ? 20 : 14)
                    .frame(minHeight: 50)
                    .contentShape(PhRect())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mailbox toevoegen")
            }
            .phFieldCard()
            if let error = gmail.lastError {
                Text(error).font(Ph.text(13)).foregroundStyle(Ph.danger)
            }
        }
    }

    private var inbox: some View {
        VStack(spacing: 0) {
            choice("Weergave", selection: $density, options: [("ruim", "Ruim"), ("compact", "Compact")])
            toggle("Logo's bij afzenders", isOn: Binding(get: { mailLogos }, set: { value in
                mailLogos = value
                sync.set(value, forKey: SettingsKey.mailLogos)
            }))
            choice("Vegen naar links", selection: $swipeLeft,
                   options: [("archief", "Archief"), ("taak", "Taak"), ("ster", "Ster")])
            choice("Vegen naar rechts", selection: $swipeRight,
                   options: [("gelezen", "Gelezen"), ("tijd", "Tijd"), ("ster", "Ster")])
            choice("Na archiveren", selection: $afterArchive, options: [("volgende", "Volgende"), ("lijst", "Lijst")])
            stepper("Regels met ster zichtbaar", value: $starRows, range: 1...8)
            stepper("Oranje na dagen", value: $lateDays, range: 1...30)
            stepper("Rood na dagen", value: $urgentDays, range: 2...60)
        }
        .phFieldCard()
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 8) {
            section("Mail en privacy")
            VStack(spacing: 0) {
                row("Nieuwe mail vanuit") {
                    Menu {
                        ForEach(gmail.accounts, id: \.self) { account in
                            Button(gmail.displayName(account)) {
                                newFrom = account
                                sync.set(account, forKey: "phone.mail.newFrom")
                            }
                        }
                    } label: {
                        menuLabel(newFrom.isEmpty ? "Eerste" : gmail.displayName(newFrom))
                    }
                }
                row("Afbeeldingen laden") {
                    Menu {
                        Button("Altijd") { images = "altijd" }
                        Button("Bekende afzenders") { images = "bekend" }
                        Button("Nooit") { images = "nooit" }
                    } label: {
                        menuLabel(imagesTitle)
                    }
                }
                toggle("Ontgrendelen met Face ID", isOn: $faceID)
            }
            .phFieldCard()
        }
    }

    private var time: some View {
        VStack(alignment: .leading, spacing: 8) {
            section("Tijd")
            VStack(spacing: 0) {
                toggle("Herinnering om 17:00", isOn: $reminder)
                if reminder {
                    stepper("Onder uren", value: $reminderHours, range: 1...12, suffix: ":00")
                }
                toggle("Timer bij openen klantmail", isOn: $clientTimer)
            }
            .phFieldCard()
        }
    }

    private var sounds: some View {
        VStack(spacing: 0) {
            PhoneSoundRow(title: "Mail versturen", name: PhSounds.sent)
            PhoneSoundRow(title: "Geopende mail archiveren", name: PhSounds.splash)
            PhoneSoundRow(title: "Archiveren in de lijst", name: PhSounds.poof)
            PhoneSoundRow(title: "Nieuwe afspraak", name: PhSounds.added)
        }
        .phFieldCard()
    }

    private var agenda: some View {
        VStack(alignment: .leading, spacing: 8) {
            section("Agenda")
            VStack(spacing: 0) {
                choice("Navigeren met", selection: Binding(get: { navigationApp }, set: { value in
                    navigationApp = value
                    sync.set(value, forKey: PhoneNavigationApp.key)
                }), options: PhoneNavigationApp.allCases.map { ($0.rawValue, $0.title) })
            }
            .phFieldCard()
        }
    }

    private var claude: some View {
        VStack(alignment: .leading, spacing: 8) {
            section("Claude")
            VStack(alignment: .leading, spacing: 10) {
                PhSegmented(items: [.init(value: "claude-opus-5-5", title: "Opus"),
                                    .init(value: "claude-sonnet-5-5", title: "Sonnet"),
                                    .init(value: "claude-haiku-5-5", title: "Haiku")],
                            selection: Binding(get: { model }, set: { value in
                                model = value
                                sync.set(value, forKey: PhoneClaude.modelKey)
                            }), height: 36)
                if Ph.isGlas {
                    // Glas: een sleutel (oranje als hij bewaard is), het veld en een rond vinkje om te bewaren.
                    HStack(spacing: PhSize.gap) {
                        HStack(spacing: 10) {
                            Image(systemName: "key.fill").font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(hasKey ? Ph.lime : Ph.ink3)
                                .accessibilityLabel(hasKey ? "Sleutel bewaard" : "Geen sleutel")
                            SecureField("", text: $claudeKey).font(Ph.text(15)).accessibilityLabel("Sleutel")
                        }
                        .padding(.horizontal, 16)
                        .frame(height: PhSize.rowSmall)
                        .background(Capsule().fill(Ph.pill))
                        Button {
                            PhoneClaude.setAPIKey(claudeKey)
                            claudeKey = ""
                            hasKey = PhoneClaude.apiKey != nil
                        } label: { Image(systemName: "checkmark") }
                        .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                        .disabled(claudeKey.isEmpty)
                        .accessibilityLabel("Bewaar")
                    }
                } else {
                HStack(spacing: 8) {
                    SecureField(hasKey ? "Opgeslagen" : "Sleutel", text: $claudeKey)
                        .font(Ph.text(15))
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .phWell(Ph.card)
                        .overlay(PhRect().strokeBorder(Ph.edge, lineWidth: 1))
                    Button(Ph.caps("BEWAAR")) {
                        PhoneClaude.setAPIKey(claudeKey)
                        claudeKey = ""
                        hasKey = PhoneClaude.apiKey != nil
                    }
                    .buttonStyle(PhSecondaryStyle(height: 44))
                    .frame(width: 90)
                }
                PhCaps(text: hasKey ? "In de sleutelhanger" : "Geen sleutel", size: 10,
                       color: hasKey ? Ph.olive : Ph.danger)
                }
            }
            .padding(.vertical, 14).padding(.horizontal, Ph.isGlas ? 20 : 14)
            .phFieldCard()
        }
    }

    private var imagesTitle: String {
        switch images {
        case "bekend": return "Bekende afzenders"
        case "nooit": return "Nooit"
        default: return "Altijd"
        }
    }

    private var syncLine: String {
        guard sync.isAvailable else { return "Geen iCloud" }
        guard let date = sync.lastSync else { return "iCloud" }
        let source = sync.lastSource.map { " · \($0)" } ?? ""
        return "iCloud · " + DutchDate.time(date) + source
    }

    // MARK: Bouwstenen

    private func section(_ title: String) -> some View {
        PhCaps(text: title).padding(.top, 10).padding(.horizontal, Ph.isGlas ? 0 : 2)
    }

    private func menuLabel(_ title: String) -> some View {
        HStack(spacing: 6) {
            PhCaps(text: title, size: 12, color: Ph.ink)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Ph.ink)
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).font(Ph.text(15)).foregroundStyle(Ph.ink)
            Spacer()
            content()
        }
        .padding(.horizontal, Ph.isGlas ? 20 : 14)
        .frame(minHeight: 50)
        .phRowLine()
    }

    /// Kleur (via iCloud) en het app-icoon (alleen deze telefoon: iOS meldt de wissel zelf). Het is de keuze voor
    /// licht; staat het systeem op donker, dan is het Donker (`PhThemeStore`), en het icoon ook (donkere variant).
    private var appIcon: some View {
        VStack(alignment: .leading, spacing: 0) {
            choice("Kleur", selection: Binding(get: { PhThemeStore.shared.chosen.rawValue }, set: { value in
                PhThemeStore.shared.set(PhAccent(rawValue: value) ?? .limoen)
                sync.set(value, forKey: PhThemeStore.key)
            }), options: PhThemeStore.lightChoices.map { ($0.rawValue, $0.title) })
            choice("App-icoon", selection: Binding(get: { icon }, set: setIcon),
                   // Het gewone icoon ("") is Glas: iOS wisselt zelf tussen licht en donker, zonder melding.
                   options: [("", "Glas"), ("AppIconPapier", "Papier"), ("AppIconLimoen", "Limoen"),
                            ("AppIconOranje", "Oranje"), ("AppIconBlauw", "Blauw")])
            if let iconError {
                Text(iconError)
                    .font(Ph.text(13))
                    .foregroundStyle(Ph.urgent)
                    .padding(.horizontal, Ph.isGlas ? 20 : 14)
                    .padding(.vertical, 10)
            }
        }
        .phFieldCard()
    }

    private func setIcon(_ name: String) {
        guard UIApplication.shared.supportsAlternateIcons, name != icon else { return }
        let previous = icon
        icon = name
        iconError = nil
        PhThemeStore.chosenIcon = name
        UIApplication.shared.setAlternateIconName(name.isEmpty ? nil : name) { error in
            guard let error else { return }
            Task { @MainActor in
                icon = previous
                PhThemeStore.chosenIcon = previous
                iconError = error.localizedDescription
            }
        }
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).font(Ph.text(15)).foregroundStyle(Ph.ink) }
            .toggleStyle(PhToggleStyle())
            .padding(.horizontal, Ph.isGlas ? 20 : 14)
            .frame(minHeight: 50)
            .phRowLine()
    }

    /// Een keuze uit een paar waarden: de naam erboven, het spoor eronder.
    private func choice(_ title: String, selection: Binding<String>, options: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Ph.text(15)).foregroundStyle(Ph.ink)
            PhSegmented(items: options.map { PhSegmented<String>.Item(value: $0.0, title: $0.1) }, selection: selection,
                        height: 32)
        }
        .padding(.horizontal, Ph.isGlas ? 20 : 14)
        .padding(.vertical, 10)
        .phRowLine()
    }

    private func stepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, suffix: String = "") -> some View {
        row(title) {
            HStack(spacing: 0) {
                Button { value.wrappedValue = max(range.lowerBound, value.wrappedValue - 1) } label: {
                    // Zonder vorm telt bij .plain alleen het tekentje zelf als tikvlak.
                    Image(systemName: "minus").frame(width: 44, height: 38).contentShape(PhRect())
                }
                .accessibilityLabel("Minder")
                Text("\(value.wrappedValue)\(suffix)")
                    .font(Ph.poster(22))
                    .padding(.horizontal, suffix.isEmpty ? 0 : 4)
                    .frame(minWidth: 32, minHeight: 38)
                    .background(Ph.card)
                Button { value.wrappedValue = min(range.upperBound, value.wrappedValue + 1) } label: {
                    Image(systemName: "plus").frame(width: 44, height: 38).contentShape(PhRect())
                }
                .accessibilityLabel("Meer")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Ph.ink)
            .phWell()
        }
    }
}

/// Een onderdeel van Voorkeuren op een eigen scherm.
private struct PhonePreferencesPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            PhBackBar(title: "Voorkeuren", action: { dismiss() })
                .padding(.top, Ph.isGlas ? 12 : 0)   // in de ronde hoek even ver van boven als van opzij
            PhHeader(eyebrow: nil, title: title, size: 46)
                .padding(.bottom, 14)
            ScrollView {
                content
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
            }
        }
        .phScreen()
        .toolbar(.hidden, for: .navigationBar)
        .background(PhSwipeBack())
    }
}

/// Eén geluid: hoe hard (50% klinkt half zo hard als 100%). Na het schuiven klinkt het vanzelf, en nog eens met de knop.
private struct PhoneSoundRow: View {
    let title: String
    let name: String
    @AppStorage private var volume: Double
    @State private var example: Task<Void, Never>?

    init(title: String, name: String) {
        self.title = title
        self.name = name
        _volume = AppStorage(wrappedValue: PhSounds.standardVolume, PhSounds.volumeKey(name))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).foregroundStyle(Ph.ink)
                Spacer()
                Text("\(Int((volume * 100).rounded()))%").monospacedDigit().foregroundStyle(Ph.ink2)
            }
            .font(Ph.text(15))
            HStack(spacing: PhSize.rowGap) {
                Slider(value: $volume, in: 0...1, step: 0.05) { Text(title) }.tint(Ph.lime)
                Button { PhSounds.play(name) } label: { Image(systemName: "play.fill") }
                    .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                    .accessibilityLabel("Laat horen")
            }
        }
        .padding(.horizontal, Ph.isGlas ? 20 : 14)
        .padding(.vertical, 10)
        .phRowLine()
        .onChange(of: volume) { _, value in
            PhonePreferencesSync.shared.set(value, forKey: PhSounds.volumeKey(name))
            example?.cancel()
            example = Task {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { PhSounds.play(name) }
            }
        }
    }
}

/// Eén mailbox: de korte naam, de afzendernaam (dezelfde als op de Mac), of hij in Alle staat, en verwijderen.
struct PhoneMailboxPreferences: View {
    let account: String
    @Environment(\.dismiss) private var dismiss
    private let gmail = PhoneGmail.shared
    private let sync = PhonePreferencesSync.shared
    private static let senderNamesKey = "mail.senderName"

    @AppStorage(PhoneMailSettings.hiddenInAllKey) private var hiddenRaw = ""
    @State private var shortName = ""
    @State private var senderName = ""
    @State private var confirmRemove = false

    private var inAll: Binding<Bool> {
        Binding(get: { !PhoneMailSettings.hiddenInAll(hiddenRaw).contains(account) }, set: { show in
            var hidden = PhoneMailSettings.hiddenInAll(hiddenRaw)
            if show { hidden.remove(account) } else { hidden.insert(account) }
            hiddenRaw = hidden.sorted().joined(separator: "\n")
            sync.set(hiddenRaw, forKey: PhoneMailSettings.hiddenInAllKey)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            PhBackBar(title: "Voorkeuren", action: { dismiss() })
                .padding(.top, Ph.isGlas ? 12 : 0)   // in de ronde hoek even ver van boven als van opzij
            PhHeader(eyebrow: "Mailbox", title: gmail.displayName(account), size: 46)
                .padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(spacing: 0) {
                        PhFieldRow(label: "Kort") {
                            TextField("", text: $shortName)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .onSubmit(saveShortName)
                        }
                        PhFieldRow(label: "Afzender") {
                            TextField("", text: $senderName)
                                .autocorrectionDisabled()
                                .onSubmit(saveSenderName)
                        }
                        PhFieldRow(label: "Adres") {
                            Text(account).foregroundStyle(Ph.ink2).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                    .font(Ph.text(15))
                    .foregroundStyle(Ph.ink)
                    .phFieldCard()

                    PhEyebrow(text: "Gedrag").padding(.top, 6)
                    Toggle(isOn: inAll) { Text("Tonen in Alle").font(Ph.text(15)).foregroundStyle(Ph.ink) }
                        .toggleStyle(PhToggleStyle())
                        .padding(.horizontal, Ph.isGlas ? 20 : 14)
                        .frame(minHeight: 50)
                        .phFieldCard()

                    if !Ph.isGlas {
                        Button {
                            confirmRemove = true
                        } label: {
                            Label(Ph.caps("MAILBOX VERWIJDEREN"), systemImage: "trash")
                        }
                        .buttonStyle(PhSecondaryStyle(height: 48, tint: Ph.danger))
                        .padding(.top, 10)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        // Glas: de prullenbak rond, rechtsonder bij de duim; de vraag komt uit die knop.
        .overlay(alignment: .bottomTrailing) {
            ZStack {
                if Ph.isGlas {
                    Button { confirmRemove = true } label: { Image(systemName: "trash").foregroundStyle(Ph.danger) }
                        .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                        .accessibilityLabel("Mailbox verwijderen")
                }
            }
            .confirmationDialog("Mailbox verwijderen", isPresented: $confirmRemove) {
                Button("Verwijderen", role: .destructive) {
                    gmail.remove(account)
                    dismiss()
                }
            }
            .padding(.trailing, PhSize.pad)
            .padding(.bottom, 14)
        }
        // De prullenbak blijft onderin als je typt; de velden staan bovenaan en hoeven niet op te schuiven.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .phScreen()
        .toolbar(.hidden, for: .navigationBar)
        .background(PhSwipeBack())
        .onAppear {
            let names = UserDefaults.standard.dictionary(forKey: PhoneGmail.displayNamesKey) as? [String: String] ?? [:]
            shortName = names[account] ?? ""
            let senders = UserDefaults.standard.dictionary(forKey: Self.senderNamesKey) as? [String: String] ?? [:]
            senderName = senders[account] ?? ""
        }
        .onDisappear {
            saveShortName()
            saveSenderName()
        }
    }

    private func saveShortName() {
        guard gmail.accounts.contains(account) else { return }
        let names = UserDefaults.standard.dictionary(forKey: PhoneGmail.displayNamesKey) as? [String: String] ?? [:]
        let trimmed = shortName.trimmingCharacters(in: .whitespaces)
        guard (names[account] ?? "") != trimmed else { return }
        gmail.setDisplayName(trimmed, for: account)
    }

    private func saveSenderName() {
        guard gmail.accounts.contains(account) else { return }
        var names = UserDefaults.standard.dictionary(forKey: Self.senderNamesKey) as? [String: String] ?? [:]
        let trimmed = senderName.trimmingCharacters(in: .whitespaces)
        guard (names[account] ?? "") != trimmed else { return }
        if trimmed.isEmpty { names[account] = nil } else { names[account] = trimmed }
        sync.set(names, forKey: Self.senderNamesKey)
    }
}
