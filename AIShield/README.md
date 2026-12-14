# AI Threat Scan (iOS)

An iPhone app that checks whether **your phone or the network it's on** shows signs of an attack, including the AI-assisted kind: automated man-in-the-middle kits, DNS spoofing used to serve AI-generated clone sites, malicious profiles, spyware tooling, and AI-written or voice-clone scam messages.

## What it detects

| Check | How it works | Signals |
|---|---|---|
| **HTTPS interception** | Fresh TLS connections to Google, Apple, Microsoft and GitHub, plus 6 banking, email and payment sites sampled at random from 20 each scan (defeats interception that spares the usual test hosts). For each chain it records the issuers, iOS's Certificate Transparency verdict (`SecTrustCopyResult` → `kSecTrustCertificateTransparency`) and the leaf lifetime (iOS 18+). | Rejected certificate, interception-vendor issuer, **leaf valid > 398 days** (no public CA may issue that, so it chains to a private root), **unlogged leaf while other hosts are logged** (CT is compared across hosts so an unavailable flag can't false-alarm), or **one non-public issuer for ≥ 3 unrelated companies** → **critical**. Unexpected but trusted CA on a baseline host → warning. |
| **Connection relay** | HTTPS to Cloudflare's `/cdn-cgi/trace` by IP and by name; compares the TLS version and ALPN protocol from `URLSessionTaskMetrics` with what the server reports receiving. | Mismatch (a TLS-terminating middlebox, even with a trusted root) → **critical**. Downgrade below TLS 1.3 → warning. Cloudflare Gateway → info. |
| **DNS hijacking** | Resolves names through the network's resolver and compares them with fixed anycast addresses and DNS-over-HTTPS addressed by IP; plus a raw UDP `id.server` CHAOS TXT query to 1.1.1.1/1.0.0.1 (own wire-format codec, `Core/DNSWire.swift`). | Canary resolves to the wrong IP, or a public site to a private IP → **critical**. Someone other than Cloudflare answers the direct query (transparent DNS interception), NXDOMAIN rewriting, or blocking → warning. |
| **Traffic redirection** | Reads the system proxy configuration. | Global HTTP proxy or PAC script → warning. VPN tunnel active → info. |
| **Content injection** | Two independent fixed plain-HTTP oracles: Apple's captive page and Google's empty `generate_204`. | Scripts/iframes injected → **critical**. Otherwise changed → warning (usually a Wi-Fi sign-in page). |
| **Device compromise** | Rootful and rootless jailbreak paths (checked with both `FileManager` and `access()`), system folders turned into symlinks, sandbox write and `fork()` tests, jailbreak URL schemes, hooking libraries loaded into the app (Frida, Substrate, ElleKit…), `DYLD_INSERT_LIBRARIES`, SSH/Frida listeners on 22/2222/27042/27043, an attached debugger, and app tampering (decrypted binary, or a provisioning profile from another team). | Any compromise signal → **critical**; tampered app copy → warning. |
| **Device protection** | Passcode/biometrics, iOS version, Lockdown Mode, organization management, guided check of profiles & root certificates. | No passcode → **critical**. Outdated iOS → warning. |

**Two-pass confirmation.** Any network check that reports something critical is re-run two seconds later (`ScanEngine.execute`, `Core/FindingConfirmation.swift`). Reproduced results stay critical and say so; one-off results are downgraded to a "Possible…" warning. This keeps the app trustworthy on flaky Wi-Fi without hiding real attacks.
| **Scam message check** | Paste a text, email, DM or call transcript. Scored on-device for pressure, impersonation, payment/code requests, secrecy, voice-clone "family emergency" scripts, deepfake meeting lures, remote-access requests, and deceptive links (look-alike domains, punycode, `@` tricks, raw IPs, shorteners). | Score 0–100 with an explanation for each red flag and what to do next. |

### Scan summary

After every scan, a summary card (`Core/ScanSummary.swift`, shown on the dashboard and in History) tells the customer in plain words:
- **What was checked:** the eight checks, what each looks for, and whether it passed, warned or failed.
- **What was found:** "You're safe", "No attack found, but…", or an alarm when an attack may be underway.
- **What to do:** for critical results, numbered steps to take right now (stop typing passwords, leave the Wi-Fi, back up and restore the device…), plus innocent explanations such as a work-managed phone or a hotel sign-in page, so the result informs rather than panics.

### AI Investigator

When a message or scan looks suspicious, an AI investigator takes over and **decides for itself what to check**. Its tools all run on the phone:

