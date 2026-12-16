import Foundation

/// What a one-line test request to an AI provider says about the customer's key, in words
/// they can act on. The request itself is made by `KeyTester`; this part is pure so every
/// provider's error shapes can be unit-tested.
enum KeyTestOutcome: Equatable, Sendable {
    case works
    case keyRejected
    case noCredit
    case modelNotFound
    case rateLimited
    case providerDown(Int)
    case unreachable(String)
    case other(Int, String)

    var isSuccess: Bool { self == .works }
}

enum KeyTest {
    /// The fixed prompt the test sends. Contains nothing about the customer.
    static let prompt = "Reply with the single word OK."

    static func classify(status: Int, body: [String: Any]) -> KeyTestOutcome {
        if (200..<300).contains(status) { return .works }
        let error = body["error"] as? [String: Any]
        let detail = [error?["message"] as? String, body["error"] as? String, error?["type"] as? String,
                      error?["status"] as? String, error?["code"] as? String, body["message"] as? String]
            .compactMap { $0 }.joined(separator: " ")
        let text = detail.lowercased()

        // Billing first: providers report it as 400, 402, 403 or 429.
        if ["credit balance", "credits", "insufficient_quota", "billing", "payment", "purchase"].contains(where: text.contains) || status == 402 {
            return .noCredit
        }
        // Gemini answers a bad key with 400 "API key not valid".
        if status == 401 || ["api key not valid", "invalid api key", "incorrect api key", "invalid x-api-key", "api_key_invalid", "authentication"].contains(where: text.contains) {
            return .keyRejected
        }
        if status == 404 || (text.contains("model") && ["not found", "does not exist", "not supported", "unknown", "invalid model"].contains(where: text.contains)) {
            return .modelNotFound
        }
        if status == 403 { return .keyRejected }
        if status == 429 { return .rateLimited }
        if status >= 500 { return .providerDown(status) }
        return .other(status, detail)
    }

    /// One or two sentences for the setup screen.
    static func message(_ outcome: KeyTestOutcome, provider: String, model: String, milliseconds: Int) -> String {
        switch outcome {
        case .works:
            let seconds = (Double(milliseconds) / 1000).formatted(.number.precision(.fractionLength(1)))
            return "Works. \(model) accepted the test request in \(seconds) s."
        case .keyRejected:
            return "\(provider) didn't accept this key. Copy it again from \(provider)'s console. Check it wasn't revoked, and that no spaces or missing characters crept in."
        case .noCredit:
            return "\(provider) reported a billing issue. Check your account credit and payment method, then test again."
        case .modelNotFound:
            return "\(provider) couldn't find the model “\(model)” for this request. Check your model ID and account access."
        case .rateLimited:
            return "\(provider) is limiting requests. Check your quota or try again later."
        case .providerDown(let status):
            return "\(provider) is having problems right now (error \(status)). Your key may be fine. Try again in a few minutes."
        case .unreachable(let reason):
            return "Couldn't reach \(provider). \(reason) Check your internet connection."
        case .other(let status, let detail):
            if (200..<300).contains(status) { return "Couldn't verify the key. \(provider) sent an unexpected response." }
            return "\(provider) answered with error \(status).\(detail.isEmpty ? "" : " \(detail)")"
        }
    }
}
