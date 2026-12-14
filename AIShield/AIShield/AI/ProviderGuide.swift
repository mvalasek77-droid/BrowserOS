import Foundation

/// How to get an API key for each provider, what it costs and how to cap spending. Shown in
/// the provider setup screen and the plan screen. Anthropic prices are its published API
/// rates; other providers change theirs often, so the app links to their price pages.
extension AIProviderKind {
    /// Numbered steps to create a key.
    var keySteps: [String] {
        switch self {
        case .apple:
            return []
        case .anthropic, .fable:
            return [
                "Open console.anthropic.com and create an account. This is separate from a Claude.ai subscription.",
                "Go to **Billing**, add a payment method and buy credits. Anthropic bills prepaid credits, starting at $5.",
                "Go to **Settings > Limits** and set a monthly spend limit, for example $20.",
                "Go to **API Keys**, tap **Create Key**, name it \"AI Threat Scan\" and copy it. It's shown only once.",
                "Paste it here, then tap **Test Key**.",
            ]
        case .openai:
            return [
                "Open platform.openai.com and create an account. This is separate from a ChatGPT subscription.",
                "Go to **Settings > Billing**, add a payment method and buy credits. Turn off auto-recharge, or set a low limit.",
                "Go to **Settings > Limits** and set a monthly budget, for example $20.",
                "Go to **API keys**, tap **Create new secret key**, name it \"AI Threat Scan\" and copy it. It's shown only once.",
                "Paste it here, then tap **Test Key**.",
            ]
        case .gemini:
            return [
                "Open aistudio.google.com and sign in with your Google account.",
                "Tap **Get API key**, then **Create API key**. Google creates a Cloud project for it.",
                "To go beyond the free usage limits, turn on billing for that project in Google Cloud, and set a budget alert under **Billing > Budgets & alerts**.",
                "Copy the key, paste it here and tap **Test Key**.",
            ]
        case .grok:
            return [
                "Open console.x.ai and create an account.",
                "Go to **Billing** and add credits. Set a spending limit there too.",
                "Go to **API Keys**, create a key named \"AI Threat Scan\" and copy it.",
                "Paste it here, then tap **Test Key**.",
            ]
        case .apex:
            return [
                "Sign in to your Apex AI provider's dashboard.",
                "Create an API key and copy it, along with the API base URL (it ends in /v1) and the model ID.",
                "Enter all three here. The endpoint must support OpenAI-style chat completions with tool calling.",
                "Tap **Test Key**.",
            ]
        }
    }

    /// What the provider charges, in plain language.
    var feeSummary: String {
        switch self {
        case .apple:
            return "Free. Runs on your iPhone."
        case .anthropic:
            return "Claude Opus 5.5: $4 per million input tokens, $20 per million output tokens, $0.01 per web search. An Ultra investigation typically costs about $0.10–$1, depending on how much the AI has to check."
        case .fable:
            return "Claude Fable 5.2: $8 per million input tokens, $40 per million output tokens, $0.01 per web search. A Max investigation typically costs $0.50–$4, capped by the spending limit you set in AI Threat Scan (default $5)."
        case .openai:
            return "OpenAI charges per token at the rates on its pricing page; its flagship models cost a few dollars per million input tokens and more for output. An investigation usually costs cents to about a dollar."
        case .gemini:
            return "Google charges per token at the rates on its pricing page, and offers limited free usage. An investigation usually costs cents to about a dollar."
        case .grok:
            return "xAI charges per token at the rates on its pricing page. An investigation usually costs cents to about a dollar."
        case .apex:
            return "Your provider's own per-token rates apply."
        }
    }

    var pricingURL: URL? {
        switch self {
        case .anthropic, .fable: return URL(string: "https://www.anthropic.com/pricing#api")
        case .openai: return URL(string: "https://openai.com/api/pricing/")
        case .gemini: return URL(string: "https://ai.google.dev/gemini-api/docs/pricing")
        case .grok: return URL(string: "https://docs.x.ai/docs/models")
        default: return nil
        }
    }

    /// A token is about three-quarters of a word; this explains it once.
    static let tokenExplainer = "A token is about ¾ of a word. An investigation reads your case plus everything its tools find (scan results, DNS answers, web pages), so its size grows with how much it has to check."
}
