import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Security
import UIKit
import WerkbankCore

/// Gmail op de iPhone: meer mailboxen (OAuth met PKCE, refresh-token per adres in de sleutelhanger), de inbox van elke
/// mailbox, gesprekken, zoeken, archiveren, prullenbak, gelezen/ongelezen en versturen. De Mac heeft zijn eigen
/// `GmailSession`; wat tussen de toestellen gelijk moet blijven (namen van mailboxen, sterren) gaat via iCloud.
@MainActor
@Observable
final class PhoneGmail {
    static let shared = PhoneGmail()
    static let accountsKey = "phone.gmail.accounts"
    /// Dezelfde sleutel als op de Mac: de korte namen van de mailboxen ("SUPPORT").
    static let displayNamesKey = "gmail.displayNames"

    /// In de testmodus (`-memoryStore`) de verzonnen mailboxen van `TestGmail`.
    private(set) var accounts: [String] = TestMode.isOn ? TestGmail.accounts
        : UserDefaults.standard.stringArray(forKey: PhoneGmail.accountsKey) ?? []
    /// Begint met wat de vorige keer is opgehaald (`PhoneMailCache`); elke wijziging gaat weer naar schijf.
    private(set) var inbox: [String: [GmailMailItem]] = PhoneMailCache.loadInbox() {
        didSet { PhoneMailCache.saveInbox(inbox) }
    }
    private(set) var loading: Set<String> = []
    private(set) var lastRefresh: Date?
    private(set) var isSigningIn = false
    var lastError: String?

    @ObservationIgnored private var tokens: [String: (token: String, expiry: Date)] = [:]
    @ObservationIgnored private var authSession: ASWebAuthenticationSession?
    @ObservationIgnored private let presenter = PhoneWebAuthPresenter()
    @ObservationIgnored private var rawCache: [String: Data] = [:]
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchTasks: [String: Task<Void, Never>] = [:]

    private init() {
        PhoneMailCache.prune()
    }

