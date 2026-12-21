import AppKit
import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Security
import SwiftData
import UniformTypeIdentifiers
import WerkbankCore

// MARK: - Fouten

enum GmailError: LocalizedError {
    case notConfigured
    case notSignedIn
    case signInCancelled
    case signInFailed(String)
    case sessionExpired
    case http(Int, String?)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Gmail is nog niet gekoppeld: GOOGLE_CLIENT_ID ontbreekt (zie README, \"Gmail koppelen\")."
        case .notSignedIn:
            return "Je bent niet ingelogd bij Gmail."
        case .signInCancelled:
            return "Inloggen is geannuleerd."
        case .signInFailed(let reason):
            return "Inloggen bij Google is mislukt: \(reason)"
        case .sessionExpired:
            return "Je Google-sessie is verlopen. Log opnieuw in."
        case let .http(status, message):
            return "Gmail antwoordde met fout \(status)" + (message.map { ": \($0)" } ?? ".")
        case .invalidResponse:
            return "Onverwacht antwoord van Google."
        }
    }
}

// MARK: - Sleeptype

extension UTType {
    /// Zie `UTExportedTypeDeclarations` in project.yml.
    static let gmailMessage = UTType(exportedAs: "nl.itgwerkbank.gmail-message")
}

// MARK: - Sleutelhanger

private enum Keychain {
    static let service = "Werkbank.Gmail"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, account: String) {
        SecItemDelete(query(account) as CFDictionary)
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

/// Geeft het inlogvenster van Google een venster om aan te hangen.
private final class WebAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
    }
}

// MARK: - Sessie

/// Inloggen bij Gmail (OAuth met PKCE), de inbox ophalen en mails archiveren.
/// De refresh-token staat in de sleutelhanger; er staat geen wachtwoord of client secret in de app.
@MainActor
@Observable
final class GmailSession {
    static let shared = GmailSession()

    enum State: Equatable { case signedOut, signingIn, signedIn }

    private(set) var state: State = .signedOut
    /// Gekoppelde mailboxen (e-mailadressen) en welke daarvan nu in het paneel staat.
    private(set) var accounts: [String] = []
    private(set) var activeAccount: String?
    var emailAddress: String? { activeAccount }
    /// Mailboxen die samen in één lijst staan (⌘-klik op de tabs, of ⌥⌘0 voor alle). Minder dan twee: gewoon de actieve.
    private(set) var combinedAccounts: [String] = []
    var isCombined: Bool { combinedAccounts.count > 1 }
    var isAllCombined: Bool { isCombined && Set(combinedAccounts) == Set(accounts) }
    /// `true` terwijl het inlogvenster voor een (extra) account open staat.
    private(set) var isAddingAccount = false
    private(set) var messages: [GmailMessageSummary] = []
    private(set) var isLoading = false
    private(set) var busyMessageIDs: Set<String> = []
    private(set) var lastError: String?

    @ObservationIgnored private var bodyCache: [String: String] = [:]
    @ObservationIgnored private var rawCache: [String: Data] = [:]
    @ObservationIgnored private var prefetchedThreads: [String: (date: Date, messages: [GmailThreadMessage])] = [:]
    @ObservationIgnored private var rawCacheOrder: [String] = []
    private static let rawCacheLimit = 40
    /// Laatst opgehaalde inbox per mailbox, zodat schakelen direct iets toont.
    @ObservationIgnored private var messageCache: [String: [GmailMessageSummary]] = [:]
    /// Koppen die al eens zijn opgehaald (mailmodus, meldingen): verversen haalt alleen op wat nieuw is.
    private let headerCache = GmailHeaderCache()
    /// Per mailbox de laadbeurt die nu loopt en sinds wanneer.
    @ObservationIgnored private var loading: [String: (token: UUID, since: Date)] = [:]
    /// Wanneer de inbox het laatst is opgevraagd (`reloadIfStale`).
    @ObservationIgnored private var lastReload: Date?
    /// Access-token per mailbox (sleutel "" is de oude enkele token).
    @ObservationIgnored private var tokenCache: [String: (token: String, expiry: Date)] = [:]
    /// Bij welke mailbox een bericht of gesprek hoort, zodat acties de juiste token gebruiken (ook in de gecombineerde lijst).
    @ObservationIgnored private var messageAccount: [String: String] = [:]
    @ObservationIgnored private var inboxSaveTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchQueue: [(id: String, account: String?)] = []
    @ObservationIgnored private var prefetchWorker: Task<Void, Never>?
    @ObservationIgnored private var prefetchTried: Set<String> = []
    @ObservationIgnored private var authSession: ASWebAuthenticationSession?
    @ObservationIgnored private let presenter = WebAuthPresenter()

    /// Vóór het schakelen tussen mailboxen stond hier één token; dat blijft werken tot het naar een adres is verhuisd.
    private static let legacyAccount = "refreshToken"
    private static let accountsKey = "gmail.accounts"
    private static let activeKey = "gmail.activeAccount"
    private static let combinedKey = "gmail.combined"          // oud: alles of niets
    private static let combinedAccountsKey = "gmail.combinedAccounts"
    private static let inboxPageSize = "40"

    private static func tokenAccount(_ email: String) -> String { "refreshToken:\(email)" }

