import Foundation
import Security

/// Connects to well-known HTTPS sites and inspects the certificate chain iOS actually
/// receives. On a clean network it comes from the site's real CA; behind an interception
/// proxy (with or without a user-installed root) it doesn't.
struct TLSInterceptionCheck: SecurityCheck {
    let name = "HTTPS interception"
    let category = FindingCategory.network

    func run() async -> [Finding] {
        let observations = await withTaskGroup(of: TLSObservation.self) { group in
            for host in CertificateHeuristics.probeHosts {
                group.addTask { await Self.probe(host) }
            }
            var out: [TLSObservation] = []
            for await obs in group { out.append(obs) }
            return out.sorted { $0.host < $1.host }
        }
        return CertificateHeuristics.evaluate(observations)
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
                                  error: nil, certificateFailure: false)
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

    var subjects: [String] { lock.lock(); defer { lock.unlock() }; return _subjects }
    var trusted: Bool { lock.lock(); defer { lock.unlock() }; return _trusted }
    var evaluated: Bool { lock.lock(); defer { lock.unlock() }; return _evaluated }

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

        lock.lock()
        _subjects = names
        _trusted = ok
        _evaluated = true
        lock.unlock()

        return (.performDefaultHandling, nil)
    }
}