    private static let http: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }()

    static var clientID: String {
        (Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var isConfigured: Bool { GoogleOAuth.redirectScheme(forClientID: Self.clientID) != nil }

    // MARK: Namen

    /// De korte naam van een mailbox (zoals op de Mac ingesteld), anders het deel voor de @ in hoofdletters.
    func displayName(_ account: String) -> String {
        let names = UserDefaults.standard.dictionary(forKey: Self.displayNamesKey) as? [String: String] ?? [:]
        if let name = names[account], !name.isEmpty { return Ph.isGlas ? name.lowercased() : name.uppercased() }
        let local = String(account.split(separator: "@").first ?? Substring(account))
        return Ph.isGlas ? local.lowercased() : local.uppercased()
    }

    func setDisplayName(_ name: String, for account: String) {
        var names = UserDefaults.standard.dictionary(forKey: Self.displayNamesKey) as? [String: String] ?? [:]
        names[account] = name.trimmingCharacters(in: .whitespaces)
        PhonePreferencesSync.shared.set(names, forKey: Self.displayNamesKey)
    }

    func account(ofThread threadID: String) -> String? {
        inbox.first { $0.value.contains { $0.threadID == threadID } }?.key
    }

    // MARK: Inloggen

    func signIn() async {
        guard !TestMode.isOn else { return }
        guard isConfigured, let redirectURI = GoogleOAuth.redirectURI(forClientID: Self.clientID),
              let scheme = GoogleOAuth.redirectScheme(forClientID: Self.clientID) else {
            lastError = "Gmail is op dit toestel niet ingesteld (geen client-id)."
            return
        }
        isSigningIn = true
        lastError = nil
        defer { isSigningIn = false }
        do {
            let verifier = Self.randomToken()
            let challenge = Base64URL.encode(Data(SHA256.hash(data: Data(verifier.utf8))))
            let expectedState = Self.randomToken()
            guard let url = GoogleOAuth.authorizationURL(clientID: Self.clientID, codeChallenge: challenge,
                                                          state: expectedState, selectAccount: true) else { return }
            let callback = try await authenticate(url: url, callbackScheme: scheme)
            let redirect = GoogleOAuth.parseRedirect(callback)
            if let error = redirect.error {
                if error != "access_denied" { lastError = "Inloggen mislukt: \(error)" }
                return
            }
            guard redirect.state == expectedState, let code = redirect.code else {
                lastError = "Inloggen mislukt: ongeldig antwoord van Google"
                return
            }
            let response = try await tokenRequest(["grant_type": "authorization_code", "code": code,
                                                   "code_verifier": verifier, "redirect_uri": redirectURI,
                                                   "client_id": Self.clientID])
            guard let refresh = response.refreshToken else {
                lastError = "Inloggen mislukt: Google gaf geen refresh-token terug"
                return
            }
            guard let email = try await profileEmail(accessToken: response.accessToken) else {
                lastError = "Inloggen mislukt: het e-mailadres van het account is onbekend"
                return
            }
            PhoneKeychain.write(refresh, account: email)
            if !accounts.contains(email) { accounts.append(email) }
            UserDefaults.standard.set(accounts, forKey: Self.accountsKey)
            tokens[email] = (response.accessToken, Date().addingTimeInterval(response.expiresIn))
            await reload(email)
        } catch is CancellationError {
        } catch {
            if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return }
            lastError = "Inloggen mislukt: \(error.localizedDescription)"
        }
    }

    func remove(_ account: String) {
        PhoneKeychain.delete(account)
        accounts.removeAll { $0 == account }
        UserDefaults.standard.set(accounts, forKey: Self.accountsKey)
        inbox[account] = nil
        tokens[account] = nil
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        accounts.move(fromOffsets: source, toOffset: destination)
        UserDefaults.standard.set(accounts, forKey: Self.accountsKey)
    }

    private func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else {
                    continuation.resume(throwing: error ?? URLError(.badServerResponse))
                }
            }
            session.presentationContextProvider = presenter
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            if !session.start() { continuation.resume(throwing: URLError(.cannotConnectToHost)) }
        }
    }

    private func tokenRequest(_ parameters: [String: String]) async throws -> GoogleOAuth.TokenResponse {
        var request = URLRequest(url: URL(string: GoogleOAuth.tokenEndpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = parameters.map { "\($0.key)=\(Self.formEncode($0.value))" }
            .joined(separator: "&").data(using: .utf8)
        let (data, _) = try await Self.http.data(for: request)
        if let tokens = GoogleOAuth.parseTokenResponse(data) { return tokens }
        if let error = GoogleOAuth.parseError(data) {
            throw PhoneGmailError.oauth(error.requiresNewSignIn, error.description ?? error.code)
        }
        throw URLError(.badServerResponse)
    }

    private func profileEmail(accessToken: String) async throws -> String? {
        var request = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, _) = try await Self.http.data(for: request)
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["emailAddress"] as? String
    }

    private func accessToken(_ account: String) async throws -> String {
        if let cached = tokens[account], cached.expiry > Date().addingTimeInterval(60) { return cached.token }
        guard let refresh = PhoneKeychain.read(account) else { throw PhoneGmailError.notSignedIn }
        do {
            let response = try await tokenRequest(["grant_type": "refresh_token", "refresh_token": refresh,
                                                   "client_id": Self.clientID])
            tokens[account] = (response.accessToken, Date().addingTimeInterval(response.expiresIn))
            return response.accessToken
        } catch PhoneGmailError.oauth(true, _) {
            lastError = "\(displayName(account)): opnieuw inloggen nodig"
            throw PhoneGmailError.notSignedIn
        }
    }

    // MARK: API

    private func api(_ path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil,
                     account: String, isRetry: Bool = false, attempt: Int = 0) async throws -> Data {
        // Testmodus: nooit naar Google; alles gaat naar de verzonnen Gmail in het geheugen.
        if TestMode.isOn {
            return TestGmail.shared.respond(path, query: query, method: method, body: body, account: account)
        }
        let token = try await accessToken(account)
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
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401, !isRetry {
            tokens[account] = nil
            return try await api(path, query: query, method: method, body: body, account: account, isRetry: true)
        }
        if attempt < 3, status == 429 || status == 403 && String(decoding: data, as: UTF8.self).contains("ateLimit") {
            try await Task.sleep(for: .seconds(0.6 * Double(1 << attempt) + Double.random(in: 0...0.3)))
            return try await api(path, query: query, method: method, body: body, account: account, isRetry: isRetry,
                                 attempt: attempt + 1)
        }
        guard (200..<300).contains(status) else { throw PhoneGmailError.http(status) }
        return data
    }

    /// Koppen van mails, acht tegelijk onderweg, in de volgorde van `ids`.
    private func items(ids: [String], account: String) async -> [GmailMailItem] {
        let query = [URLQueryItem(name: "format", value: "metadata")]
            + GmailAPI.mailItemHeaders.map { URLQueryItem(name: "metadataHeaders", value: $0) }
        var found: [String: GmailMailItem] = [:]
        var pending = ids.makeIterator()
        await withTaskGroup(of: GmailMailItem?.self) { group in
            for _ in 0..<8 {
                guard let id = pending.next() else { break }
                group.addTask { await self.item(id: id, query: query, account: account) }
            }
            for await item in group {
                if let item { found[item.id] = item }
                if let id = pending.next() { group.addTask { await self.item(id: id, query: query, account: account) } }
            }
        }
        return ids.compactMap { found[$0] }
    }

    private func item(id: String, query: [URLQueryItem], account: String) async -> GmailMailItem? {
        guard let data = try? await api("messages/\(id)", query: query, account: account) else { return nil }
        return GmailAPI.mailItem(fromMessageJSON: data)
    }

    /// Mails volgens een zoekopdracht, één per gesprek.
    func list(query text: String, labels: [String] = [], account: String, max: Int = 50,
              includeSpamTrash: Bool = false) async throws -> [GmailMailItem] {
        try await listPage(query: text, labels: labels, account: account, max: max, includeSpamTrash: includeSpamTrash).items
    }

    /// Eén bladzijde daarvan; `next` haalt de bladzijde erna (nil: er is niets meer).
    func listPage(query text: String, labels: [String] = [], account: String, max: Int = 50,
                  includeSpamTrash: Bool = false, pageToken: String? = nil) async throws -> (items: [GmailMailItem], next: String?) {
        var query = [URLQueryItem(name: "maxResults", value: String(max))]
        if !text.isEmpty { query.append(URLQueryItem(name: "q", value: text)) }
        query += labels.map { URLQueryItem(name: "labelIds", value: $0) }
        if includeSpamTrash { query.append(URLQueryItem(name: "includeSpamTrash", value: "true")) }
        if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        let page = GmailAPI.messageRefs(fromListJSON: try await api("messages", query: query, account: account))
        var seen = Set<String>()
        let refs = page.refs.filter { seen.insert($0.threadID).inserted }
        return (await items(ids: refs.map(\.id), account: account), page.nextPageToken)
    }

    /// Loopt er al een (de app komt in beeld en de mail opent tegelijk), dan wacht deze daarop.
    func reloadAll() async {
        if let reloadTask { return await reloadTask.value }
        let task = Task {
            await withTaskGroup(of: Void.self) { group in
                for account in accounts { group.addTask { await self.reload(account) } }
            }
            lastRefresh = Date()
        }
        reloadTask = task
        await task.value
        reloadTask = nil
    }

    func reload(_ account: String) async {
        loading.insert(account)
        defer { loading.remove(account) }
        do {
            let items = try await list(query: "", labels: ["INBOX"], account: account)
            let sorted = items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            inbox[account] = sorted
            prefetchTasks[account]?.cancel()
            prefetchTasks[account] = Task { await self.prefetch(sorted, account: account) }
        } catch PhoneGmailError.notSignedIn {
        } catch {
            lastError = "\(displayName(account)): ophalen mislukt"
        }
    }

    /// Zoeken in meer mailboxen tegelijk; nieuwste eerst.
    func search(_ text: String, accounts chosen: [String], max: Int = 40) async -> [(account: String, item: GmailMailItem)] {
        await searchPage(text, from: chosen.map { ($0, nil) }, max: max).results
    }

    /// Eén bladzijde zoekresultaten per mailbox (`token` nil: de eerste), nieuwste eerst. `next`: per mailbox waar
    /// het verder gaat; mislukt een mailbox, dan staat daar dezelfde bladzijde weer (de volgende keer opnieuw).
    func searchPage(_ text: String, from pages: [(account: String, token: String?)], max: Int = 40)
        async -> (results: [(account: String, item: GmailMailItem)], next: [String: String]) {
        var results: [(account: String, item: GmailMailItem)] = []
        var next: [String: String] = [:]
        await withTaskGroup(of: (String, [GmailMailItem], String?).self) { group in
            for (account, token) in pages {
                group.addTask {
                    do {
                        let page = try await self.listPage(query: text, account: account, max: max, pageToken: token)
                        return (account, page.items, page.next)
                    } catch {
                        return (account, [], token)
                    }
                }
            }
            for await (account, items, token) in group {
                results += items.map { (account: account, item: $0) }
                if let token { next[account] = token }
            }
        }
        return (results.sorted { ($0.item.date ?? .distantPast) > ($1.item.date ?? .distantPast) }, next)
    }

    func thread(_ threadID: String, account: String) async throws -> [GmailThreadMessage] {
        let query = [URLQueryItem(name: "format", value: "metadata")]
            + ["From", "To", "Cc", "Bcc", "Subject"].map { URLQueryItem(name: "metadataHeaders", value: $0) }
        let data = try await api("threads/\(threadID)", query: query, account: account)
        guard let messages = GmailAPI.threadMessages(fromJSON: data) else { throw PhoneGmailError.http(0) }
        PhoneMailCache.saveThread(messages, id: threadID)
        return messages
    }

    /// Het gesprek zoals het de vorige keer was (of alvast opgehaald); `thread` haalt het actuele.
    func cachedThread(_ threadID: String) -> [GmailThreadMessage]? {
        PhoneMailCache.thread(threadID)
    }

    func content(_ messageID: String, account: String) async throws -> MailContent {
        let raw = try await raw(messageID, account: account)
        return await Task.detached(priority: .userInitiated) { MailContentParser.parse(raw) }.value
    }

    /// Alleen wat al bewaard is, zonder Gmail: om een gesprek meteen te tonen.
    func cachedContent(_ messageID: String) async -> MailContent? {
        guard let raw = rawCache[messageID] ?? PhoneMailCache.raw(messageID) else { return nil }
        rawCache[messageID] = raw
        return await Task.detached(priority: .userInitiated) { MailContentParser.parse(raw) }.value
    }

    /// Een mail zelf verandert nooit: eerst uit het geheugen, dan van schijf, anders van Gmail.
    private func raw(_ messageID: String, account: String) async throws -> Data {
        if let cached = rawCache[messageID] ?? PhoneMailCache.raw(messageID) {
            rawCache[messageID] = cached
            return cached
        }
        let data = try await api("messages/\(messageID)", query: [URLQueryItem(name: "format", value: "raw")],
                                 account: account)
        guard let decoded = GmailAPI.rawMessage(fromJSON: data) else { throw PhoneGmailError.http(0) }
        rawCache[messageID] = decoded
        PhoneMailCache.saveRaw(decoded, id: messageID)
        return decoded
    }

    /// Na het ophalen van de inbox: van de nieuwste gesprekken alvast het gesprek en de mails die bij het openen
    /// opengaan (de laatste en de ongelezen), zodat een mail meteen te lezen is.
    private func prefetch(_ items: [GmailMailItem], account: String) async {
        for item in items.prefix(15) {
            guard !Task.isCancelled else { return }
            let messages: [GmailThreadMessage]
            if let cached = PhoneMailCache.thread(item.threadID), cached.contains(where: { $0.id == item.id }) {
                messages = cached
            } else if let fresh = try? await thread(item.threadID, account: account) {
                messages = fresh
            } else {
                continue
            }
            var ids = messages.filter { $0.labels.contains("UNREAD") }.map(\.id)
            if let last = messages.last { ids.append(last.id) }
            // shortcut: mails met bijlagen (multipart/mixed) niet vooraf, ze kunnen groot zijn; bij openen wel.
            if item.mimeType.lowercased().hasPrefix("multipart/mixed") { ids.removeAll { $0 == item.id } }
            for id in Set(ids) where !PhoneMailCache.hasRaw(id) {
                guard !Task.isCancelled else { return }
                _ = try? await raw(id, account: account)
                rawCache[id] = nil  // op schijf is genoeg; het geheugen alleen voor wat je opent
            }
        }
    }

    // MARK: Mappen en concepten

    /// Aantallen van een label (`users.labels.get`): mails in totaal en gesprekken ongelezen.
    func labelCounts(_ labelID: String, account: String) async -> PhoneLabelCounts? {
        guard let data = try? await api("labels/\(labelID)", account: account),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let total = (json["messagesTotal"] as? NSNumber)?.intValue ?? 0
        let unread = (json["threadsUnread"] as? NSNumber)?.intValue ?? 0
        return PhoneLabelCounts(total: total, unread: unread)
    }

    /// De eigen labels van een mailbox (type "user"), op naam, met het aantal mails.
    func userLabels(account: String) async throws -> [PhoneLabel] {
        let data = try await api("labels", account: account)
        let labels = MailFolders.userTree(GmailAPI.labels(fromJSON: data))
        var counts: [String: PhoneLabelCounts] = [:]
        await withTaskGroup(of: (String, PhoneLabelCounts?).self) { group in
            for id in labels.map(\.id) {
                group.addTask { (id, await self.labelCounts(id, account: account)) }
            }
            for await (id, count) in group {
                if let count { counts[id] = count }
            }
        }
        return labels.map { PhoneLabel(label: $0, total: counts[$0.id]?.total, unread: counts[$0.id]?.unread) }
    }

    /// Een gesprek als regel voor een lijst (voor sterren buiten de inbox): de nieuwste mail die geen concept is.
    func threadItem(_ threadID: String, account: String) async -> GmailMailItem? {
        guard let messages = try? await thread(threadID, account: account),
              let last = messages.last(where: { !$0.labels.contains("DRAFT") }) ?? messages.last else { return nil }
        let sender = MailAddress.parse(last.from).valid.first
        let recipients = (MailAddress.parse(last.to).valid + MailAddress.parse(last.cc).valid).map { $0.address.lowercased() }
        let labels = Array(Set(messages.flatMap(\.labels)))
        return GmailMailItem(id: last.id, threadID: threadID, fromName: sender?.name, fromAddress: sender?.address,
                             recipients: recipients, subject: last.subject, snippet: last.snippet, date: last.date,
                             labels: labels)
    }

    /// Met ster (de sterren van Werkbank) in deze mailbox: wat in de inbox staat, en gesprekken buiten de inbox die
    /// in deze mailbox gevonden worden (hooguit dertig).
    func starredItems(account: String) async -> [GmailMailItem] {
        let threads = PhoneStars.shared.threads
        var items = inbox[account]?.filter { threads.contains($0.threadID) } ?? []
        let known = Set(inbox.values.flatMap { $0 }.map(\.threadID))
        for threadID in threads.subtracting(known).sorted().prefix(30) {
            if let item = await threadItem(threadID, account: account) { items.append(item) }
        }
        return items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// Bewaart een concept in Gmail: nieuw, of `draftID` bijwerken (zo pakt een andere mailapp het op). Geeft het id van
    /// het concept terug; is het intussen weg (verstuurd of weggegooid), dan komt er een nieuw.
    func saveDraft(_ raw: Data, draftID: String?, threadID: String?, account: String) async throws -> String {
        var message: [String: Any] = ["raw": Base64URL.encode(raw)]
        if let threadID { message["threadId"] = threadID }
        if let draftID,
           let body = try? JSONSerialization.data(withJSONObject: ["id": draftID, "message": message]),
           (try? await api("drafts/\(draftID)", method: "PUT", body: body, account: account)) != nil {
            return draftID
        }
        let body = try JSONSerialization.data(withJSONObject: ["message": message])
        let response = try await api("drafts", method: "POST", body: body, account: account)
        guard let id = (try? JSONSerialization.jsonObject(with: response) as? [String: Any])?["id"] as? String else {
            throw URLError(.badServerResponse)
        }
        return id
    }

    func deleteDraft(id: String, account: String) async {
        _ = try? await api("drafts/\(id)", method: "DELETE", account: account)
    }

    /// Een concept weggooien na het versturen: het concept-id zoeken bij het bericht en dat verwijderen. Mislukt dit,
    /// dan blijft het concept staan.
    func deleteDraft(messageID: String, account: String) async {
        if let id = await draftID(messageID: messageID, account: account) { await deleteDraft(id: id, account: account) }
    }

    /// Het id van het concept bij een bericht (in Gmail is een concept ook een bericht, met het label DRAFT).
    func draftID(messageID: String, account: String) async -> String? {
        var pageToken: String?
        for _ in 0..<5 {
            var query = [URLQueryItem(name: "maxResults", value: "100")]
            if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            guard let data = try? await api("drafts", query: query, account: account),
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            let drafts = json["drafts"] as? [[String: Any]] ?? []
            for draft in drafts {
                guard let id = draft["id"] as? String, let message = draft["message"] as? [String: Any],
                      (message["id"] as? String) == messageID else { continue }
                return id
            }
            pageToken = json["nextPageToken"] as? String
            if pageToken == nil { return nil }
        }
        return nil
    }

    // MARK: Handelingen

    private func modify(_ threadID: String, account: String, add: [String] = [], remove: [String] = []) async -> Bool {
        var change: [String: [String]] = [:]
        if !add.isEmpty { change["addLabelIds"] = add }
        if !remove.isEmpty { change["removeLabelIds"] = remove }
        guard let body = try? JSONSerialization.data(withJSONObject: change) else { return false }
        return (try? await api("threads/\(threadID)/modify", method: "POST", body: body, account: account)) != nil
    }

    func dropFromInbox(_ threadID: String) {
        for key in Array(inbox.keys) { inbox[key]?.removeAll { $0.threadID == threadID } }
        PhoneStars.shared.remove(threadID)
    }

    func archive(_ threads: [(threadID: String, account: String)]) async -> Int {
        threads.forEach { dropFromInbox($0.threadID) }
        var done = 0
        for thread in threads where await modify(thread.threadID, account: thread.account, remove: ["INBOX"]) { done += 1 }
        return done
    }

    /// Archiveren ongedaan maken: terug in de inbox (en een ster die er was weer terug).
    func unarchive(_ threads: [(threadID: String, account: String)], starred: Set<String> = []) async {
        for thread in threads { _ = await modify(thread.threadID, account: thread.account, add: ["INBOX"]) }
        let restars = threads.map(\.threadID).filter { starred.contains($0) && !PhoneStars.shared.contains($0) }
        if !restars.isEmpty { PhoneStars.shared.toggle(restars) }
        for account in Set(threads.map(\.account)) { await reload(account) }
    }

    func trash(_ threads: [(threadID: String, account: String)]) async -> Int {
        threads.forEach { dropFromInbox($0.threadID) }
        var done = 0
        for thread in threads where (try? await api("threads/\(thread.threadID)/trash", method: "POST",
                                                    account: thread.account)) != nil { done += 1 }
        return done
    }

    func setUnread(_ unread: Bool, _ threads: [(threadID: String, account: String)]) async {
        for thread in threads {
            for key in Array(inbox.keys) {
                guard let indices = inbox[key]?.indices.filter({ inbox[key]?[$0].threadID == thread.threadID }) else { continue }
                for index in indices {
                    var labels = inbox[key]?[index].labels.filter { $0 != "UNREAD" } ?? []
                    if unread { labels.append("UNREAD") }
                    inbox[key]?[index].labels = labels
                }
            }
            _ = await modify(thread.threadID, account: thread.account, add: unread ? ["UNREAD"] : [],
                             remove: unread ? [] : ["UNREAD"])
        }
    }

    /// Een gesprek naar een andere mailbox: de mails worden in de doelmailbox gezet (`messages.import`) en het gesprek
    /// gaat in de bron naar de prullenbak. Verplaatsen mag nooit een kopie achterlaten: staat een mail al in de
    /// doelmailbox (zelfde Message-ID), dan niet nog een keer; mislukt iets, dan gaat wat al is neergezet weer weg.
    func move(threadID: String, from source: String, to target: String) async -> Bool {
        guard let messages = try? await thread(threadID, account: source) else { return false }
        var imported: [String] = []
        func undoImports(_ ids: [String]) async {
            for id in ids { _ = try? await api("messages/\(id)/trash", method: "POST", account: target) }
        }
        for message in messages where !message.labels.contains("DRAFT") {
            guard let data = try? await api("messages/\(message.id)", query: [URLQueryItem(name: "format", value: "raw")],
                                            account: source),
                  let raw = GmailAPI.rawMessage(fromJSON: data) else {
                await undoImports(imported)
                return false
            }
            let labels = message.labels.filter { ["UNREAD", "STARRED", "IMPORTANT"].contains($0) } + ["INBOX"]
            if let rfcID = Self.messageIDHeader(raw), let existing = await existingMessage(rfc822ID: rfcID, account: target) {
                let change = try? JSONSerialization.data(withJSONObject: ["addLabelIds": labels])
                _ = try? await api("messages/\(existing)/modify", method: "POST", body: change, account: target)
                continue
            }
            let body = try? JSONSerialization.data(withJSONObject: ["raw": Base64URL.encode(raw), "labelIds": labels])
            guard let result = try? await api("messages/import", method: "POST", body: body, account: target),
                  let json = try? JSONSerialization.jsonObject(with: result) as? [String: Any],
                  let id = json["id"] as? String else {
                await undoImports(imported)
                return false
            }
            imported.append(id)
        }
        guard (try? await api("threads/\(threadID)/trash", method: "POST", account: source)) != nil else {
            await undoImports(imported)
            return false
        }
        dropFromInbox(threadID)
        await reload(target)
        return true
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

    /// Het id van dezelfde mail (zelfde Message-ID) in een mailbox, buiten prullenbak en spam.
    private func existingMessage(rfc822ID: String, account: String) async -> String? {
        guard let data = try? await api("messages", query: [URLQueryItem(name: "q", value: "rfc822msgid:\(rfc822ID)"),
                                                           URLQueryItem(name: "maxResults", value: "1")],
                                        account: account),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json["messages"] as? [[String: Any]])?.first else { return nil }
        return first["id"] as? String
    }

    @discardableResult
    func send(_ raw: Data, threadID: String?, account: String) async throws -> String? {
        var payload: [String: Any] = ["raw": Base64URL.encode(raw)]
        if let threadID { payload["threadId"] = threadID }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let response = try await api("messages/send", method: "POST", body: body, account: account)
        return (try? JSONSerialization.jsonObject(with: response) as? [String: Any])?["threadId"] as? String
    }

    // MARK: Hulp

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
}

/// Aantallen van een label.
struct PhoneLabelCounts: Equatable {
    var total: Int
    var unread: Int
}

/// Een eigen label van een mailbox met het aantal mails.
struct PhoneLabel: Identifiable, Hashable {
    let label: GmailLabel
    var total: Int?
    var unread: Int?
    var id: String { label.id }
}

enum PhoneGmailError: Error, LocalizedError {
    case notSignedIn
    case http(Int)
    case oauth(Bool, String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: "Niet ingelogd"
        case .http(let status): "Gmail gaf fout \(status)"
        case .oauth(_, let text): text
        }
    }
}

