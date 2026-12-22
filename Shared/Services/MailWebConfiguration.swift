import WebKit

extension WKWebViewConfiguration {
    /// Voor elk webvlak met mail: zonder JavaScript, en allemaal in dezelfde procesgroep. Met een eigen groep vraagt
    /// WebKit bij elk vlak (elk bericht in een gesprek) alle lettertypen opnieuw op: 50 ms op de hoofddraad, tegen 6 met
    /// een gedeelde (gemeten). Apple noemt de groep sinds macOS 12 "zonder effect"; op dit punt klopt dat dus niet.
    @MainActor static func mail() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.processPool = pool
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        return configuration
    }

    @MainActor private static let pool = WKProcessPool()
}
