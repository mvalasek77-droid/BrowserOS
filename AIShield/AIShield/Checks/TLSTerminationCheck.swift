import Foundation
import Network

/// Opens fresh HTTPS connections to Cloudflare's diagnostics page, once by IP (no server
/// name sent) and once by name, and compares the TLS version and HTTP protocol this phone
/// negotiated with what Cloudflare says it received. See `TLSTerminationEvaluator`.
struct TLSTerminationCheck: SecurityCheck {
    let name = "Connection relay"
    let category = FindingCategory.network

    static let targets = ["https://1.1.1.1/cdn-cgi/trace", "https://www.cloudflare.com/cdn-cgi/trace"]

    func run() async -> [Finding] {
        let observations = await withTaskGroup(of: TraceObservation.self) { group in
            for target in Self.targets { group.addTask { await Self.observe(target) } }
            var out: [TraceObservation] = []
            for await o in group { out.append(o) }
            return out
        }
        return TLSTerminationEvaluator.evaluate(observations)
    }

    static func observe(_ urlString: String) async -> TraceObservation {
        let url = URL(string: urlString)!
        let host = url.host ?? urlString
        let recorder = MetricsRecorder()
        let session = Probe.makeSession(timeout: 8)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(from: url, delegate: recorder)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                return TraceObservation(target: host, trace: [:], error: "Unexpected response")
            }
            return TraceObservation(target: host, clientTLS: recorder.tlsVersion, clientProtocol: recorder.alpn,
                                    trace: TLSTerminationEvaluator.parseTrace(String(decoding: data, as: UTF8.self)))
        } catch {
            return TraceObservation(target: host, trace: [:], error: error.localizedDescription)
        }
    }
}

/// Captures the negotiated TLS version and ALPN protocol of the request's final transaction.
private final class MetricsRecorder: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _tls: String?
    private var _alpn: String?
    var tlsVersion: String? { lock.withLock { _tls } }
    var alpn: String? { lock.withLock { _alpn } }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let t = metrics.transactionMetrics.last(where: { $0.resourceFetchType == .networkLoad }) else { return }
        let version: String? = switch t.negotiatedTLSProtocolVersion {
        case .TLSv13?: "TLSv1.3"
        case .TLSv12?: "TLSv1.2"
        case .TLSv11?: "TLSv1.1"
        case .TLSv10?: "TLSv1.0"
        default: nil
        }
        lock.withLock {
            _tls = version
            _alpn = t.networkProtocolName
        }
    }
}

/// Sends one DNS question over raw UDP to a specific server, bypassing the system resolver.
enum UDPDNSProbe {
    static func ask(server: String, name: String, type: DNSWire.RecordType, class qclass: DNSWire.RecordClass,
                    timeout: TimeInterval = 3) async -> DNSTransitObservation {
        let id = UInt16.random(in: 1...UInt16.max)
        let query = DNSWire.query(id: id, name: name, type: type, class: qclass)
        let connection = NWConnection(host: NWEndpoint.Host(server), port: 53, using: .udp)
        let once = Once()

        return await withCheckedContinuation { continuation in
            func finish(_ result: DNSTransitObservation) {
                guard once.claim() else { return }
                connection.cancel()
                continuation.resume(returning: result)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: Data(query), completion: .contentProcessed { error in
                        if error != nil { finish(.noResponse) }
                    })
                    connection.receiveMessage { data, _, _, _ in
                        guard let data, let response = DNSWire.parse([UInt8](data)),
                              response.isResponse, response.id == id else { return finish(.noResponse) }
                        finish(.answered(rcode: response.rcode, texts: response.answers.compactMap(\.text)))
                    }
                case .failed, .cancelled:
                    finish(.noResponse)
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(.noResponse) }
        }
    }
}

/// Thread-safe one-shot flag.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool { lock.withLock { defer { done = true }; return !done } }
}
