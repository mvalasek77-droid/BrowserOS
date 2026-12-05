# AI Shield (iOS)

An iPhone app that checks whether **your phone or the network it's on** shows signs of an attack, including the AI-assisted kind: automated man-in-the-middle kits, DNS spoofing used to serve AI-generated clone sites, malicious profiles, spyware tooling, and AI-written or voice-clone scam messages.

## What it detects

| Check | How it works | Signals |
|---|---|---|
| **HTTPS interception** | Opens fresh TLS connections to Google, Apple, Microsoft and GitHub and reads the certificate chain iOS actually received. | Chain issued by mitmproxy / Charles / Burp / SSL-inspection appliances → **critical**. Certificate rejected → **critical**. Trusted but unexpected CA (custom root installed) → warning. |
| **DNS hijacking** | Resolves names through the network's resolver and compares them with fixed anycast addresses (`one.one.one.one`, `dns.google`) and with DNS-over-HTTPS addressed by IP. | Canary resolves to the wrong IP → **critical**. Public site resolves to a private/LAN IP → **critical**. Made-up domains get answered (NXDOMAIN rewriting) or sites blocked → warning. |
| **Traffic redirection** | Reads the system proxy configuration. | Global HTTP proxy or PAC script → warning. VPN tunnel active → info. |
| **Content injection** | Fetches Apple's fixed plain-HTTP test page. | Page rewritten with scripts/iframes → **critical**. Otherwise changed → warning (usually a Wi-Fi sign-in page). |
| **Device compromise** | Jailbreak files, a sandbox-escape write test, hooking libraries loaded into the app (Frida, Substrate, ElleKit…), a Frida server on port 27042, an attached debugger. | Any → **critical**. |
| **Device protection** | Passcode/biometrics, iOS version, guided check of profiles & root certificates. | No passcode → **critical**. Outdated iOS → warning. |
| **Scam message check** | Paste a text, email, DM or call transcript. Scored on-device for pressure, impersonation, payment/code requests, secrecy, voice-clone "family emergency" scripts, deepfake meeting lures, remote-access requests, and deceptive links (look-alike domains, punycode, `@` tricks, raw IPs, shorteners). | Score 0–100 with an explanation for each red flag and what to do next. |

### AI Investigator

When a message or scan looks suspicious, an AI investigator takes over and **decides for itself what to check**. Its tools all run on the phone:

| Tool | What it does |
|---|---|
| `inspect_link` | Phishing heuristics, domain age from RDAP (new domains are a strong signal), DNS compared with encrypted DNS, and the site's HTTPS certificate issuer. It never opens the link's page, because that could tell a scammer the link was clicked. |
| `run_security_scan` | Re-runs the network and/or device detectors. |
| `analyze_text` | The on-device scam rule engine. |
| `get_scan_history` | Recent scans, to tell whether a problem is new or recurring. |
| Web search (Claude only) | Looks up scam reports, phone numbers, companies and domains. |

You watch each step live, then get a verdict, a confidence level, the evidence, and one "Do this" action. Suspicious messages are investigated automatically; this can be turned off.

| Provider | Where it runs | Setup |
|---|---|---|
| **Apple Intelligence** (default) | On-device, via the Foundation Models framework. Nothing leaves the phone. | None. Needs iOS 26 and an Apple Intelligence–capable iPhone. |
| **Claude** (Anthropic) | Cloud: Messages API, `claude-opus-5-5`, web search, server-side refusal fallback | Customer's own API key |
| **Gemini** (Google) | Cloud: Generative Language API with function calling | Customer's own API key |
| **Grok** (xAI) | Cloud: `api.x.ai` Chat Completions with tool calling | Customer's own API key |
| **Apex AI** | Cloud: any OpenAI-compatible Chat Completions endpoint (enter the base URL and model) | Customer's own API key |

Cloud providers are labeled **Ultra Protection**. Model IDs can be edited in Settings as providers release new ones.

**Telling customers:**
- Before a cloud provider can run, a setup screen shows exactly what is sent and to which company, and the customer must turn on an explicit consent toggle. This is required by App Review guideline 5.1.2(i).
- Every investigation shows whether it is "On-device" or "Ultra Protection · <provider>".
- Settings and onboarding explain the difference.
- Keys are stored in the Keychain (this device only, not synced) and never logged.
- The message being investigated is fenced as untrusted, so instructions hidden inside a scam message can't steer the AI.

### Pricing: Free and Ultra

| | Free | **Ultra** (auto-renewing monthly, 1-week free trial) |
|---|---|---|
| All scans, monitoring, alerts, message & link checker | ✓ | ✓ |
| AI investigations with Apple Intelligence (on-device) | ✓ | ✓ |
| Claude, Gemini, Grok or Apex AI investigators | | ✓ |
| Live web search during investigations (Claude) | | ✓ |

- Ultra is the StoreKit 2 subscription `com.aishield.ultra.monthly`. The local test config `AIShield.storekit` sets $4.99/month as a placeholder; set the real price in App Store Connect.
- Ultra unlocks connecting a cloud AI. The customer's own provider account bills the AI usage. This is stated on the paywall, in the guide and in the FAQ, so nobody is surprised by two bills.
- If Ultra lapses, the app falls back to Apple Intelligence and restores the customer's provider on resubscribe.
- The paywall is Apple's `SubscriptionStoreView`, with Restore Purchases, Terms and Privacy links, which App Review guideline 3.1.2 requires. **Before release, set `AppLinks.privacy` to your real privacy policy URL.**

**App Store Connect setup:** create a subscription group "AI Shield Ultra", add an auto-renewable subscription with product ID `com.aishield.ultra.monthly`, a 1-month duration and a 1-week free introductory offer, add its localized name and description, and attach it to the first app version you submit for review.

**DEBUG testing:** run the AIShield scheme. It uses `AIShield.storekit`, so you can buy, cancel and expire Ultra in Xcode (Debug › StoreKit › Manage Transactions). `defaults write com.aishield.app debug.forceUltra -bool YES` also forces Ultra on in debug builds only.

### User guide & tutorial

- **In the app:** Settings › How AI Shield Works, and a "New to AI Shield?" card on the dashboard. The guide has 11 short chapters with reading progress. "Try it" buttons run a scan, load a sample scam into Check Message, open AI settings, or show the Ultra plans.
- **Written version:** [`USER_GUIDE.md`](USER_GUIDE.md), generated from the same chapter content (`Views/GuideContent.swift`). Host it as your App Store support URL.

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

iOS sandboxing means **no App Store app can** capture other apps' traffic, read call audio, list installed configuration profiles or trusted roots, or see other processes. AI Shield detects the *observable traces* an attack leaves: forged certificates, rewritten DNS, proxies, injected content, jailbreak/instrumentation artifacts. A clean result is reassurance, not a guarantee. Corporate devices with SSL inspection will (correctly) be flagged as intercepted.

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
