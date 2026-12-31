import Foundation
import Security

/// Connects to well-known HTTPS sites, plus a random sample of banking, email and payment
/// sites, and inspects the certificate chain iOS actually receives. For each it records the
/// issuer chain, whether iOS found the certificate in public Certificate Transparency logs,
/// and the certificate's lifetime. Interception roots installed on a phone produce
/// certificates that are unlogged, too long-lived, or all signed by one authority.
struct TLSInterceptionCheck: SecurityCheck {
    let name = "HTTPS interception"
    let category = FindingCategory.network

    func run() async -> [Finding] {
        // Ultra and Max check every banking, email and payment site; Free samples 6 at random.
        await check(CertificateHeuristics.probeHosts(sample: TierTests.bankingSitesChecked(for: PlanTier.stored)))
    }

    /// Re-tests exactly the sites the first pass flagged (plus the fixed ones), not a new
    /// random sample.
    func confirm(after first: [Finding]) async -> [Finding] {
        await check(CertificateHeuristics.hostsToConfirm(first))
    }

    private func check(_ hosts: [String]) async -> [Finding] {
        let observations = await withTaskGroup(of: TLSObservation.self) { group in
            for host in hosts {
                group.addTask { await Self.probe(host) }
            }
            var out: [TLSObservation] = []
            for await obs in group { out.append(obs) }
            return out.sorted { $0.host < $1.host }
        }
        CertificateAuthorityStore.recordSeen(observations)
        return CertificateHeuristics.evaluate(observations, accepted: CertificateAuthorityStore.accepted())
    }

    static func probe(_ host: String) async -> TLSObservation {
        let capture = ChainCapture()
        // A fresh session per host guarantees a new TLS handshake (no connection reuse).
        let session = Probe.makeSession(timeout: 8)
        defer { session.finishTasksAndInvalidate() }

        guard let url = URL(string: "https://\(host)/") else {
            return TLSObservation(host: host, chainSubjects: [], trusted: false, error: "Invalid host", certificateFailure: false)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"

        do {
            _ = try await session.data(for: request, delegate: capture)
            return TLSObservation(host: host, chainSubjects: capture.subjects, trusted: capture.trusted,
                                  error: nil, certificateFailure: false,
                                  certificateTransparency: capture.certificateTransparency,
                                  leafValidityDays: capture.leafValidityDays)
        } catch let error as URLError {
            let certCodes: Set<URLError.Code> = [.serverCertificateUntrusted, .serverCertificateHasBadDate,
                                                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
                                                 .secureConnectionFailed]
            // secureConnectionFailed can also be a plain network hiccup; only count it if trust evaluation failed.
            let isCert = certCodes.contains(error.code) && (error.code != .secureConnectionFailed || capture.evaluated && !capture.trusted)
            return TLSObservation(host: host, chainSubjects: capture.subjects, trusted: capture.trusted,
                                  error: error.localizedDescription, certificateFailure: isCert)
        } catch {
            return TLSObservation(host: host, chainSubjects: capture.subjects, trusted: false,
                                  error: error.localizedDescription, certificateFailure: false)
        }
    }
}

/// Task delegate that records the server's chain, then lets iOS apply its normal trust rules.
/// It never weakens validation: an untrusted chain still fails the request.
private final class ChainCapture: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _subjects: [String] = []
    private var _trusted = false
    private var _evaluated = false
    private var _ct: Bool?
    private var _validityDays: Int?

    var subjects: [String] { lock.lock(); defer { lock.unlock() }; return _subjects }
    var trusted: Bool { lock.lock(); defer { lock.unlock() }; return _trusted }
    var evaluated: Bool { lock.lock(); defer { lock.unlock() }; return _evaluated }
    var certificateTransparency: Bool? { lock.lock(); defer { lock.unlock() }; return _ct }
    var leafValidityDays: Int? { lock.lock(); defer { lock.unlock() }; return _validityDays }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            return (.performDefaultHandling, nil)
        }
        var error: CFError?
        let ok = SecTrustEvaluateWithError(trust, &error)
        let chain = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []
        let names = chain.map { (SecCertificateCopySubjectSummary($0) as String?) ?? "?" }

        // After evaluation, the result dictionary says whether the leaf satisfied iOS's
        // Certificate Transparency policy (true only for publicly logged certificates).
        var ct: Bool?
        if ok, let result = SecTrustCopyResult(trust) as? [String: Any] {
            ct = (result[kSecTrustCertificateTransparency as String] as? Bool) ?? false
        }

        var validityDays: Int?
        if #available(iOS 18.0, *), let leaf = chain.first,
           let start = SecCertificateCopyNotValidBeforeDate(leaf) as Date?,
           let end = SecCertificateCopyNotValidAfterDate(leaf) as Date? {
            validityDays = Int((end.timeIntervalSince(start) / 86_400).rounded(.down))
        }

        lock.withLock {
            _subjects = names
            _trusted = ok
            _evaluated = true
            _ct = ct
            _validityDays = validityDays
        }

        return (.performDefaultHandling, nil)
    }
}

/// Certificate authorities the user confirmed as expected, per site ("This change is expected"
/// on an unexpected-authority warning). Only that site with that exact root is excused: any
/// other root still raises the warning.
enum CertificateAuthorityStore {
    private static let acceptedKey = "acceptedCertificateRoots"
    private static let seenKey = "lastSeenCertificateRoots"
    private static let lock = NSLock()

    static func accepted() -> [String: String] {
        lock.withLock { UserDefaults.standard.dictionary(forKey: acceptedKey) as? [String: String] ?? [:] }
    }

    /// The root each site presented in the latest scan, so the warning's button accepts what
    /// the user was shown.
    static func recordSeen(_ observations: [TLSObservation]) {
        lock.withLock {
            var seen = UserDefaults.standard.dictionary(forKey: seenKey) as? [String: String] ?? [:]
            for obs in observations {
                if let root = CertificateHeuristics.anchor(obs) { seen[obs.host] = root }
            }
            UserDefaults.standard.set(seen, forKey: seenKey)
        }
    }

    static func lastSeenRoot(for host: String) -> String? {
        lock.withLock { (UserDefaults.standard.dictionary(forKey: seenKey) as? [String: String])?[host] }
    }

    /// Accepts the root last seen for this site. Returns false if there is none to accept.
    @discardableResult
    static func acceptLastSeen(for host: String) -> Bool {
        guard let root = lastSeenRoot(for: host) else { return false }
        lock.withLock {
            var accepted = UserDefaults.standard.dictionary(forKey: acceptedKey) as? [String: String] ?? [:]
            accepted[host] = root
            UserDefaults.standard.set(accepted, forKey: acceptedKey)
        }
        return true
    }

    static func reset() {
        lock.withLock {
            UserDefaults.standard.removeObject(forKey: acceptedKey)
            UserDefaults.standard.removeObject(forKey: seenKey)
        }
    }
}
