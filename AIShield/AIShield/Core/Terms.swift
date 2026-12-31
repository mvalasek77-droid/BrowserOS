import Foundation

/// What people accept before using AI Threat Scan: the terms of use and, in plain language, what
/// the app can't do. Raise `currentVersion` whenever this text changes materially; everyone
/// who accepted an older version is asked again on their next launch.
enum Terms {
    static let currentVersion = 1
    static let acceptedVersionKey = "acceptedTermsVersion"
    static let acceptedDateKey = "acceptedTermsDate"

    static func needsAcceptance(acceptedVersion: Int) -> Bool { acceptedVersion < currentVersion }

    struct Limitation: Hashable, Identifiable {
        var id: String { title }
        let symbol: String
        let title: String
        let detail: String
    }

    /// Stated limitations, shown before acceptance and in Settings > Terms & Limitations.
    static let limitations: [Limitation] = [
        Limitation(symbol: "checkmark.shield", title: "A clean result isn't a guarantee",
                   detail: "AI Threat Scan detects the traces attacks leave on your network and iPhone. Some attacks leave none, so \"No attack detected\" means none was found, not that none exists."),
        Limitation(symbol: "lock.iphone", title: "iOS limits what any app can see",
                   detail: "No App Store app can read other apps' traffic, call audio, installed profiles or trusted certificates, or see other processes. AI Threat Scan can't either."),
        Limitation(symbol: "eye.slash", title: "Advanced spyware may go undetected",
                   detail: "Government-grade spyware such as Pegasus hides below where apps can look. If you could be personally targeted, turn on Lockdown Mode and seek a professional forensic check."),
        Limitation(symbol: "exclamationmark.bubble", title: "Some warnings have innocent causes",
                   detail: "VPNs, work and school networks, hotel Wi-Fi sign-in pages and some routers can look like attacks. AI Threat Scan explains likely causes, but you decide what to do."),
        Limitation(symbol: "brain", title: "AI can be wrong",
                   detail: "Investigations and scam scores are guidance, not certainty. Verify anything important, like a request for money, through a channel you already trust."),
        Limitation(symbol: "creditcard", title: "AI providers bill you separately",
                   detail: "On Ultra and Max, the AI company you connect (Anthropic, Google, xAI or your Apex AI provider) charges its usage to your own account. The subscription doesn't include it."),
        Limitation(symbol: "cross.case", title: "Not a substitute for professional help",
                   detail: "If you've lost money or think your accounts are compromised, contact your bank, the service involved and the police. AI Threat Scan's emergency steps help you start, nothing more."),
    ]

    /// The short statement next to the accept control.
    static let acceptanceStatement = "I've read the limitations above and accept the Terms of Use and Privacy Policy."
}
