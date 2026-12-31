# BR-001: ExpressVPN reported as "DNS hijacking"

| | |
|---|---|
| **Status** | Root cause confirmed on device. Fix needs on-device verification |
| **Severity** | High: a false alarm in a security app teaches users to ignore real alarms |
| **Component** | Network scan → DNS integrity (`network.dns.transit`) |
| **Introduced in** | 3658763 "Harden scans…" (new DNS-interception-in-transit check) |
| **Reported** | 2026-12-07, first device install (Xcode 26.1 build, team UDM4W27W9V) |

## Summary

With ExpressVPN connected, a scan reported a problem under **DNS hijacking**. The user was not under attack: the VPN caused it.

## Environment

- iPhone, AI Shield debug build installed from Xcode 26.1
- ExpressVPN connected
- Exact iOS version, network (Wi-Fi or cellular) and finding title: **to be filled in from the device**

## Steps to reproduce

1. Connect ExpressVPN.
2. Open AI Shield and tap **Scan Now**.
3. Open **What we checked** on the scan summary card.

**Expected:** no warning, or a clear note that the VPN explains the result.
**Actual:** "DNS hijacking" shows a problem, and the overall result is no longer green.

## Root cause

The DNS check sends a raw UDP query (`id.server`, CHAOS class) straight to Cloudflare's resolver at 1.1.1.1 and 1.0.0.1. It expects a three-letter data-center code back. If anything else answers, it reports **"DNS requests are being intercepted"** (warning).

ExpressVPN, like NordVPN, Mullvad, Proton VPN and others, deliberately captures every DNS packet inside the tunnel and answers it from its own resolver, so lookups can't leak to the local network. The query addressed to 1.1.1.1 is therefore answered by ExpressVPN's server. From inside the phone this is byte-for-byte the same as a hostile network intercepting DNS, so the check cannot tell them apart on its own.

Other DNS checks a VPN can trip:
- "A site is blocked by this network's DNS": VPN ad, tracker or threat blocking.
- "Resolver invents answers for nonexistent domains": some VPN resolvers do this.

None of the critical DNS checks (rewritten canary addresses, public sites resolving to private addresses) should be affected. A VPN must never do those.

**Confirmed on device (2026-12-07):** with ExpressVPN turned off, a rescan on the same Wi-Fi no longer showed the DNS warning. The VPN, not the network, caused it, and the Wi-Fi itself is clean.

*Most likely trigger:* `network.dns.transit`. Confirm by reading the finding title on the device. If it was a **critical** DNS finding instead, this analysis is incomplete and the report must be reopened.

## Fix

- **Ask the user.** If a scan contains a finding a VPN can explain, the Scan tab shows **"Is this VPN yours?"** (when a VPN tunnel is detected) or **"Are you using a VPN?"** (when none is detected). The answers are *Yes* / *No* / *Not sure*.
- **Yes:** the VPN-explainable findings become informational ("Expected with your VPN: …") and the scan can be green again.
- **No:** the VPN itself becomes a warning ("A VPN you don't recognize is on"), with steps to remove it. Rogue VPN profiles are a real attack.
- **Not sure:** severities are unchanged, and the user is told how to check which VPN is on.
- **Remembered per VPN, not globally.** A "Yes" or "No" is stored only when a tunnel was actually seen. It is applied automatically to later foreground and background scans only while a tunnel is detected. With the VPN off, the same DNS behavior has no innocent explanation and is reported normally. It can be changed in **Settings › VPN**.
- **Never excused:** forged or unlogged certificates, connection relays, rewritten canaries and private-address answers stay critical whatever the user says.
- **Wording:** the DNS finding and the scan summary's "Could be harmless" box now name VPNs as a likely innocent cause.
- **AI investigator:** the investigator is told the user's answer.

Code: `Core/VPNContext.swift`, `Views/VPNQuestionCard.swift`, `VPNTrust` in `Services/AlertService.swift`, `ScanEngine.answerVPNQuestion`, `HistoryStore.replace`. Tests: `VPNContextTests` (8 tests, passing). These cover the ExpressVPN case, the guarantee that real attacks are never excused, unknown VPNs, and decoding old history files.

## Verification still needed (on device)