    /// Voor Gmail en het inloggen: nooit een antwoord uit de cache (dan zou nieuwe mail pas na opnieuw starten
    /// verschijnen), en na 30 seconden zonder antwoord opgeven in plaats van te blijven wachten.
    nonisolated private static let http: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }()

    private init() {
        let defaults = UserDefaults.standard
        // Testmodus (`-memoryStore`): op de Mac geen Gmail (er is daar geen verzonnen Gmail), dus geen echte mailboxen.
        accounts = TestMode.isOn ? [] : (defaults.stringArray(forKey: Self.accountsKey) ?? []).filter {
            Keychain.read(Self.tokenAccount($0)) != nil
        }
        let saved = defaults.string(forKey: Self.activeKey)
        activeAccount = saved.flatMap { accounts.contains($0) ? $0 : nil } ?? accounts.first
        let savedCombination = defaults.stringArray(forKey: Self.combinedAccountsKey)
            ?? (defaults.bool(forKey: Self.combinedKey) ? accounts : [])
        let combination = accounts.filter(savedCombination.contains)
        combinedAccounts = combination.count > 1 ? combination : []
        if hasAnyAccount {
            state = .signedIn
            restoreInbox()
        }
    }

    private var hasAnyAccount: Bool { !accounts.isEmpty || Keychain.read(Self.legacyAccount) != nil }

    private func refreshToken(for account: String?) -> String? {
        if let account, !account.isEmpty { return Keychain.read(Self.tokenAccount(account)) }
        return Keychain.read(Self.legacyAccount)
    }

    /// De mailbox waar een bericht (of gesprek) bij hoort; zonder bekend adres de actieve.
    func account(for id: String) -> String? { messageAccount[id] ?? activeAccount }
    /// De mailbox van een bericht als die bekend is (zonder terug te vallen op de actieve).
    func knownAccount(for id: String) -> String? { messageAccount[id] }

    /// Onthoudt de mailbox van een bericht dat niet uit de lijst komt (bijvoorbeeld een mailpaneel).
    func note(account: String?, forMessageID id: String) {
        if let account { messageAccount[id] = account }
    }

    /// Korte naam voor een tabblad of label: het deel voor de @.
    static func shortName(_ email: String) -> String { email.split(separator: "@").first.map(String.init) ?? email }

    /// Eigen namen voor de tabs (leeg: het deel voor de @).
    private(set) var displayNames: [String: String] =
        UserDefaults.standard.dictionary(forKey: "gmail.displayNames") as? [String: String] ?? [:]

    /// Na het overnemen van voorkeuren van een andere Mac.
    func reloadDisplayNames() {
        displayNames = UserDefaults.standard.dictionary(forKey: "gmail.displayNames") as? [String: String] ?? [:]
    }

    func displayName(_ email: String) -> String {
        let name = displayNames[email]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? Self.shortName(email) : name
    }

    func rename(_ email: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        displayNames[email] = trimmed.isEmpty ? nil : trimmed
        UserDefaults.standard.set(displayNames, forKey: "gmail.displayNames")
    }

    /// Wat het paneel toont: de mailbox zelf, of alle mailboxen op datum.
    private func refreshVisible() {
        let visible = isCombined
            ? combinedAccounts.flatMap { messageCache[$0] ?? [] }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            : messageCache[activeAccount ?? ""] ?? []
        // Alleen toewijzen als er iets veranderde: verversen (elke twee minuten) tekent anders alle rijen opnieuw.
        if visible != messages { messages = visible }
    }

    private func removeThreadFromLists(_ threadID: String) {
        MailNotifier.shared.noteHandled(threadID: threadID)
        MailColumnsStore.shared.removeThread(threadID)
        // Ook uit de mailmodus (van elk venster) en zijn bewaarde lijst, als het ergens anders gebeurde.
        MailModeStore.all.forEach { $0.archivedOutside(threadID: threadID) }
        for key in Array(messageCache.keys) { messageCache[key]?.removeAll { $0.threadID == threadID } }
        refreshVisible()
        saveInboxLater()
    }

    // MARK: Bewaarde inbox

    private struct StoredInbox: Codable {
        var lists: [String: [GmailMessageSummary]]
    }

    /// De inbox van de vorige keer: meteen zichtbaar bij het starten, tot Gmail is bijgewerkt (alleen op deze Mac).
    private func restoreInbox() {
        guard let file = Self.inboxFile, let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode(StoredInbox.self, from: data) else { return }
        for (key, list) in stored.lists where key.isEmpty || accounts.contains(key) {
            messageCache[key] = list
            for summary in list {
                messageAccount[summary.id] = key
                messageAccount[summary.threadID] = key
            }
        }
        refreshVisible()
    }

    /// Even later en buiten de hoofdthread bewaren.
    private func saveInboxLater() {
        inboxSaveTask?.cancel()
        let stored = StoredInbox(lists: messageCache)
        inboxSaveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let file = GmailSession.inboxFile,
                  let data = try? JSONEncoder().encode(stored) else { return }
            try? data.write(to: file, options: .atomic)
        }
    }

    private nonisolated static var inboxFile: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let folder = base.appendingPathComponent("Werkbank", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("GmailInbox.json")
    }

    private func persistAccounts() {
        let defaults = UserDefaults.standard
        defaults.set(accounts, forKey: Self.accountsKey)
        defaults.set(activeAccount, forKey: Self.activeKey)
        defaults.set(combinedAccounts, forKey: Self.combinedAccountsKey)
        defaults.removeObject(forKey: Self.combinedKey)
    }

    // MARK: Configuratie

    static var clientID: String {
        (Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var isConfigured: Bool { GoogleOAuth.redirectScheme(forClientID: Self.clientID) != nil }

    // MARK: Inloggen

    /// Voegt een mailbox toe (en maakt hem actief). Google vraagt altijd welk account je wilt gebruiken.
    func signIn() async {
        guard isConfigured, let redirectURI = GoogleOAuth.redirectURI(forClientID: Self.clientID),
              let scheme = GoogleOAuth.redirectScheme(forClientID: Self.clientID) else {
            lastError = GmailError.notConfigured.localizedDescription
            return
        }
        if !hasAnyAccount { state = .signingIn }
        isAddingAccount = true
        lastError = nil
        defer { isAddingAccount = false }
        do {
            let verifier = Self.randomToken()
            let challenge = Base64URL.encode(Data(SHA256.hash(data: Data(verifier.utf8))))
            let expectedState = Self.randomToken()
            guard let url = GoogleOAuth.authorizationURL(clientID: Self.clientID, codeChallenge: challenge,
                                                          state: expectedState, selectAccount: true) else {
                throw GmailError.notConfigured
            }

            let callback = try await authenticate(url: url, callbackScheme: scheme)
            let redirect = GoogleOAuth.parseRedirect(callback)
            if let error = redirect.error {
                throw error == "access_denied" ? GmailError.signInCancelled : GmailError.signInFailed(error)
            }
            guard redirect.state == expectedState, let code = redirect.code else {
                throw GmailError.signInFailed("ongeldig antwoord van Google")
            }

            let tokens = try await tokenRequest(["grant_type": "authorization_code",
                                                 "code": code,
                                                 "code_verifier": verifier,
                                                 "redirect_uri": redirectURI,
                                                 "client_id": Self.clientID])
            guard let refresh = tokens.refreshToken else {
                throw GmailError.signInFailed("Google gaf geen refresh-token terug")
            }
            guard let email = try await profileEmail(accessToken: tokens.accessToken) else {
                throw GmailError.signInFailed("het e-mailadres van het account is onbekend")
            }
            #if KLANT
            // Klantversie: alleen accounts van de domeinen in de build.
            guard License.allows(email: email, domains: KlantLicentie.domeinen) else {
                Self.revoke(refresh)
                throw GmailError.signInFailed("\(email) mag deze versie niet gebruiken")
            }
            #endif
            // Zelfde account nogmaals toevoegen vervangt alleen de token.
            Keychain.write(refresh, account: Self.tokenAccount(email))
            if !accounts.contains(email) { accounts.append(email) }
            activeAccount = email
            combinedAccounts = []
            persistAccounts()
            tokenCache[email] = (tokens.accessToken, Date().addingTimeInterval(tokens.expiresIn))
            refreshVisible()
            state = .signedIn
            await reload()
        } catch GmailError.signInCancelled {
            state = hasAnyAccount ? .signedIn : .signedOut
        } catch {
            state = hasAnyAccount ? .signedIn : .signedOut
            lastError = error.localizedDescription
        }
    }

    /// Schakelt het paneel naar een andere gekoppelde mailbox.
    func switchAccount(to email: String) async {
        guard accounts.contains(email), email != activeAccount || isCombined else { return }
        activeAccount = email
        combinedAccounts = []
        persistAccounts()
        refreshVisible()
        lastError = nil
        await reload()
    }

    /// Alle mailboxen samen in één lijst.
    func showCombined() async {
        guard accounts.count > 1, !isAllCombined else { return }
        combinedAccounts = accounts
        persistAccounts()
        refreshVisible()
        lastError = nil
        await reload()
    }

    /// ⌘-klik op een tab: zet de mailbox erbij in de gecombineerde lijst, of haalt hem eruit.
    /// Blijft er één over, dan is dat gewoon weer de actieve mailbox.
    func toggleInCombination(_ email: String) async {
        guard accounts.contains(email) else { return }
        var selection = isCombined ? combinedAccounts : [activeAccount].compactMap { $0 }
        if selection.contains(email) {
            selection.removeAll { $0 == email }
        } else {
            selection.append(email)
        }
        selection = accounts.filter(selection.contains)   // vaste volgorde, zoals de tabs
        if selection.count > 1 {
            combinedAccounts = selection
        } else {
            combinedAccounts = []
            if let only = selection.first { activeAccount = only }
        }
        persistAccounts()
        refreshVisible()
        lastError = nil
        await reload()
    }

    /// Trekt de toegang bij Google in (best effort).
    private static func revoke(_ refresh: String) {
        Task.detached {
            var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data("token=\(Self.formEncode(refresh))".utf8)
            _ = try? await Self.http.data(for: request)
        }
    }

    /// Koppelt een mailbox los (en trekt de toegang bij Google in).
    func removeAccount(_ email: String) {
        if let refresh = Keychain.read(Self.tokenAccount(email)) { Self.revoke(refresh) }
        Keychain.delete(Self.tokenAccount(email))
        accounts.removeAll { $0 == email }
        messageCache[email] = nil
        headerCache.forget(account: email)
        Task.detached(priority: .utility) { MailDiskCache.remove(account: email) }
        saveInboxLater()
        tokenCache[email] = nil
        if activeAccount == email { activeAccount = accounts.first }
        combinedAccounts.removeAll { $0 == email }
        if combinedAccounts.count < 2 { combinedAccounts = [] }
        state = hasAnyAccount ? .signedIn : .signedOut
        persistAccounts()
        refreshVisible()
        if activeAccount != nil { Task { await reload() } }
    }

    func signOut() {
        if let account = activeAccount {
            removeAccount(account)
        } else {
            Keychain.delete(Self.legacyAccount)
            tokenCache[""] = nil
            messageCache[""] = nil
            headerCache.forget(account: "")
            Task.detached(priority: .utility) { MailDiskCache.remove(account: "") }
            saveInboxLater()
            refreshVisible()
            state = .signedOut
        }
    }

    /// Verhuist de enkele token van vóór het schakelen naar een token per e-mailadres.
    func migrateLegacyIfNeeded() async {
        guard accounts.isEmpty, let legacy = Keychain.read(Self.legacyAccount) else { return }
        do {
            let tokens = try await tokenRequest(["grant_type": "refresh_token",
                                                 "refresh_token": legacy,
                                                 "client_id": Self.clientID])
            guard let email = try await profileEmail(accessToken: tokens.accessToken) else { return }
            Keychain.write(legacy, account: Self.tokenAccount(email))
            Keychain.delete(Self.legacyAccount)
            accounts = [email]
            activeAccount = email
            persistAccounts()
            tokenCache[email] = (tokens.accessToken, Date().addingTimeInterval(tokens.expiresIn))
        } catch GmailError.sessionExpired {
            Keychain.delete(Self.legacyAccount)
            state = .signedOut
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else if let authError = error as? ASWebAuthenticationSessionError, authError.code == .canceledLogin {
                    continuation.resume(throwing: GmailError.signInCancelled)
                } else {
                    continuation.resume(throwing: error ?? GmailError.invalidResponse)
                }
            }
            session.presentationContextProvider = presenter
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            if !session.start() {
                continuation.resume(throwing: GmailError.signInFailed("het inlogvenster kon niet worden geopend"))
            }
        }
    }

    // MARK: Tokens

    private func tokenRequest(_ parameters: [String: String]) async throws -> GoogleOAuth.TokenResponse {
        var request = URLRequest(url: URL(string: GoogleOAuth.tokenEndpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(parameters.map { "\($0.key)=\(Self.formEncode($0.value))" }
            .joined(separator: "&").utf8)
        let (data, _) = try await Self.http.data(for: request)
        if let tokens = GoogleOAuth.parseTokenResponse(data) { return tokens }
        if let error = GoogleOAuth.parseError(data) {
            throw error.requiresNewSignIn ? GmailError.sessionExpired
                                          : GmailError.signInFailed(error.description ?? error.code)
        }
        throw GmailError.invalidResponse
    }

    private func validAccessToken(account: String?) async throws -> String {
        let key = account ?? ""
        if let cached = tokenCache[key], cached.expiry > Date().addingTimeInterval(60) { return cached.token }
        guard let refresh = refreshToken(for: account) else { throw GmailError.notSignedIn }
        do {
            let tokens = try await tokenRequest(["grant_type": "refresh_token",
                                                 "refresh_token": refresh,
                                                 "client_id": Self.clientID])
            tokenCache[key] = (tokens.accessToken, Date().addingTimeInterval(tokens.expiresIn))
            return tokens.accessToken
        } catch GmailError.sessionExpired {
            // De toegang is ingetrokken of verlopen: dit account moet opnieuw worden toegevoegd.
            if let account { removeAccount(account) } else { signOut() }
            throw GmailError.sessionExpired
        }
    }

    private static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Base64URL.encode(Data(bytes))
    }

    private nonisolated static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    // MARK: Gmail API

    private func api(_ path: String, query: [URLQueryItem] = [], method: String = "GET",
                     body: Data? = nil, account: String? = nil, isRetry: Bool = false,
                     attempt: Int = 0) async throws -> Data {
        let account = account ?? activeAccount
        let token = try await validAccessToken(account: account)
        var components = URLComponents(string: "https://gmail.googleapis.com/gmail/v1/users/me/\(path)")!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await Self.http.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GmailError.invalidResponse }
        if http.statusCode == 401, !isRetry {
            tokenCache[account ?? ""] = nil   // verlopen of ingetrokken: één keer opnieuw met een verse token
            return try await api(path, query: query, method: method, body: body, account: account, isRetry: true)
        }
        // Te veel tegelijk of per seconde (Gmail telt per mailbox): even wachten, oplopend en wat gespreid, en opnieuw.
        // Anders valt zo'n mail stil uit de lijst.
        if attempt < 3, Self.isRateLimited(status: http.statusCode, data: data) {
            try await Task.sleep(for: .seconds(0.6 * Double(1 << attempt) + Double.random(in: 0...0.3)))
            return try await api(path, query: query, method: method, body: body, account: account, isRetry: isRetry,
                                 attempt: attempt + 1)
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
            throw GmailError.http(http.statusCode, message)
        }
        return data
    }

    /// 429, of 403 met als reden een snelheidslimiet (de andere 403's, zoals geen toegang, niet opnieuw proberen).
    private nonisolated static func isRateLimited(status: Int, data: Data) -> Bool {
        if status == 429 { return true }
        guard status == 403,
              let error = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any],
              let errors = error["errors"] as? [[String: Any]] else { return false }
        return errors.contains { ["rateLimitExceeded", "userRateLimitExceeded"].contains($0["reason"] as? String ?? "") }
    }

    /// Het e-mailadres bij een access-token (rechtstreeks, los van het actieve account).
    private func profileEmail(accessToken: String) async throws -> String? {
        var request = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await Self.http.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw GmailError.invalidResponse }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["emailAddress"] as? String
    }

    /// Haalt de inbox (nieuwste eerst, één rij per gesprek) opnieuw op; in de gecombineerde weergave van alle mailboxen.
    /// `force` (de knop Verversen): ook als er nog een laadbeurt loopt.
    func reload(force: Bool = false) async {
        guard state == .signedIn else { return }
        lastReload = Date()
        let keys = isCombined ? combinedAccounts : [activeAccount ?? ""]
        await withTaskGroup(of: Void.self) { group in
            for key in keys { group.addTask { await self.reload(key: key, force: force) } }
        }
    }

    /// Terug in de app of na de slaapstand: verversen als dat langer dan `seconds` geleden is.
    func reloadIfStale(after seconds: TimeInterval) async {
        if let lastReload, Date().timeIntervalSince(lastReload) < seconds { return }
        await reload()
    }

    private func reload(key: String, force: Bool) async {
        // Loopt er al een: niet nog een, tenzij die al anderhalve minuut bezig is (een verbinding die bleef hangen, na
        // de slaapstand of een ander netwerk) of de knop werd gebruikt. De oude telt dan niet meer als hij terugkomt.
        if let running = loading[key], !force, Date().timeIntervalSince(running.since) < 90 { return }
        let account: String? = key.isEmpty ? nil : key
        let token = UUID()
        loading[key] = (token, Date())
        isLoading = true
        defer {
            if loading[key]?.token == token { loading[key] = nil }
            isLoading = !loading.isEmpty
        }
        do {
            // Tegelijk: welke inboxmails ongelezen zijn. Een bekende mail verandert verder niet (afzender, onderwerp,
            // begin, datum), dus alleen nieuwe mails hoeven hun kop op te halen; eerder elke twee minuten alle veertig.
            let unreadTask = Task { () -> Data? in
                try? await self.api("messages", query: [URLQueryItem(name: "labelIds", value: "INBOX"),
                                                         URLQueryItem(name: "labelIds", value: "UNREAD"),
                                                         URLQueryItem(name: "maxResults", value: "100")],
                                    account: account)
            }
            let listData = try await api("messages", query: [URLQueryItem(name: "labelIds", value: "INBOX"),
                                                              URLQueryItem(name: "maxResults", value: Self.inboxPageSize)],
                                         account: account)
            var seenThreads = Set<String>()
            let refs = GmailAPI.messageRefs(fromListJSON: listData).refs.filter { seenThreads.insert($0.threadID).inserted }
            // Wat bovenaan de inbox ongelezen is, valt binnen de eerste ongelezen (zelfde volgorde, een deel ervan);
            // honderd geeft marge.
            let unreadIDs = await unreadTask.value.map { Set(GmailAPI.messageRefs(fromListJSON: $0).refs.map(\.id)) }
            let known: [String: GmailMessageSummary] = unreadIDs == nil ? [:]
                : Dictionary((messageCache[key] ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let missing = refs.filter { known[$0.id] == nil }

            let fetched = await withTaskGroup(of: GmailMessageSummary?.self) { group -> [String: GmailMessageSummary] in
                for ref in missing {
                    group.addTask { await self.summary(forMessageID: ref.id, account: account) }
                }
                var found: [String: GmailMessageSummary] = [:]
                for await summary in group {
                    if let summary { found[summary.id] = summary }
                }
                return found
            }
            let summaries = refs.compactMap { ref -> GmailMessageSummary? in
                if let fresh = fetched[ref.id] { return fresh }
                guard let unreadIDs, var cached = known[ref.id] else { return nil }
                cached.isUnread = unreadIDs.contains(ref.id)
                return cached
            }
            guard key.isEmpty || accounts.contains(key) else { return }   // intussen losgekoppeld
            guard loading[key]?.token == token else { return }   // intussen een nieuwere laadbeurt
            let changed = messageCache[key] != summaries
            messageCache[key] = summaries
            for summary in summaries {
                messageAccount[summary.id] = key
                messageAccount[summary.threadID] = key
            }
            refreshVisible()
            if changed { saveInboxLater() }
            lastError = nil
            prefetchToDisk(summaries.prefix(15).map { ($0.id, account) })
        } catch {
            if state == .signedIn, isCombined || key == (activeAccount ?? "") { lastError = error.localizedDescription }
        }
    }

    private func summary(forMessageID id: String, account: String?) async -> GmailMessageSummary? {
        let query = [URLQueryItem(name: "format", value: "metadata"),
                     URLQueryItem(name: "metadataHeaders", value: "From"),
                     URLQueryItem(name: "metadataHeaders", value: "Subject")]
        guard let data = try? await api("messages/\(id)", query: query, account: account) else { return nil }
        return GmailAPI.summary(fromMessageJSON: data)
    }

    // MARK: Mailmodus

    /// Mails voor de mailmodus uit één mailbox: een map en/of zoektekst in de zoektaal van Gmail, nieuwste eerst, één
    /// per gesprek.
    func mailItems(_ request: MailListRequest, account: String?, maxResults: Int = 50) async throws -> [GmailMailItem] {
        try await mailPage(request, account: account, maxResults: maxResults).items
    }

    /// Eén bladzijde van zo'n lijst; `next` haalt de bladzijde erna (nil: er is niets meer).
    func mailPage(_ request: MailListRequest, account: String?, maxResults: Int = 50,
                  pageToken: String? = nil) async throws -> (items: [GmailMailItem], next: String?) {
        var query = [URLQueryItem(name: "maxResults", value: String(maxResults))]
        if !request.query.isEmpty { query.append(URLQueryItem(name: "q", value: request.query)) }
        query += request.labelIDs.map { URLQueryItem(name: "labelIds", value: $0) }
        if request.includeSpamTrash { query.append(URLQueryItem(name: "includeSpamTrash", value: "true")) }
        if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        let page = GmailAPI.messageRefs(fromListJSON: try await api("messages", query: query, account: account))
        var seenThreads = Set<String>()
        let refs = page.refs.filter { seenThreads.insert($0.threadID).inserted }
        return (await mailItems(ids: refs.map(\.id), account: account, headers: GmailAPI.mailItemHeaders), page.nextPageToken)
    }

    /// Ongelezen mail in de inbox van één mailbox, nieuwste eerst en één per gesprek (hooguit 50), met de koppen die
    /// de mailmodus ook gebruikt (om nieuwsbrieven te herkennen). Wat in `known` staat wordt niet opnieuw opgehaald.
    /// Voor de meldingen en het Dock-icoon (`MailNotifier`).
    func unreadInbox(account: String, known: [String: GmailMailItem]) async throws -> [GmailMailItem] {
        let list = try await api("messages", query: [URLQueryItem(name: "labelIds", value: "INBOX"),
                                                     URLQueryItem(name: "labelIds", value: "UNREAD"),
                                                     URLQueryItem(name: "maxResults", value: "50")], account: account)
        var seenThreads = Set<String>()
        let refs = GmailAPI.messageRefs(fromListJSON: list).refs.filter { seenThreads.insert($0.threadID).inserted }
        let missing = refs.map(\.id).filter { known[$0] == nil }
        let fetched = await mailItems(ids: missing, account: account, headers: GmailAPI.mailItemHeaders)
        let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return refs.compactMap { byID[$0.id] ?? known[$0.id] }
    }

    /// Alle mail (ook verzonden en gearchiveerd) sinds `since` (en vóór `until`), met alleen afzender en ontvangers:
    /// voor de klanten op volgorde van contact en het aanvullen van adressen. Hooguit `limit` mails.
    func activityItems(since: Date, until: Date? = nil, account: String?, limit: Int = 400) async -> [GmailMailItem] {
        var refs: [GmailAPI.MessageRef] = []
        var pageToken: String?
        var search = "after:\(Int(since.timeIntervalSince1970))"
        if let until { search += " before:\(Int(until.timeIntervalSince1970))" }
        repeat {
            var query = [URLQueryItem(name: "q", value: search),
                         URLQueryItem(name: "maxResults", value: "200")]
            if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            guard let data = try? await api("messages", query: query, account: account) else { break }
            let page = GmailAPI.messageRefs(fromListJSON: data)
            refs += page.refs
            pageToken = page.nextPageToken
        } while pageToken != nil && refs.count < limit
        return await mailItems(ids: refs.prefix(limit).map(\.id), account: account, headers: ["From", "To", "Cc"])
    }

    /// De eigen labels van een mailbox (de mappen in de mailmodus), als boom.
    func userLabels(account: String) async throws -> [GmailLabel] {
        MailFolders.userTree(GmailAPI.labels(fromJSON: try await api("labels", account: account)))
    }

    /// Bepaalde mails voor de mailmodus (de gesprekken waarop een antwoord wordt verwacht).
    func mailItems(messageIDs: [String], account: String?) async -> [GmailMailItem] {
        await mailItems(ids: messageIDs, account: account, headers: GmailAPI.mailItemHeaders)
    }

    /// Haalt de koppen van mails op, steeds acht tegelijk onderweg (zo blijft het binnen wat Gmail per seconde
    /// toestaat): is er één binnen, dan begint de volgende, zonder op de traagste van een groepje te wachten.
    ///
    /// De gewone koppen (mailmodus, meldingen) worden onthouden (`GmailHeaderCache`): alleen wat nog niet bekend is
    /// wordt opgehaald, en de labels van de rest zijn bijgewerkt met wat er sinds de vorige keer in de mailbox
    /// veranderde. Het resultaat staat in de volgorde van `ids`.
    private func mailItems(ids: [String], account: String?, headers: [String]) async -> [GmailMailItem] {
        let remembers = headers == GmailAPI.mailItemHeaders
        let owner = account ?? activeAccount ?? ""
        var known: [String: GmailMailItem] = [:]
        if remembers {
            await headerCache.sync(account: owner) { [weak self] path, query in
                guard let self else { throw GmailError.notSignedIn }
                return try await self.api(path, query: query, account: account)
            }
            for id in ids {
                if let item = headerCache.item(id, account: owner) { known[id] = item }
            }
        }
        let missing = ids.filter { known[$0] == nil }
        let query = [URLQueryItem(name: "format", value: "metadata")]
            + headers.map { URLQueryItem(name: "metadataHeaders", value: $0) }
        let found = await withTaskGroup(of: GmailMailItem?.self) { group -> [GmailMailItem] in
            var next = 0
            var list: [GmailMailItem] = []
            while next < min(8, missing.count) {
                let id = missing[next]
                group.addTask {
                    let data = try? await self.api("messages/\(id)", query: query, account: account)
                    return data.flatMap(GmailAPI.mailItem(fromMessageJSON:))
                }
                next += 1
            }
            for await item in group {
                if let item { list.append(item) }
                if next < missing.count {
                    let id = missing[next]
                    group.addTask {
                        let data = try? await self.api("messages/\(id)", query: query, account: account)
                        return data.flatMap(GmailAPI.mailItem(fromMessageJSON:))
                    }
                    next += 1
                }
            }
            return list
        }
        if remembers { headerCache.store(found, account: owner) }
        let fetched = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Een bekende mail met de labels van nu: tijdens het ophalen kan er nog iets zijn bijgewerkt.
        let result = ids.compactMap { id -> GmailMailItem? in
            if let fresh = fetched[id] { return fresh }
            guard remembers else { return nil }
            return headerCache.item(id, account: owner) ?? known[id]
        }
        let key = account ?? ""
        for item in result {
            messageAccount[item.id] = key
            messageAccount[item.threadID] = key
        }
        return result
    }

    /// De eigen adressen (alle gekoppelde mailboxen), in kleine letters.
    var ownAddresses: Set<String> {
        // Onthouden: dit wordt per mail gevraagd (klanten, aanvullen, rijen).
        if ownAddressCache.accounts != accounts {
            ownAddressCache = (accounts, Set(accounts.map { $0.lowercased() }))
        }
        return ownAddressCache.set
    }

    @ObservationIgnored private var ownAddressCache: (accounts: [String], set: Set<String>) = ([], [])

    // MARK: Verzonden mails (dagafsluiting)

    /// Verzonden mails tussen `start` en `end` uit alle gekoppelde mailboxen, oudste eerst.
    func sentMails(from start: Date, to end: Date) async -> [(account: String?, mail: GmailThreadMessage)] {
        let keys: [String?] = accounts.isEmpty ? [activeAccount] : accounts.map { $0 }
        let q = "in:sent after:\(Int(start.timeIntervalSince1970)) before:\(Int(end.timeIntervalSince1970))"
        // De mailboxen tegelijk, per mailbox acht mails tegelijk onderweg.
        let found = await withTaskGroup(of: [(account: String?, mail: GmailThreadMessage)].self) { group in
            for account in keys {
                group.addTask { await self.sentMails(matching: q, account: account) }
            }
            var all: [(account: String?, mail: GmailThreadMessage)] = []
            for await part in group { all += part }
            return all
        }
        return found.sorted { $0.mail.date < $1.mail.date }
    }

    private func sentMails(matching q: String, account: String?) async -> [(account: String?, mail: GmailThreadMessage)] {
        guard let list = try? await api("messages", query: [URLQueryItem(name: "q", value: q),
                                                             URLQueryItem(name: "maxResults", value: "40")],
                                        account: account) else { return [] }
        let query = [URLQueryItem(name: "format", value: "metadata")]
            + ["To", "Cc", "Subject"].map { URLQueryItem(name: "metadataHeaders", value: $0) }
        let fetch: @Sendable (String) async -> GmailThreadMessage? = { id in
            guard let data = try? await self.api("messages/\(id)", query: query, account: account) else { return nil }
            return GmailAPI.threadMessage(fromMessageJSON: data)
        }
        var pending = GmailAPI.messageRefs(fromListJSON: list).refs.map(\.id).makeIterator()
        return await withTaskGroup(of: GmailThreadMessage?.self) { group in
            for _ in 0..<8 {
                guard let id = pending.next() else { break }
                group.addTask { await fetch(id) }
            }
            var mails: [(account: String?, mail: GmailThreadMessage)] = []
            for await mail in group {
                if let mail { mails.append((account, mail)) }
                if let id = pending.next() { group.addTask { await fetch(id) } }
            }
            return mails
        }
    }

    /// De nieuwste mail van of aan dit adres (in een van de mailboxen), voor de handtekening in het adresboek.
    func latestMessage(with address: String, sentByThem: Bool = true) async -> (account: String, id: String)? {
        let q = sentByThem ? "from:\(address)" : "to:\(address)"
        for account in accounts {
            guard let list = try? await api("messages", query: [URLQueryItem(name: "q", value: q),
                                                                 URLQueryItem(name: "maxResults", value: "1")],
                                            account: account),
                  let id = GmailAPI.messageRefs(fromListJSON: list).refs.first?.id else { continue }
            note(account: account, forMessageID: id)
            return (account, id)
        }
        return nil
    }

    // MARK: Verplaatsen naar een andere mailbox

    /// Verplaatst een heel gesprek naar een andere gekoppelde mailbox: elke mail wordt daar ingevoegd alsof hij daar
    /// binnenkwam (geen doorsturen, er gaat niets de deur uit), daarna gaat het gesprek in de oude mailbox naar de
    /// prullenbak. Met ⌘Z terug.
    func moveThread(threadID: String, messageID: String? = nil, from source: String?, to target: String,
                    appState: AppState) async {
        let source = source ?? messageAccount[threadID] ?? activeAccount
        guard accounts.contains(target), source != target else { return }
        let busyKey = messageID ?? threadID
        guard !busyMessageIDs.contains(busyKey) else { return }
        busyMessageIDs.insert(busyKey)
        defer { busyMessageIDs.remove(busyKey) }

        do {
            guard let move = try await transfer(threadID: threadID, from: source, to: target) else { return }
            if isCombined || activeAccount == target { await reload() }
            // Verplaatst via de rechtermuisknop terwijl de kolommen open staan: die ook bijwerken.
            if MailColumnsStore.shared.isActive {
                MailColumnsStore.shared.removeThread(threadID)
                Task { await MailColumnsStore.shared.reload(target) }
            }
            appState.announce("Verplaatst naar \(displayName(target))")
            MailSounds.playMoved()
            UndoCenter.shared.record("Mail verplaatsen", undo: { [weak self] in
                Task { await self?.undoMoves([move]) }
            })
        } catch {
            appState.showToast("Verplaatsen mislukt: \(error.localizedDescription)", seconds: 5)
        }
    }

    /// Verplaatst gesprekken naar een andere mailbox, één voor één (zoals `moveThread`); `onMoved` na elk gesprek dat
    /// lukte. `label`: in die mailbox in deze map (label) in plaats van de inbox. Eén keer ⌘Z zet ze allemaal terug.
    /// Geeft de gesprekken terug waarbij het lukte.
    func moveThreads(_ threads: [(threadID: String, messageID: String)], to target: String, label: String? = nil,
                     onMoved: @MainActor (String) -> Void) async -> [String] {
        guard accounts.contains(target) else { return [] }
        var moves: [Transfer] = []
        for thread in threads where !busyMessageIDs.contains(thread.messageID) {
            let source = messageAccount[thread.threadID] ?? activeAccount
            guard source != target else { continue }
            busyMessageIDs.insert(thread.messageID)
            if let move = try? await transfer(threadID: thread.threadID, from: source, to: target, label: label) {
                moves.append(move)
                onMoved(thread.threadID)
            }
            busyMessageIDs.remove(thread.messageID)
        }
        guard !moves.isEmpty else { return [] }
        MailSounds.playMoved()
        if isCombined || activeAccount == target { await reload() }
        UndoCenter.shared.record(moves.count == 1 ? "Mail verplaatsen" : "\(moves.count) mails verplaatsen", undo: { [weak self] in
            Task { await self?.undoMoves(moves) }
        })
        return moves.map(\.threadID)
    }

    /// Een verplaatst gesprek: waar het stond en wat er in de andere mailbox van is gemaakt (voor ⌘Z).
    private struct Transfer {
        let threadID: String
        let source: String?
        let target: String
        let inserted: [String]
        let targetThread: String?
    }

    /// Zet elke mail van het gesprek in `target` (alsof hij daar binnenkwam; er gaat niets de deur uit) en daarna het
    /// gesprek in `source` in de prullenbak. Met `label`: in die map, niet in de inbox. `nil` als er niets te verplaatsen
    /// was.
    private func transfer(threadID: String, from source: String?, to target: String,
                          label: String? = nil) async throws -> Transfer? {
        // Concepten en wat al in de prullenbak of spam ligt gaan niet mee.
        let items = try await threadMessages(threadID: threadID, account: source)
            .filter { Set($0.labels).isDisjoint(with: ["DRAFT", "TRASH", "SPAM"]) }
        guard let newest = items.last else { return nil }
        let keep: Set<String> = label == nil ? ["INBOX", "UNREAD", "STARRED", "IMPORTANT"] : ["UNREAD", "STARRED", "IMPORTANT"]
        let inInbox = items.contains { $0.labels.contains("INBOX") }
        var inserted: [String] = []
        var targetThread: String?
        for item in items {
            let raw = try await rawMessage(id: item.id)
            var labels = item.labels.filter(keep.contains)
            if let label {
                labels.append(label)
            } else if !inInbox, item.id == newest.id {
                // Een gearchiveerd gesprek komt in de andere mailbox gewoon in de inbox terecht.
                labels.append("INBOX")
            }
            // Staat dezelfde mail al in de andere mailbox (bv. aan info én support gestuurd), dan niet nog een keer
            // neerzetten: dat gaf een kopie. Alleen de labels (inbox) erop.
            if let rfcID = Self.messageIDHeader(raw),
               let existing = try? await existingMessage(rfc822ID: rfcID, account: target) {
                if !labels.isEmpty, let body = try? JSONSerialization.data(withJSONObject: ["addLabelIds": labels]) {
                    _ = try? await api("messages/\(existing.id)/modify", method: "POST", body: body, account: target)
                }
                targetThread = targetThread ?? existing.threadID
                continue
            }
            do {
                let result = try await insert(raw: raw, labels: labels, threadID: targetThread, account: target)
                inserted.append(result.id)
                targetThread = targetThread ?? result.threadID
            } catch {
                await discard(inserted, in: target)
                throw error
            }
        }
        // Verplaatsen mag nooit een kopie achterlaten: lukt weggooien in de bron niet, dan gaat wat er in de andere
        // mailbox is neergezet ook weer weg en blijft alles zoals het was.
        do {
            try await trash(threadID: threadID, account: source)
        } catch {
            await discard(inserted, in: target)
            throw error
        }
        removeThreadFromLists(threadID)
        if let targetThread { WaitingWatcher.shared.relink(threadID: threadID, to: targetThread, account: target) }
        for id in inserted { note(account: target, forMessageID: id) }
        if let targetThread { note(account: target, forMessageID: targetThread) }
        return Transfer(threadID: threadID, source: source, target: target, inserted: inserted, targetThread: targetThread)
    }

    private func undoMoves(_ moves: [Transfer]) async {
        var failed = 0
        for move in moves {
            if let targetThread = move.targetThread {
                WaitingWatcher.shared.relink(threadID: targetThread, to: move.threadID, account: move.source)
            }
            do {
                _ = try await api("threads/\(move.threadID)/untrash", method: "POST", account: move.source)
                for id in move.inserted {
                    _ = try? await api("messages/\(id)/trash", method: "POST", account: move.target)
                }
            } catch {
                failed += 1
            }
        }
        await reload()
        for store in MailModeStore.all where store.isActive { await store.reload() }
        if failed > 0 { AppState.shared.announce(moves.count == 1 ? "Terugzetten mislukt" : "Terugzetten mislukt bij \(failed) mails") }
    }

    /// Wat bij een mislukte verplaatsing al in de andere mailbox stond: weer weg (prullenbak).
    private func discard(_ messageIDs: [String], in account: String) async {
        for id in messageIDs {
            _ = try? await api("messages/\(id)/trash", method: "POST", account: account)
        }
    }

    /// De Message-ID uit de kop van een ruwe mail, zonder < >.
    nonisolated static func messageIDHeader(_ raw: Data) -> String? {
        let text = String(decoding: raw.prefix(96_000), as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        let head = text.components(separatedBy: "\n\n").first ?? text
        var lines: [String] = []
        for line in head.components(separatedBy: "\n") {
            if let first = line.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
            } else {
                lines.append(line)
            }
        }
        guard let line = lines.first(where: { $0.lowercased().hasPrefix("message-id:") }) else { return nil }
        let value = line.dropFirst("message-id:".count).trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
        return value.isEmpty ? nil : value
    }

    /// Dezelfde mail (zelfde Message-ID) in een mailbox, buiten prullenbak en spam.
    private func existingMessage(rfc822ID: String, account: String) async throws -> (id: String, threadID: String)? {
        let data = try await api("messages", query: [URLQueryItem(name: "q", value: "rfc822msgid:\(rfc822ID)"),
                                                     URLQueryItem(name: "maxResults", value: "1")],
                                 account: account)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json["messages"] as? [[String: Any]])?.first,
              let id = first["id"] as? String, let thread = first["threadId"] as? String else { return nil }
        return (id, thread)
    }

    private func trash(threadID: String, account: String?) async throws {
        _ = try await api("threads/\(threadID)/trash", method: "POST", account: account)
        // Weggegooid: ook niet meer op schijf bij de geopende mails.
        let owner = account ?? messageAccount[threadID] ?? activeAccount ?? ""
        Task.detached(priority: .utility) { MailDiskCache.remove(thread: threadID, account: owner) }
    }

    /// `messages.insert` via de upload-route (multipart: labels en gesprek als JSON, de mail als message/rfc822),
    /// zodat ook grote mails met bijlagen passen. De datum komt uit de mail zelf.
    private func insert(raw: Data, labels: [String], threadID: String?, account: String,
                        isRetry: Bool = false) async throws -> (id: String, threadID: String) {
        var metadata: [String: Any] = ["labelIds": labels]
        if let threadID { metadata["threadId"] = threadID }
        let boundary = "werkbank-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8))
        body.append(try JSONSerialization.data(withJSONObject: metadata))
        body.append(Data("\r\n--\(boundary)\r\nContent-Type: message/rfc822\r\n\r\n".utf8))
        body.append(raw)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        let token = try await validAccessToken(account: account)
        var request = URLRequest(url: URL(string: "https://gmail.googleapis.com/upload/gmail/v1/users/me/messages?uploadType=multipart&internalDateSource=dateHeader")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let (data, response) = try await Self.http.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GmailError.invalidResponse }
        if http.statusCode == 401, !isRetry {
            tokenCache[account] = nil
            return try await insert(raw: raw, labels: labels, threadID: threadID, account: account, isRetry: true)
        }
        // Wil Gmail hem niet bij het gesprek zetten, dan gewoon los.
        if http.statusCode == 400, threadID != nil {
            return try await insert(raw: raw, labels: labels, threadID: nil, account: account, isRetry: isRetry)
        }
        guard (200..<300).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = json["id"] as? String else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
            throw GmailError.http(http.statusCode, message)
        }
        return (id, json["threadId"] as? String ?? id)
    }

    /// Verstuurt een kant-en-klare mail (RFC 822) vanuit `account`; `threadID` houdt een antwoord in hetzelfde gesprek.
    /// Verstuurt een mail; geeft het gesprek terug waarin hij terechtkwam (voor opvolgen).
    @discardableResult
    func send(raw: Data, threadID: String?, account: String) async throws -> String? {
        var json: [String: Any] = ["raw": Base64URL.encode(raw)]
        if let threadID { json["threadId"] = threadID }
        let body = try JSONSerialization.data(withJSONObject: json)
        let response = try await api("messages/send", method: "POST", body: body, account: account)
        // In Glas vertrekt direct hierna de vlucht en die laat het geluid zelf horen, op de drukgolf.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            if !SendFlight.isFresh { MailSounds.play(MailSounds.sent) }
        }
        let sent = (try? JSONSerialization.jsonObject(with: response)) as? [String: Any]
        let thread = sent?["threadId"] as? String ?? threadID
        if let thread { note(account: account, forMessageID: thread) }
        // Wie je net mailde, vult meteen aan bij de volgende mail (niet pas na het dagelijks bijwerken).
        if let id = sent?["id"] as? String {
            MailActivityStore.shared.noteSent(id: id, to: EMLParser.recipients(raw), account: account)
        }
        return thread
    }

    // MARK: Concepten

    /// Bewaart een concept in Gmail: nieuw, of `draftID` bijwerken. Geeft het id van het concept terug. Is het concept
    /// intussen weg (verstuurd of weggegooid in Gmail), dan komt er een nieuw.
    func saveDraft(raw: Data, draftID: String?, threadID: String?, account: String) async throws -> String {
        var message: [String: Any] = ["raw": Base64URL.encode(raw)]
        if let threadID { message["threadId"] = threadID }
        if let draftID {
            let body = try JSONSerialization.data(withJSONObject: ["id": draftID, "message": message])
            do {
                _ = try await api("drafts/\(draftID)", method: "PUT", body: body, account: account)
                return draftID
            } catch GmailError.http(404, _) {
                // Weg: hieronder een nieuw.
            }
        }
        let body = try JSONSerialization.data(withJSONObject: ["message": message])
        let response = try await api("drafts", method: "POST", body: body, account: account)
        guard let id = ((try? JSONSerialization.jsonObject(with: response)) as? [String: Any])?["id"] as? String else {
            throw GmailError.invalidResponse
        }
        return id
    }

    /// Haalt een concept weg (na versturen of weggooien); mislukt het, dan blijft het in Gmail staan.
    func deleteDraft(id: String, account: String) async {
        _ = try? await api("drafts/\(id)", method: "DELETE", account: account)
    }

    /// Het id van het concept bij een mail (in Gmail is een concept ook een mail, met het label DRAFT).
    func draftID(forMessageID messageID: String, account: String) async -> String? {
        var pageToken: String?
        repeat {
            var query = [URLQueryItem(name: "maxResults", value: "100")]
            if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            guard let data = try? await api("drafts", query: query, account: account),
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            for draft in json["drafts"] as? [[String: Any]] ?? []
            where (draft["message"] as? [String: Any])?["id"] as? String == messageID {
                return draft["id"] as? String
            }
            pageToken = json["nextPageToken"] as? String
        } while pageToken != nil
        return nil
    }

    /// De mails van een gesprek (oudste eerst, zonder concepten): koppen en snippet, nog zonder inhoud.
    /// Eén lichte aanvraag; de inhoud per mail volgt pas als hij open wordt geklapt. `peek`: een alvast opgehaald gesprek
    /// laten staan voor wie het opent (de maillijst wil alleen weten wat erin zit).
    func threadMessages(threadID: String, account: String?, peek: Bool = false) async throws -> [GmailThreadMessage] {
        if let hit = prefetchedThreads[threadID], Date().timeIntervalSince(hit.date) < 60 {
            if !peek { prefetchedThreads[threadID] = nil }
            return hit.messages
        }
        note(account: account, forMessageID: threadID)
        let owner = account ?? messageAccount[threadID]
        let query = [URLQueryItem(name: "format", value: "metadata")]
            + ["From", "To", "Cc", "Bcc", "Subject"].map { URLQueryItem(name: "metadataHeaders", value: $0) }
        let data = try await api("threads/\(threadID)", query: query, account: owner)
        guard let messages = GmailAPI.threadMessages(fromJSON: data) else { throw GmailError.invalidResponse }
        for message in messages { note(account: owner, forMessageID: message.id) }
        let folder = owner ?? activeAccount ?? ""
        Task.detached(priority: .utility) { MailDiskCache.store(thread: messages, id: threadID, account: folder) }
        return messages
    }

    /// Het gesprek zoals het er de vorige keer stond (van schijf, `MailDiskCache`): om meteen te tonen terwijl Gmail
    /// wordt gevraagd wat er nu staat. `nil`: nog niet eerder geopend op deze Mac.
    func storedThread(threadID: String, account: String?) async -> [GmailThreadMessage]? {
        let owner = account ?? messageAccount[threadID]
        let folder = owner ?? activeAccount ?? ""
        let stored = await Task.detached(priority: .userInitiated) {
            MailDiskCache.thread(id: threadID, account: folder)
        }.value
        guard let stored, !stored.isEmpty else { return nil }
        // De inhoud van deze mails wordt hierna opgevraagd: dan moet bekend zijn in welke mailbox ze staan.
        for message in stored { note(account: owner, forMessageID: message.id) }
        return stored
    }

    /// Alvast ophalen (bladeren in de mailmodus). Wordt één keer gebruikt en hooguit binnen een minuut, zodat een gesprek
    /// dat je opent altijd vers is.
    func prefetchThread(threadID: String, account: String?) async throws -> [GmailThreadMessage] {
        let messages = try await threadMessages(threadID: threadID, account: account)
        let now = Date()
        prefetchedThreads = prefetchedThreads.filter { now.timeIntervalSince($0.value.date) < 60 }
        prefetchedThreads[threadID] = (now, messages)
        return messages
    }

    /// Mails alvast op schijf zetten (`MailDiskCache`), zodat ze bij openen meteen te lezen zijn: de nieuwste uit de
    /// mailmodus, de inbox en nieuwe mail van de meldingen. Eén voor één op de achtergrond, elke mail hooguit één keer
    /// per keer dat Werkbank draait. Eerst de grootte (een lichte aanvraag): wat groter is dan `MailDiskCache.maxRaw`
    /// blijft toch niet bewaard en wordt pas bij openen opgehaald. Niet in het geheugen: dat is voor wat je opent.
    func prefetchToDisk(_ refs: [(id: String, account: String?)]) {
        for ref in refs where prefetchTried.insert(ref.id).inserted { prefetchQueue.append(ref) }
        guard prefetchWorker == nil, !prefetchQueue.isEmpty else { return }
        prefetchWorker = Task { [weak self] in
            while let self, !self.prefetchQueue.isEmpty {
                let ref = self.prefetchQueue.removeFirst()
                await self.prefetchOne(ref.id, account: ref.account)
            }
            self?.prefetchWorker = nil
        }
    }

    private func prefetchOne(_ id: String, account: String?) async {
        let folder = account ?? messageAccount[id] ?? activeAccount ?? ""
        let stored = await Task.detached(priority: .utility) { MailDiskCache.hasRaw(id: id, account: folder) }.value
        guard !stored, rawCache[id] == nil, state == .signedIn,
              let meta = try? await api("messages/\(id)", query: [URLQueryItem(name: "format", value: "minimal")],
                                        account: account),
              let size = ((try? JSONSerialization.jsonObject(with: meta)) as? [String: Any])?["sizeEstimate"] as? Int,
              size <= MailDiskCache.maxRaw,
              let data = try? await api("messages/\(id)", query: [URLQueryItem(name: "format", value: "raw")],
                                        account: account),
              let raw = GmailAPI.rawMessage(fromJSON: data) else { return }
        await Task.detached(priority: .utility) { MailDiskCache.store(raw: raw, id: id, account: folder) }.value
    }

    /// De ruwe mail (RFC 822), bijvoorbeeld voor de analyse met Claude.
    func rawMessageData(id: String) async throws -> Data { try await rawMessage(id: id) }

    private func rawMessage(id: String) async throws -> Data {
        if let cached = rawCache[id] { return cached }
        // Eerder geopend: van schijf, ook na opnieuw starten en zonder internet (`MailDiskCache`).
        let folder = messageAccount[id] ?? activeAccount ?? ""
        let stored = await Task.detached(priority: .userInitiated) { MailDiskCache.raw(id: id, account: folder) }.value
        if let stored {
            remember(raw: stored, id: id)
            return stored
        }
        let data = try await api("messages/\(id)", query: [URLQueryItem(name: "format", value: "raw")],
                                 account: messageAccount[id])
        guard let raw = GmailAPI.rawMessage(fromJSON: data) else { throw GmailError.invalidResponse }
        remember(raw: raw, id: id)
        Task.detached(priority: .utility) { MailDiskCache.store(raw: raw, id: id, account: folder) }
        return raw
    }

    /// Een mail verandert niet meer: in het geheugen houden, zodat opnieuw openen, antwoorden en analyseren hem niet
    /// opnieuw inlezen of downloaden.
    private func remember(raw: Data, id: String) {
        rawCache[id] = raw
        rawCacheOrder.removeAll { $0 == id }
        rawCacheOrder.append(id)
        while rawCacheOrder.count > Self.rawCacheLimit {
            rawCache[rawCacheOrder.removeFirst()] = nil
        }
    }

    /// Archiveert het hele gesprek (haalt het label INBOX weg), zoals de knop "Archiveren" in Gmail.
    private func archive(threadID: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["removeLabelIds": ["INBOX"]])
        _ = try await api("threads/\(threadID)/modify", method: "POST", body: body, account: messageAccount[threadID])
        headerCache.patch(threadID: threadID, removing: ["INBOX"])
    }

    /// De knop Archiveer op een melding van nieuwe mail: het gesprek hoeft in geen enkele lijst te staan. Eén keer ⌘Z
    /// zet het terug in de inbox.
    func archiveThread(threadID: String, account: String) async throws {
        note(account: account, forMessageID: threadID)
        try await archive(threadID: threadID)
        removeThreadFromLists(threadID)
        recordArchive(threadID: threadID)
    }

    /// Zet een gesprek terug in de inbox (opvolgen zonder antwoord, later terug).
    func moveToInbox(threadID: String, account: String?) async throws {
        note(account: account, forMessageID: threadID)
        let body = try JSONSerialization.data(withJSONObject: ["addLabelIds": ["INBOX"]])
        _ = try await api("threads/\(threadID)/modify", method: "POST", body: body, account: account ?? messageAccount[threadID])
        headerCache.patch(threadID: threadID, adding: ["INBOX"])
        MailColumnsStore.shared.restored(threadID)
    }

    /// Zet een gesprek terug in de inbox (⌘Z na archiveren).
    private func restoreToInbox(threadID: String) async {
        do {
            let body = try JSONSerialization.data(withJSONObject: ["addLabelIds": ["INBOX"]])
            _ = try await api("threads/\(threadID)/modify", method: "POST", body: body, account: messageAccount[threadID])
            headerCache.patch(threadID: threadID, adding: ["INBOX"])
            MailColumnsStore.shared.restored(threadID)
            await reload()
            for store in MailModeStore.all where store.isActive { await store.reload() }
        } catch {
            AppState.shared.announce("Terugzetten in de inbox mislukt")
        }
    }

    /// Archiveert een reeks gesprekken in één keer (nieuwsbrieven en meldingen in de mailmodus), acht tegelijk.
    /// Eén keer ⌘Z zet ze allemaal terug. Geeft de gesprekken terug waarbij het lukte.
    func archiveBulk(threadIDs: [String]) async -> [String] {
        let done = await archiveEach(threadIDs)
        guard !done.isEmpty else { return done }
        UndoCenter.shared.record(done.count == 1 ? "Mail archiveren" : "\(done.count) mails archiveren", undo: { [weak self] in
            Task { await self?.restoreBulk(threadIDs: done) }
        }, redo: { [weak self] in
            Task { _ = await self?.archiveEach(done) }
        })
        return done
    }

    private func archiveEach(_ threadIDs: [String]) async -> [String] {
        var done: [String] = []
        var start = 0
        while start < threadIDs.count {
            let chunk = Array(threadIDs[start..<min(start + 8, threadIDs.count)])
            done += await withTaskGroup(of: String?.self) { group -> [String] in
                for id in chunk {
                    group.addTask { (try? await self.archive(threadID: id)) != nil ? id : nil }
                }
                var list: [String] = []
                for await id in group { if let id { list.append(id) } }
                return list
            }
            start += 8
        }
        for id in done { removeThreadFromLists(id) }
        return done
    }

    private func restoreBulk(threadIDs: [String]) async {
        // Acht tegelijk, net als bij het archiveren.
        var failed = 0
        var pending = threadIDs.makeIterator()
        await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<8 {
                guard let id = pending.next() else { break }
                group.addTask { (try? await self.moveToInbox(threadID: id, account: nil)) != nil }
            }
            for await succeeded in group {
                if !succeeded { failed += 1 }
                if let id = pending.next() {
                    group.addTask { (try? await self.moveToInbox(threadID: id, account: nil)) != nil }
                }
            }
        }
        await reload()
        for store in MailModeStore.all where store.isActive { await store.reload() }
        if failed > 0 { AppState.shared.announce("Terugzetten in de inbox mislukt bij \(failed) mails") }
    }

    // MARK: Meer gesprekken tegelijk (mailmodus)

    /// Gesprekken naar de prullenbak, acht tegelijk onderweg. Eén keer ⌘Z haalt ze er weer uit. Geeft de gesprekken
    /// terug waarbij het lukte.
    func trashBulk(threadIDs: [String]) async -> [String] {
        let done = await trashEach(threadIDs)
        guard !done.isEmpty else { return done }
        UndoCenter.shared.record(done.count == 1 ? "Mail verwijderen" : "\(done.count) mails verwijderen", undo: { [weak self] in
            Task { await self?.untrashBulk(threadIDs: done) }
        }, redo: { [weak self] in
            Task {
                _ = await self?.trashEach(done)
                for store in MailModeStore.all where store.isActive { await store.reload() }
            }
        })
        return done
    }

    private func trashEach(_ threadIDs: [String]) async -> [String] {
        let done = await forEachThread(threadIDs) { id in try await self.trash(threadID: id, account: self.messageAccount[id]) }
        for id in done { removeThreadFromLists(id) }
        return done
    }

    private func untrashBulk(threadIDs: [String]) async {
        let done = await forEachThread(threadIDs) { id in
            _ = try await self.api("threads/\(id)/untrash", method: "POST", account: self.messageAccount[id])
        }
        await reload()
        for store in MailModeStore.all where store.isActive { await store.reload() }
        let failed = threadIDs.count - done.count
        if failed > 0 { AppState.shared.announce("Terugzetten uit de prullenbak mislukt bij \(failed) mails") }
    }

    /// Labels van een gesprek erbij en eraf (naar een map verplaatsen).
    struct LabelChange {
        let threadID: String
        let account: String?
        let add: [String]
        let remove: [String]

        var reversed: LabelChange { LabelChange(threadID: threadID, account: account, add: remove, remove: add) }
    }

    /// Past de labels van gesprekken aan, acht tegelijk onderweg; één keer ⌘Z zet ze terug. Geeft de gesprekken terug
    /// waarbij het lukte.
    func relabelBulk(_ changes: [LabelChange]) async -> [String] {
        let applied = await relabelEach(changes)
        guard !applied.isEmpty else { return [] }
        UndoCenter.shared.record(applied.count == 1 ? "Mail verplaatsen" : "\(applied.count) mails verplaatsen", undo: { [weak self] in
            Task {
                _ = await self?.relabelEach(applied.map(\.reversed))
                await self?.reload()
                for store in MailModeStore.all where store.isActive { await store.reload() }
            }
        }, redo: { [weak self] in
            Task {
                _ = await self?.relabelEach(applied)
                for store in MailModeStore.all where store.isActive { await store.reload() }
            }
        })
        return applied.map(\.threadID)
    }

    private func relabelEach(_ changes: [LabelChange]) async -> [LabelChange] {
        let byThread = Dictionary(changes.map { ($0.threadID, $0) }, uniquingKeysWith: { first, _ in first })
        let done = await forEachThread(changes.map(\.threadID)) { id in
            guard let change = byThread[id] else { return }
            var request: [String: [String]] = [:]
            if !change.add.isEmpty { request["addLabelIds"] = change.add }
            if !change.remove.isEmpty { request["removeLabelIds"] = change.remove }
            guard !request.isEmpty else { return }
            let body = try JSONSerialization.data(withJSONObject: request)
            _ = try await self.api("threads/\(id)/modify", method: "POST", body: body, account: change.account)
        }
        for id in done {
            if let change = byThread[id] { headerCache.patch(threadID: id, adding: change.add, removing: change.remove) }
        }
        // Wat uit de inbox ging, ook uit de lijsten van het Mail-paneel.
        for id in done where byThread[id]?.remove.contains("INBOX") == true { removeThreadFromLists(id) }
        return done.compactMap { byThread[$0] }
    }

    // MARK: Gelezen en ongelezen

    /// Zet een gesprek op gelezen of ongelezen (het label UNREAD op alle mails van het gesprek) en werkt de lijsten
    /// meteen bij: het Mail-paneel en de mailmodus. `false`: het lukte niet.
    @discardableResult
    func setUnread(_ unread: Bool, threadID: String, account: String? = nil) async -> Bool {
        do {
            let change = unread ? ["addLabelIds": ["UNREAD"]] : ["removeLabelIds": ["UNREAD"]]
            let body = try JSONSerialization.data(withJSONObject: change)
            _ = try await api("threads/\(threadID)/modify", method: "POST", body: body,
                              account: account ?? messageAccount[threadID])
        } catch {
            return false
        }
        headerCache.patch(threadID: threadID, adding: unread ? ["UNREAD"] : [], removing: unread ? [] : ["UNREAD"])
        var changed = false
        for key in Array(messageCache.keys) {
            guard let index = messageCache[key]?.firstIndex(where: { $0.threadID == threadID }),
                  messageCache[key]?[index].isUnread != unread else { continue }
            messageCache[key]?[index].isUnread = unread
            changed = true
        }
        if changed {
            refreshVisible()
            saveInboxLater()
        }
        MailModeStore.all.forEach { $0.noteUnread(unread, threadID: threadID) }
        MailColumnsStore.shared.noteUnread(unread, threadID: threadID)
        // Het Dock-icoon: gelezen telt meteen niet meer mee, weer ongelezen na een korte controle.
        if unread { MailNotifier.shared.checkSoon() } else { MailNotifier.shared.noteHandled(threadID: threadID) }
        return true
    }

    /// Eén mail weer op ongelezen (niet het hele gesprek); in de lijsten staat het gesprek dan als ongelezen.
    @discardableResult
    func markUnread(messageID: String, threadID: String, account: String? = nil) async -> Bool {
        do {
            let body = try JSONSerialization.data(withJSONObject: ["addLabelIds": ["UNREAD"]])
            _ = try await api("messages/\(messageID)/modify", method: "POST", body: body,
                              account: account ?? messageAccount[messageID] ?? messageAccount[threadID])
        } catch {
            return false
        }
        headerCache.patch(messageID: messageID, adding: ["UNREAD"])
        var changed = false
        for key in Array(messageCache.keys) {
            guard let index = messageCache[key]?.firstIndex(where: { $0.threadID == threadID }),
                  messageCache[key]?[index].isUnread != true else { continue }
            messageCache[key]?[index].isUnread = true
            changed = true
        }
        if changed {
            refreshVisible()
            saveInboxLater()
        }
        MailModeStore.all.forEach { $0.noteUnread(true, threadID: threadID) }
        MailColumnsStore.shared.noteUnread(true, threadID: threadID)
        MailNotifier.shared.checkSoon()
        return true
    }

    /// Meer gesprekken tegelijk; geeft terug bij hoeveel het lukte.
    func setUnread(_ unread: Bool, threads: [(threadID: String, account: String?)]) async -> Int {
        let accounts = Dictionary(threads.map { ($0.threadID, $0.account) }, uniquingKeysWith: { first, _ in first })
        let done = await forEachThread(Array(accounts.keys)) { id in
            guard await self.setUnread(unread, threadID: id, account: accounts[id] ?? nil) else {
                throw GmailError.invalidResponse
            }
        }
        return done.count
    }

    /// Rechtermuisknop op een mail: gelezen wordt ongelezen en andersom.
    func toggleUnread(_ message: GmailMessageSummary, appState: AppState) async {
        let unread = !message.isUnread
        if await setUnread(unread, threadID: message.threadID, account: account(for: message.id)) {
            appState.announce(unread ? "Gemarkeerd als ongelezen" : "Gemarkeerd als gelezen")
        } else {
            appState.showToast("Markeren mislukt", seconds: 5)
        }
    }

    /// Doet `work` voor elk gesprek, steeds acht tegelijk onderweg (binnen wat Gmail per seconde toestaat). Geeft de
    /// gesprekken terug waarbij het lukte.
    private func forEachThread(_ threadIDs: [String], _ work: @escaping @MainActor (String) async throws -> Void) async -> [String] {
        var done: [String] = []
        var pending = threadIDs.makeIterator()
        await withTaskGroup(of: String?.self) { group in
            for _ in 0..<8 {
                guard let id = pending.next() else { break }
                group.addTask { (try? await work(id)) != nil ? id : nil }
            }
            for await id in group {
                if let id { done.append(id) }
                if let next = pending.next() {
                    group.addTask { (try? await work(next)) != nil ? next : nil }
                }
            }
        }
        return done
    }

    private func recordArchive(threadID: String) {
        UndoCenter.shared.record("Mail archiveren", undo: { [weak self] in
            Task { await self?.restoreToInbox(threadID: threadID) }
        }, redo: { [weak self] in
            Task {
                try? await self?.archive(threadID: threadID)
                self?.removeThreadFromLists(threadID)
            }
        })
    }

    /// ⌘Z na een taak uit een mail: de kaart weg en (als hij gearchiveerd was) de mail terug in de inbox.
    /// Onthoudt bij de kaart uit welk gesprek (en welke mailbox) hij komt, voor Wacht op klant.
    private func link(_ card: TodoCard, threadID: String, messageID: String, context: ModelContext) {
        card.mailThreadID = threadID
        card.mailAccount = account(for: messageID)
        try? context.save()
    }

    private func recordCardFromMail(cardID: UUID, threadID: String, archived: Bool, context: ModelContext) {
        UndoCenter.shared.record(archived ? "Taak van mail maken" : "Mail naar taak", undo: { [weak self] in
            if let card = BoardService.card(withID: cardID, in: context) {
                BoardService.delete(card, undoable: false, in: context)
            }
            if archived { Task { await self?.restoreToInbox(threadID: threadID) } }
        })
    }

    // MARK: Openklappen en archiveren vanuit de lijst

    /// De tekst van een mail (alleen text, geen opmaak of bijlagen), voor het openklappen in het paneel.
    func body(forMessageID id: String) async throws -> String {
        if let cached = bodyCache[id] { return cached }
        let text = EMLParser.parse(try await rawMessage(id: id)).bodyText ?? ""
        bodyCache[id] = text
        return text
    }

    /// Archiveert het gesprek zonder er een kaart van te maken (de knop in de lijst). `announce: false` als de
    /// melding al ergens anders staat (mailmodus).
    func archiveMessage(_ message: GmailMessageSummary, appState: AppState, announce: Bool = true) async {
        guard !busyMessageIDs.contains(message.id) else { return }
        busyMessageIDs.insert(message.id)
        defer { busyMessageIDs.remove(message.id) }
        do {
            try await archive(threadID: message.threadID)
            removeThreadFromLists(message.threadID)
            bodyCache[message.id] = nil
            recordArchive(threadID: message.threadID)
            if announce { appState.showToast("Mail gearchiveerd in Gmail") }
        } catch {
            appState.showToast("Archiveren mislukt: \(error.localizedDescription)", seconds: 5)
        }
    }

    /// Maakt van een geopende mail een taak (met eigen titel en eventueel al bestede tijd) en archiveert hem daarna
    /// (tenzij `archive` uit staat). Zelfde volgorde als bij slepen: eerst de kaart, dan archiveren; mislukt dat, dan
    /// blijft de kaart staan.
    func createTask(from message: GmailMessageSummary, title: String, minutes: Int, column: BoardColumn,
                    archive shouldArchive: Bool = true, context: ModelContext, appState: AppState) async {
        guard !busyMessageIDs.contains(message.id) else { return }
        busyMessageIDs.insert(message.id)
        defer { busyMessageIDs.remove(message.id) }

        let text: String
        do {
            text = try await body(forMessageID: message.id)
        } catch {
            appState.showToast("Mail ophalen uit Gmail mislukt: \(error.localizedDescription)", seconds: 5)
            return
        }

        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let mail = ParsedMail(subject: name.isEmpty ? message.subject : name,
                              fromName: message.fromName, fromAddress: message.fromAddress,
                              bodyText: text.isEmpty ? nil : text)
        let card = BoardService.addMail(mail, column: column, in: context)
        link(card, threadID: message.threadID, messageID: message.id, context: context)
        let logged = max(0, min(minutes, 24 * 60))
        if logged > 0 { TimerService.logPriorTime(for: card, minutes: logged, in: context) }

        let columnTitle = BoardService.title(of: BoardService.resolve(column, in: context), in: context)
        let timeNote = logged > 0 ? ", \(logged) min gelogd" : ""
        guard shouldArchive else {
            recordCardFromMail(cardID: card.id, threadID: message.threadID, archived: false, context: context)
            appState.showToast("Taak gemaakt in \(columnTitle)\(timeNote)", seconds: 3)
            return
        }
        do {
            try await archive(threadID: message.threadID)
            removeThreadFromLists(message.threadID)
            bodyCache[message.id] = nil
            recordCardFromMail(cardID: card.id, threadID: message.threadID, archived: true, context: context)
            appState.showToast("Taak gemaakt in \(columnTitle)\(timeNote); mail gearchiveerd in Gmail", seconds: 3)
        } catch {
            appState.showToast("Taak gemaakt\(timeNote), maar archiveren in Gmail mislukte: \(error.localizedDescription)", seconds: 6)
        }
    }

    // MARK: Naar het board slepen

    /// Maakt van een gesleepte Gmail-mail een kaart in `column` en archiveert hem daarna in Gmail (tenzij `archive` uit staat).
    /// Archiveren gebeurt pas als de kaart is opgeslagen; mislukt het, dan blijft de kaart staan en de mail in de inbox.
    @discardableResult
    func importDropped(_ payload: GmailDragPayload, column: BoardColumn, archive shouldArchive: Bool = true,
                       context: ModelContext, appState: AppState) async -> TodoCard? {
        guard !busyMessageIDs.contains(payload.messageID) else { return nil }
        busyMessageIDs.insert(payload.messageID)
        defer { busyMessageIDs.remove(payload.messageID) }

        let raw: Data
        do {
            raw = try await rawMessage(id: payload.messageID)
        } catch {
            appState.showToast("Mail ophalen uit Gmail mislukt: \(error.localizedDescription)", seconds: 5)
            return nil
        }

        let card = BoardService.addMail(EMLParser.parse(raw), column: column, in: context)
        link(card, threadID: payload.threadID, messageID: payload.messageID, context: context)
        // De titel van een nieuwe mailkaart wil je altijd nakijken (zelfde gedrag als bij een gesleept .eml-bestand).
        InlineEditing.pendingEditID = card.id
        let sender = card.clientLabel ?? "onbekende afzender"
        let columnTitle = BoardService.title(of: BoardService.resolve(column, in: context), in: context)

        guard shouldArchive else {
            recordCardFromMail(cardID: card.id, threadID: payload.threadID, archived: false, context: context)
            appState.showToast("Mail van \(sender) toegevoegd aan \(columnTitle)", seconds: 3)
            return card
        }

        do {
            try await archive(threadID: payload.threadID)
            removeThreadFromLists(payload.threadID)
            recordCardFromMail(cardID: card.id, threadID: payload.threadID, archived: true, context: context)
            appState.showToast("Mail van \(sender) toegevoegd aan \(columnTitle) en gearchiveerd in Gmail", seconds: 3)
        } catch {
            appState.showToast("Kaart gemaakt, maar archiveren in Gmail mislukte: \(error.localizedDescription)", seconds: 6)
        }
        return card
    }

    /// De sleeplading van één rij in het paneel.
    func dragProvider(for message: GmailMessageSummary) -> NSItemProvider {
        let payload = GmailDragPayload(messageID: message.id, threadID: message.threadID, subject: message.subject)
        let data = (try? JSONEncoder().encode(payload)) ?? Data()
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.gmailMessage.identifier,
                                            visibility: .all) { completion in
            completion(data, nil)
            return nil
        }
        // Naar Finder (of een ander programma): de mail als .eml. Pas opgehaald als het doel erom vraagt; de drops in de
        // app kijken eerst naar de Gmail-lading hierboven.
        let name = Self.emlFileName(message.subject)
        provider.suggestedName = name
        provider.registerFileRepresentation(forTypeIdentifier: UTType.emailMessage.identifier,
                                            fileOptions: [], visibility: .all) { completion in
            Task { @MainActor in
                do {
                    let raw = try await GmailSession.shared.rawMessageData(id: message.id)
                    let folder = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let url = folder.appendingPathComponent(name).appendingPathExtension("eml")
                    try raw.write(to: url)
                    completion(url, false, nil)
                } catch {
                    completion(nil, false, error)
                }
            }
            return nil
        }
        return provider
    }

    /// Het onderwerp als bestandsnaam: zonder tekens die Finder niet wil, niet te lang.
    nonisolated static func emlFileName(_ subject: String) -> String {
        let cleaned = subject.components(separatedBy: CharacterSet(charactersIn: "/:\\\n\r\t")).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Mail" : String(cleaned.prefix(120))
    }
}

// MARK: - Drop

enum GmailDrop {
    static func accepts(_ providers: [NSItemProvider]) -> Bool {
        providers.contains { $0.hasItemConformingToTypeIdentifier(UTType.gmailMessage.identifier) }
    }

    /// - Returns: `true` als er een Gmail-mail in de sleeplading zit.
    @MainActor
    static func handle(providers: [NSItemProvider], column: BoardColumn, archive: Bool = true,
                       context: ModelContext, appState: AppState) -> Bool {
        let matching = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.gmailMessage.identifier) }
        guard !matching.isEmpty else { return false }
        MailDragState.shared.noteDropped()
        for provider in matching {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.gmailMessage.identifier) { data, _ in
                guard let data, let payload = try? JSONDecoder().decode(GmailDragPayload.self, from: data) else { return }
                Task { @MainActor in
                    await GmailSession.shared.importDropped(payload, column: column, archive: archive, context: context, appState: appState)
                }
            }
        }
        return true
    }
}
