import Foundation

/// A single detector. Checks must never throw: failures are reported as `.info` findings.
protocol SecurityCheck: Sendable {
    var name: String { get }
    var category: FindingCategory { get }
    func run() async -> [Finding]
    /// The confirmation pass after `run()` found something critical. Must test the same
    /// things as the first pass, or "not seen on re-test" would be a false reassurance.
    func confirm(after first: [Finding]) async -> [Finding]
}

extension SecurityCheck {
    func confirm(after first: [Finding]) async -> [Finding] { await run() }
}

enum Probe {
    /// An ephemeral session that never caches, never reuses cookies and gives up quickly.
    static func makeSession(timeout: TimeInterval = 8) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout + 2
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }
}