| Tool | What it does |
|---|---|
| `inspect_link` | Phishing heuristics, domain age from RDAP (new domains are a strong signal), DNS compared with encrypted DNS, and the site's HTTPS certificate issuer. It never opens the link's page, because that could tell a scammer the link was clicked. |
| `run_security_scan` | Re-runs the network and/or device detectors. |
| `analyze_text` | The on-device scam rule engine. |
| `get_scan_history` | Recent scans, to tell whether a problem is new or recurring. |
| `dns_deep_dive` | Runs the DNS deep dive (below) and returns its findings as text. |
| `attacker_playbook` | Red-team briefing from `Core/AttackPlaybook.swift`: the attack paths that fit the case's clues, each with the attacker's goal and moves, the traces left behind, how to hunt them with the other tools, and (by depth) next moves and evasion tricks. |
| Web search (Claude only) | Looks up scam reports, phone numbers, companies and domains. |

### First launch: tutorial and terms

Onboarding (`Views/OnboardingView.swift`) is a six-page tutorial: what the app does, how to scan and read the score, checking messages, the plans, **Before you start** (the stated limitations from `Core/Terms.swift`, with links to the Terms of Use and Privacy Policy, and a checkbox that must be ticked before **Accept & Continue** enables; swiping can't skip past it), then the alerts opt-in. Acceptance is stored as `acceptedTermsVersion` plus a date. Raising `Terms.currentVersion` makes existing users accept again (`TermsUpdateView`) before the app scans. Settings > Terms & Limitations re-shows them, and Settings > Show Tutorial Again replays the tutorial.

UI tests launch with `-UITestReset -UITestPlan free`; `-UITestPlan` (DEBUG builds only) pins the plan regardless of StoreKit purchases or `debug.forceTier`.

### Tests by plan

`Core/TierTests.swift` is the single catalog (plan comparison, Settings > What Each Plan Tests, guide). None of the tests use AI.

| Plan | Tests |
|---|---|
| Free | HTTPS interception (4 baseline + 6 random banking/email/payment sites), connection relay, DNS hijacking, DNS watch, traffic redirection, content injection, device compromise, device protection, scam message checker |
| Ultra | **Full banking sweep**: all 20 high-value hosts every scan (`TLSInterceptionCheck` reads `PlanTier.stored`). **DNS Deep Dive** (below). **Password breach check**: Have I Been Pwned range API with k-anonymity, only 5 hex chars of the SHA-1 leave the phone, `Add-Padding` on (`Core/PwnedPasswords.swift`) |
| Max | **Watched sites**: up to 10 user hosts, certificate + system-vs-DoH DNS each scan (`Core/WatchedSites.swift`, `Checks/WatchedSitesCheck.swift`). **Full audit**: every network and device check plus `DNSDeepDiveCheck` in one scan (`ScanEngine.runFullAudit`) |

Each provider's setup screen lists step-by-step key creation, fees and a pricing link (`AI/ProviderGuide.swift`). Claude Opus 5.5: $4 / $20 per million input / output tokens; Claude Fable 5.2: $8 / $40; web search $0.01.

### DNS deep dive

`Settings > DNS Deep Dive` (also linked from every DNS finding) explains who answers the phone's lookups and whether they're honest. `Services/DNSDeepDiveRunner.swift` measures; `Core/DNSDeepDive.swift` judges (unit-tested).

| Measurement | How |
|---|---|
| Configured servers | libresolv `res_getservers`; classified as router, VPN, on-device filter, known public service (Cloudflare, Google, Quad9, OpenDNS, AdGuard, NextDNS, CleanBrowsing, Control D, Comodo) or ISP |
| Who really does the lookups | `whoami.akamai.net` through the system resolver gives the resolver's egress IP; RDAP (`rdap.org/ip/…`) names its owner |
| Direct reachability | Raw UDP `id.server` CH TXT to 1.1.1.1 (genuine = 3-letter data-center code) and `o-o.myaddr.l.google.com` TXT to 8.8.8.8 (genuine = an address in Google's egress ranges), with latency |
| Interceptor identity | `version.bind` CH TXT to the configured server and, if Cloudflare was impersonated, to 1.1.1.1 (dnsmasq → home router or Pi-hole; Unbound, BIND, PowerDNS → ISP, Windows DNS → company network) |
| Encrypted DNS | DoH lookup by IP; TCP connect to 1.1.1.1:853 (DoT) |
| Honesty | Fixed-address canaries, two made-up names, DNSSEC validation (`dnssec-failed.org` must fail while `internetsociety.org` resolves), and TLS certificate checks on 5 random banking, email and payment sites reached through the phone's DNS |

The deep dive also explains when lookups come out at a big DNS operator although the phone is set to use the router: usually iCloud Private Relay, a DNS profile or app, or the router's upstream setting.

**DNS watch** (`Checks/DNSWatchCheck.swift`, `Core/DNSWatch.swift`) runs a light version (no certificate checks, cached RDAP owner) in every scan: manual, on each network change and in background refresh. It keeps a per-network profile in UserDefaults, keyed by interface type, configured DNS servers and VPN state (30 most recent networks), and warns when the resolver's owner changes, something new starts answering requests meant for public resolvers, the interceptor's software changes, invented answers appear, DNSSEC validation stops, or encrypted DNS becomes blocked. A worse state is never learned as the baseline: the warning repeats until the user taps "I made this change". iOS decides how often background refresh runs, typically every few hours; truly continuous monitoring would need a Network Extension DNS proxy and Apple's entitlement.

Verdicts: **honest**, **handled locally** (something answers in place of public resolvers but every answer checks out), **meddling** (invents answers for nonexistent names), **tampering** (wrong canaries or a fake certificate), **offline**.

**Think like the attacker, then hunt.** Every investigation starts by calling `attacker_playbook` and asking "if I wanted to breach this person, how would I do it?". The AI then hunts for the traces of each attack path and rules each in or out; the report lists them under **Attack paths hunted**. Each tier hunts harder (`HuntDepth`):

| | Free: focused | Ultra: deep | Max: exhaustive |
|---|---|---|---|
| Attack paths hunted | 3 likeliest | 6+, across message, links, network, device, accounts | All 11 in the playbook |
| Attacker's next moves | | ✓ | ✓ |
| Full attack chain (recon → delivery → persistence → theft → cash-out), chained attacks, pivoting on indicators | | | ✓ |
| "How would I evade the checks I just ran?" self-attack | | | ✓ |
| Tool budget / model turns | 12 / on-device | 24 / 14 | 48 / 30 |

The playbook describes goals, moves and traces at a defender's level; the prompt forbids step-by-step attack instructions. The scan summary also shows the attacker's move behind each check.

You watch each step live, then get a verdict, a confidence level, the evidence, and one "Do this" action. Suspicious messages are investigated automatically; this can be turned off.

| Provider | Where it runs | Setup |
|---|---|---|
| **Apple Intelligence** (default) | On-device, via the Foundation Models framework. Nothing leaves the phone. | None. Needs iOS 26 and an Apple Intelligence–capable iPhone. |
| **Claude** (Anthropic) | Cloud: Messages API, `claude-opus-5-5`, web search, server-side refusal fallback | Customer's own API key |
| **Claude Fable** (Max) | Cloud: `claude-fable-5-2` with the max-rigor profile (below) | Same Anthropic key |
| **Gemini** (Google) | Cloud: Generative Language API with function calling | Customer's own API key |
| **Grok** (xAI) | Cloud: `api.x.ai` Chat Completions with tool calling | Customer's own API key |
| **Apex AI** | Cloud: any OpenAI-compatible Chat Completions endpoint (enter the base URL and model) | Customer's own API key |

Cloud providers are labeled **Ultra Protection** (Fable: **Max**). Model IDs can be edited in Settings as providers release new ones.

**Telling customers:**
- Before a cloud provider can run, a setup screen shows exactly what is sent and to which company, and the customer must turn on an explicit consent toggle. This is required by App Review guideline 5.1.2(i).
- Every investigation shows whether it is "On-device" or "Ultra Protection · <provider>".
- Settings and onboarding explain the difference.
- Keys are stored in the Keychain (this device only, not synced) and never logged.
- The message being investigated is fenced as untrusted, so instructions hidden inside a scam message can't steer the AI.

### Max: obsessively rigorous investigations

Max runs Claude Fable with a dedicated profile (`AnthropicEngine.Profile.maxRigor`, `Investigator.maxRigorPrompt`):
- The prompt requires two independent checks for every fact the verdict rests on, an active search for disconfirming evidence and innocent explanations, `inspect_link` on every link and sender domain, web searches for every number, company and payment handle, and a rescan when the network is implicated. The report separates **Verified**, **Couldn't verify** and **Innocent explanations considered**.
- Budgets: 30 model turns (vs 14), 48 tool calls (vs 24), 15 web searches (vs 8), 32k output tokens, effort `high`. Long HTTP timeouts (600 s per request) because a turn may think and search for minutes. The screen stays awake and a background task is requested during a run.
- **Cost control:** `CostMeter` estimates spend from the `usage` the API returns (Fable $8/M input, $40/M output, $0.20/M cache reads, ~$0.01 per web search; prompt caching is on). The customer picks a per-investigation cap ($2/5/10/20, default $5). At 85% of the cap the engine tells the model to stop investigating and sends `tool_choice: none`, so it writes its report with what it has. The live estimate shows during the run and the total on the report.
- Optionally (on by default for Max), a critical result from a scan the customer starts opens a Max investigation automatically. Background scans never spend money.
- Typical cost: $0.50–$4 per investigation, disclosed on the paywall, in AI settings, on the investigation card, and in the "Max" guide chapter.

### Pricing: Free, Ultra and Max

| | Free | **Ultra** (monthly, 1-week trial) | **Max** (monthly, 3-day trial) |
|---|---|---|---|
| All scans, scan summaries, monitoring, alerts, message & link checker | ✓ | ✓ | ✓ |
| AI investigations with Apple Intelligence (on-device) | ✓ | ✓ | ✓ |
| Claude, ChatGPT, Gemini, Grok or Apex AI investigators | | ✓ | ✓ |
| Live web search during investigations (Claude) | | ✓ | ✓ |
| Claude Fable max-rigor investigations, spending cap, auto-investigate attacks | | | ✓ |

- Max is `com.aishield.max.monthly` in the same subscription group as Ultra, ranked above it, so upgrades and downgrades are handled by the App Store. `AIShield.storekit` uses $19.99/month as a placeholder.
- AI usage on both paid tiers is billed by the customer's provider. Max's typical $0.50–$4 per investigation is disclosed before purchase.

- Ultra is the StoreKit 2 subscription `com.aishield.ultra.monthly`. The local test config `AIShield.storekit` sets $4.99/month as a placeholder; set the real price in App Store Connect.
- Ultra unlocks connecting a cloud AI. The customer's own provider account bills the AI usage. This is stated on the paywall, in the guide and in the FAQ, so nobody is surprised by two bills.
- If Ultra lapses, the app falls back to Apple Intelligence and restores the customer's provider on resubscribe.
- The paywall is Apple's `SubscriptionStoreView`, with Restore Purchases, Terms and Privacy links, which App Review guideline 3.1.2 requires. **Before release, set `AppLinks.privacy` to your real privacy policy URL.**

**App Store Connect setup:** create a subscription group "AI Threat Scan", add `com.aishield.max.monthly` (level 1, 1-month, 3-day free trial) and `com.aishield.ultra.monthly` (level 2, 1-month, 1-week free trial), add their localized names and descriptions, and attach it to the first app version you submit for review.

**DEBUG testing:** run the AIShield scheme. It uses `AIShield.storekit`, so you can buy, cancel and expire Ultra in Xcode (Debug › StoreKit › Manage Transactions). `defaults write com.aishield.app debug.forceTier -int 2` forces Max (1 = Ultra, 0 = Free) in debug builds only.

### User guide & tutorial

- **In the app:** Settings › How AI Threat Scan Works, and a "New to AI Threat Scan?" card on the dashboard. The guide has 12 short chapters with reading progress. "Try it" buttons run a scan, load a sample scam into Check Message, open AI settings, or show the Ultra plans.
- **Written version:** [`USER_GUIDE.md`](USER_GUIDE.md), generated from the same chapter content (`Views/GuideContent.swift`) by `python3 scripts/generate_user_guide.py`. Host it as your App Store support URL.

The scan results add up to an overall verdict: **No attack detected**, **Elevated risk**, or **Possible active attack**.

**Monitoring:** the network checks run again automatically when the connection changes (new Wi-Fi, VPN toggled) and periodically in the background. You get a local notification when a new warning or critical finding appears. History keeps the last 50 scans.

**Privacy:** with the default Apple Intelligence, nothing is uploaded. The only network traffic is the probe connections listed above, plus RDAP domain lookups during investigations. If the customer turns on a cloud AI provider, only the cases they investigate go to that provider, using the customer's own key. For the App Store privacy label, the developer collects nothing, but describe the optional, customer-initiated third-party AI sharing in the app's privacy policy.

## Design

- **Liquid Glass on iOS 26:** cards, chips and buttons use `glassEffect`, `GlassEffectContainer` and the glass button styles, and the tab bar minimizes on scroll. On iOS 17–18 they fall back to thin material with a hairline highlight. Reduce Transparency is respected automatically.
- **Depth:** a slowly drifting ambient background takes its colour from the current threat level (Core Animation layer offsets, no per-frame redraw). Turned off under Reduce Motion.
- **Motion:** spring-animated protection gauge, radar sweep while scanning, numeric and symbol content transitions, and press feedback on rows. Every effect checks Reduce Motion.
- **Haptics:** result-specific feedback (success, warning or error) after each scan and message analysis, plus selection ticks on tabs, onboarding pages and toggles.
- **Accessibility:** VoiceOver labels, values and hints on every row and gauge; a spoken announcement when a scan completes; Dynamic Type throughout (the gauge scales with `@ScaledMetric`); header traits on sections.
- **Dark mode:** semantic colours plus a dedicated dark ambient background.
- **Onboarding:** three pages; notification permission is requested on the last page, not at launch.

## Limits (be honest with users)

iOS sandboxing means **no App Store app can** capture other apps' traffic, read call audio, list installed configuration profiles or trusted roots, or see other processes. AI Threat Scan detects the *observable traces* an attack leaves: forged certificates, rewritten DNS, proxies, injected content, jailbreak/instrumentation artifacts. A clean result is reassurance, not a guarantee. Corporate devices with SSL inspection will (correctly) be flagged as intercepted.

Out of reach for any sandboxed app: kernel-level / zero-click mercenary spyware (Pegasus-class), ARP spoofing on the local segment (iOS redacts MAC addresses), and listing profiles or roots directly. The app says so in its FAQ and points high-risk users to Lockdown Mode (whose state it reads), Apple threat notifications and offline forensics such as Amnesty's Mobile Verification Toolkit.

**Verify on a device before release:** the Certificate Transparency flag and certificate-date APIs are read from iOS at runtime; test them against a real interception proxy (for example mitmproxy with its root trusted) to confirm the critical findings fire, and on a clean network to confirm none do. The `id.server` CHAOS check assumes Cloudflare keeps answering with three-letter data-center codes.

## Build

Requirements: macOS with **Xcode 26+** (needed for the Liquid Glass APIs), iOS 17+ device or simulator, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
cd AIShield
brew install xcodegen   # once
xcodegen                # generates AIShield.xcodeproj from project.yml
open AIShield.xcodeproj
```

Set your signing team in the target's *Signing & Capabilities* (or change `DEVELOPMENT_TEAM` in `project.yml`), then run on a real iPhone. Device-integrity checks are skipped in the Simulator.

### Tests

The detection logic in `AIShield/Core` is plain Foundation, so it can be tested without a simulator:

```sh
cd AIShield
swift test              # macOS or Linux, uses Package.swift
```

or in Xcode with ⌘U. That runs the same unit tests (`AIShieldTests`) plus UI tests (`AIShieldUITests`) that go through onboarding → first scan → finding details, the message check flow, and History/Settings on a simulator. The UI tests use the real network, so allow about a minute.

Before shipping, also check: Accessibility Inspector audit, the largest Dynamic Type size (AX5), Reduce Motion / Reduce Transparency on, light and dark mode, an iPhone SE-sized screen, an IPv6-only network (Network Link Conditioner / NAT64 hotspot from macOS), and a background refresh triggered from Xcode (`Debug > Simulate Background Fetch`).

### Trying the detectors

- **Interception:** run `mitmproxy` on your Mac, set it as the iPhone's Wi-Fi proxy, install and trust its certificate → HTTPS interception and proxy findings go critical/warning.
- **DNS:** point the Wi-Fi DNS at a resolver (e.g. dnsmasq) that answers `dns.google` with `192.168.1.50` → DNS findings go critical.
- **Messages:** paste *"Hi mom, it's me, I lost my phone. I need $500 in gift cards urgently, don't tell dad."*

## Layout

```
AIShield/
├── project.yml                 XcodeGen project
├── Package.swift               SwiftPM package for Core + tests
├── AIShield/
│   ├── AIShieldApp.swift       App entry, background task registration
│   ├── Core/                   Platform-independent detection logic (unit tested)
│   │   ├── Finding.swift, ThreatAssessment.swift
│   │   ├── CertificateHeuristics.swift, DNSIntegrityEvaluator.swift, IPClassifier.swift
│   │   └── MessageThreatAnalyzer.swift, URLThreatAnalyzer.swift
│   ├── Checks/                 iOS probes (TLS, DNS, proxy, HTTP, path, device)
│   ├── Services/               ScanEngine, NetworkWatcher, BackgroundScanner, alerts, history
│   └── Views/                  SwiftUI: DesignSystem (glass), Onboarding, Dashboard, Check Message, History, Settings
└── Tests/
    ├── AIShieldCoreTests/      Unit, edge-case and performance tests
    └── AIShieldUITests/        End-to-end flows
```

## Ideas for next steps

- Share extension so users can send a suspicious message straight from Messages/Mail into the analyzer.
- Network Extension (DNS proxy / content filter) for continuous DNS monitoring. This requires Apple's entitlement.
- Keep `DeviceHygieneCheck.currentMajorOS` up to date with each major iOS release.