/// Het inlogvenster van Google hangt aan het venster van de app.
final class PhoneWebAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first.map { UIWindow(windowScene: $0) }
                ?? ASPresentationAnchor()
        }
    }
}

/// Refresh-tokens per mailbox in de sleutelhanger (alleen op dit toestel).
enum PhoneKeychain {
    static let service = "Werkbank.Gmail.iPhone"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, account: String) {
        SecItemDelete(query(account) as CFDictionary)
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

/// Sterren van Werkbank (niet die van Gmail): per gesprek, dezelfde lijst als de kolommen op de Mac, via iCloud.
@MainActor
@Observable
final class PhoneStars {
    static let shared = PhoneStars()
    static let key = "mailColumns.starred"

    /// In de testmodus twee verzonnen mails met ster (`TestGmail`).
    private(set) var threads: Set<String> = TestMode.isOn ? TestGmail.starredThreads
        : Set(UserDefaults.standard.stringArray(forKey: PhoneStars.key) ?? [])

    func contains(_ threadID: String) -> Bool { threads.contains(threadID) }

    func toggle(_ threadIDs: [String]) {
        let on = !threadIDs.allSatisfy(contains)
        if on { threads.formUnion(threadIDs) } else { threads.subtract(threadIDs) }
        save()
    }

    func remove(_ threadID: String) {
        guard threads.contains(threadID) else { return }
        threads.remove(threadID)
        save()
    }

    /// Na het overnemen van iCloud.
    func reload() {
        guard !TestMode.isOn else { return }
        threads = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
    }

    private func save() {
        PhonePreferencesSync.shared.set(threads.sorted(), forKey: Self.key)
    }
}
