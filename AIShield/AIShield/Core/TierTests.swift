import Foundation

/// One security test, which plan includes it, and a plain explanation. This is the single
/// source for the plan comparison, Settings > What each plan tests, and the guide.
struct TierTest: Identifiable, Hashable, Sendable {
    var id: String { name }
    let name: String
    let symbol: String
    let tier: PlanTier
    /// What it does, in one or two plain sentences.
    let what: String
    /// The attack it catches.
    let why: String
    /// When it runs.
    let when: String
}

enum TierTests {
    /// Sites checked by the HTTPS interception test in every scan, by plan.
    static func bankingSitesChecked(for tier: PlanTier) -> Int {
        tier >= .ultra ? CertificateHeuristics.highValueHosts.count : 6
    }

    static let maxWatchedSites = 10

    static let all: [TierTest] = [
        // Free: every attack scan.
        TierTest(name: "HTTPS interception", symbol: "lock.trianglebadge.exclamationmark", tier: .free,
                 what: "Checks the security certificates of Google, Apple, Microsoft and GitHub plus 6 banking, email and payment sites picked at random: the right kind of authority, published in public transparency logs, a legal lifetime, and no single authority signing everyone.",
                 why: "Someone decrypting your secure connections to read passwords, using a fake hotspot or a certificate planted on your phone.",
                 when: "Every scan"),
        TierTest(name: "Connection relay", symbol: "arrow.left.arrow.right.circle", tier: .free,
                 what: "Compares what your iPhone negotiated with what a test server says it received.",
                 why: "A middleman that decrypts and passes traffic on, even with a certificate your phone trusts.",
                 when: "Every scan"),
        TierTest(name: "DNS hijacking", symbol: "point.3.connected.trianglepath.dotted", tier: .free,
                 what: "Compares your network's website lookups with fixed addresses and encrypted DNS, checks made-up names aren't answered, and asks Cloudflare directly to catch interception.",
                 why: "Lookups answered with an attacker's server, so a typed bank address opens a copy.",
                 when: "Every scan"),
        TierTest(name: "DNS watch", symbol: "eye", tier: .free,
                 what: "Remembers who handles DNS on each network and warns when that changes.",
                 why: "A router whose DNS settings were quietly switched, even if every answer still looks right.",
                 when: "Every scan, on network changes and in the background"),
        TierTest(name: "Traffic redirection", symbol: "arrow.triangle.branch", tier: .free,
                 what: "Looks for proxies, proxy scripts and VPN tunnels on the device.",
                 why: "A profile or VPN that routes all your traffic through someone else's machine.",
                 when: "Every scan"),
        TierTest(name: "Content injection", symbol: "chevron.left.forwardslash.chevron.right", tier: .free,
                 what: "Downloads two fixed test pages from Apple and Google and checks they arrive unchanged.",
                 why: "A network rewriting pages to add fake sign-in forms or malicious code.",
                 when: "Every scan"),
        TierTest(name: "Device compromise", symbol: "iphone.gen3.radiowaves.left.and.right", tier: .free,
                 what: "Looks for jailbreaks, a broken sandbox, injected hacking libraries, SSH and Frida servers, and a tampered copy of AI Threat Scan.",
                 why: "Someone tampering with the phone itself to run surveillance tools.",
                 when: "Every full scan"),
        TierTest(name: "Device protection", symbol: "lock.iphone", tier: .free,
                 what: "Checks your passcode, iOS version and Lockdown Mode.",
                 why: "Known iOS flaws and unprotected phones, the easiest way in.",
                 when: "Every full scan"),
        TierTest(name: "Scam message checker", symbol: "text.bubble", tier: .free,
                 what: "Scores pasted messages and links for phishing, voice-clone and deepfake scam scripts, on your iPhone.",
                 why: "AI-written messages that pressure you into paying, sharing codes or clicking.",
                 when: "When you paste a message"),

        // Ultra: deeper versions.
        TierTest(name: "Full banking sweep", symbol: "building.columns", tier: .ultra,
                 what: "The HTTPS interception test checks all \(CertificateHeuristics.highValueHosts.count) banking, email, payment and messaging sites every scan, instead of 6 at random.",
                 why: "Selective interception that only targets a few banks or email providers and leaves everything else alone to avoid detection.",
                 when: "Every scan"),
        TierTest(name: "DNS Deep Dive", symbol: "signpost.right.and.left", tier: .ultra,
                 what: "Finds who answers your lookups and which company owns that server, whether apps can reach other DNS services, whether encrypted DNS is blocked, and whether answers are honest, including signature checking (DNSSEC) and banking sites that must prove who they are.",
                 why: "A network quietly controlling or rewriting where your apps connect, explained in plain language with what to do.",
                 when: "When you start it, or when the AI investigator runs it"),
        TierTest(name: "Password breach check", symbol: "key.viewfinder", tier: .ultra,
                 what: "Checks whether a password appears in known data breaches. Only the first 5 characters of a one-way fingerprint (SHA-1 hash) leave your iPhone; the password itself never does.",
                 why: "Credential stuffing: criminals automatically try leaked passwords on every bank, email and shopping site.",
                 when: "When you check a password"),

        // Max: your own sites and the full audit.
        TierTest(name: "Watched sites", symbol: "binoculars", tier: .max,
                 what: "Up to \(maxWatchedSites) sites you choose (your bank, work email, crypto exchange) are checked every scan: their certificate must be genuine and their address must match encrypted DNS.",
                 why: "Attacks aimed at the specific sites you use, which no fixed list can cover.",
                 when: "Every scan"),
        TierTest(name: "Full audit", symbol: "checklist.checked", tier: .max,
                 what: "One tap runs every network and device test, the full banking sweep, your watched sites and the DNS Deep Dive together, with automatic re-tests of anything serious.",
                 why: "Gives the most complete picture before something important, like online banking on a new network.",
                 when: "When you start it"),
    ]

    static let bankingSweep = "Full banking sweep", dnsDeepDive = "DNS Deep Dive", passwordCheck = "Password breach check",
               watchedSites = "Watched sites", fullAudit = "Full audit"

    /// Looks up a test by one of the names above.
    static func named(_ name: String) -> TierTest {
        guard let test = all.first(where: { $0.name == name }) else { preconditionFailure("Unknown test \(name)") }
        return test
    }

    static func included(in tier: PlanTier) -> [TierTest] { all.filter { $0.tier <= tier } }
    static func added(by tier: PlanTier) -> [TierTest] { all.filter { $0.tier == tier } }
}