1. With ExpressVPN on, scan. The question card should appear. Tap **Yes, it's mine**: the result should turn green, and DNS should read "Expected with your VPN".
2. Scan again with ExpressVPN still on. There should be no question and no warning.
3. Turn ExpressVPN off and scan. There should be no VPN-related changes. If you're on a normal network, DNS should pass.
4. In Settings › VPN, choose **I don't know it** and scan with the VPN on. "A VPN you don't recognize is on" should appear as a warning.
5. Check background scans no longer send alert notifications for the VPN's DNS behavior.
6. Optional: repeat with NordVPN or Mullvad.

## Follow-ups

- **Tunnel detection (found on device 2026-12-07, fixed):** with ExpressVPN on, the card read "Are you using a VPN?", so `ProxyVPNCheck` did not see the tunnel in the proxy configuration (`__SCOPED__`). The answer therefore couldn't be remembered. The fix adds a second signal, `Core/VPNInterfaceDetector.swift`: up `utun`/`tun`/`tap`/`wg` interfaces holding a routable address, read via `getifaddrs()`. iOS's own utun interfaces carry only fe80:: link-local addresses. `ipsec` is excluded because Wi-Fi Calling uses it. **Verify:** with ExpressVPN on, the card should now read "Is this VPN yours?", and "VPN tunnel is active" should appear in the findings.
- **Field test:** collect the raw `id.server` reply seen through ExpressVPN for the README.

## Addendum (2026-12-07): warning with the VPN off

The user later saw "DNS requests are being intercepted" with ExpressVPN **off**. Possible causes: a stale result (no rescan), or the home router or ISP answering DNS itself, which many do on purpose (parental controls, filtering, the provider's DNS). The direct-to-Cloudflare test can't distinguish an honest local resolver from a hostile one. Only the honesty of the answers can.

**Change:** if every other DNS check passes (canaries correct, no private addresses, no invented or blocked names), the interception finding is now informational: "This network answers DNS itself". It stays a warning only when another DNS check also fails. A resolver that lies about specific sites is still caught by the HTTPS checks, because a redirected site can't present a valid certificate. Tests: `testHonestInterceptionIsInformational`, `testInterceptionWithTamperingStaysAWarning`.

**To capture on device:** the text in quotes in the finding (the server's reply), and whether the phone was on Wi-Fi or cellular.



## Addendum: device probe of interfaces (iOS 26, ExpressVPN on)

- `__SCOPED__` from `CFNetworkCopySystemProxySettings` **does exist on iOS** and listed `[en0, utun18]` while ExpressVPN was connected, so the original proxy-settings signal works on phones.
- iOS keeps ~46 `utun` interfaces. Most carry only `fe80::` link-local addresses, but **utun0 and utun4 carry 192.0.0.6 and `fd74:6572:6d6e:7573::/64`** (an always-on system tunnel). The interface detector treated those as routable, so it would report a VPN even with none, and a remembered "Yes, it's mine" would then have excused DNS findings on VPN-less networks.
- Fix: `VPNInterfaceDetector.isRoutable` now excludes 192.0.0.0/24 (IETF special-purpose; iOS also uses 192.0.0.2 for 464XLAT on `pdp_ip0`) and the `fd74:6572:6d6e:7573::/64` prefix. Other ULAs (WireGuard) and 10/8, 100.64/10, 172.16/12 still count. Regression test uses the probe's exact records.
- Pending: a VPN-off capture, to confirm utun18 is the only difference and to record utun18's own address.

## Addendum: remembered answers expire (7 days)

A remembered "it's my VPN" answer used to be permanent. That is wrong in both directions: a
VPN the user uninstalled keeps excusing DNS warnings on a network that is now intercepting,
and a phone passed to someone else keeps an answer they never gave. The answer is now stamped
when it is given (`vpnAnsweredAt`) and only used while it is younger than
`VPNAnswerFreshness.maxAge` (7 days).

- **Scans:** `VPNTrust.stored` returns a fresh answer only, so `VPNTrust.applyRemembered` stops
  excusing `network.dns.transit` / `.blocked` / `.nxdomain` once it ages out. The next scan
  reports them as warnings again and the question card returns.
- **Answers without a timestamp** (upgraded installs, or a value typed into Settings before this
  change) count as stale, so they are confirmed once rather than trusted indefinitely.
- **Reset:** Settings > VPN > "Ask me about the VPN again" clears the answer and immediately
  rescans, so the findings are judged from scratch instead of re-labelling an old report.
- **Never weakened:** forged certificates, rewritten canaries and public sites resolving to
  private addresses are still reported regardless of the answer or its age.
- Tests: `VPNAnswerFreshnessTests` (fresh, exactly 7 days, missing timestamp, future timestamp,
  stale answer no longer excuses findings).
