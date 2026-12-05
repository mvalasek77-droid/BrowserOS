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

The scan results add up to an overall verdict: **No attack detected**, **Elevated risk**, or **Possible active attack**.

**Monitoring:** the network checks run again automatically when the connection changes (new Wi-Fi, VPN toggled) and periodically in the background. You get a local notification when a new warning or critical finding appears. History keeps the last 50 scans.

**Privacy:** nothing is uploaded. The only network traffic is the probe connections listed above. Scanned messages never leave the device.

## Limits (be honest with users)

iOS sandboxing means **no App Store app can** capture other apps' traffic, read call audio, list installed configuration profiles or trusted roots, or see other processes. AI Shield detects the *observable traces* an attack leaves: forged certificates, rewritten DNS, proxies, injected content, jailbreak/instrumentation artifacts. A clean result is reassurance, not a guarantee. Corporate devices with SSL inspection will (correctly) be flagged as intercepted.

## Build

Requirements: macOS with Xcode 16+, iOS 17+ device or simulator, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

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

or in Xcode with ⌘U (the `AIShieldTests` target runs the same tests).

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
│   └── Views/                  SwiftUI: Dashboard, Check Message, History, Settings
└── Tests/AIShieldCoreTests/
```

## Ideas for next steps

- Share extension so users can send a suspicious message straight from Messages/Mail into the analyzer.
- Optional cloud LLM second opinion for messages (opt-in, with clear disclosure).
- Network Extension (DNS proxy / content filter) for continuous DNS monitoring. This requires Apple's entitlement.
- Keep `DeviceHygieneCheck.currentMajorOS` up to date with each major iOS release.
