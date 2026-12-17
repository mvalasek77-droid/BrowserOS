# TR-001: HTTPS interception with mitmproxy, real iPhone (iOS 26)

**Date:** 2026-12-07 · **Build:** 589fa8a (4520f60) · **Network:** home Wi-Fi, VPN off · **Proxy:** mitmdump 12.3.1 on the Mac, Wi-Fi proxy 192.168.0.16:8080 · **Plan:** Free (6 sampled banking sites per scan)

Results were read from `Application Support/scan-history.json` on the device, not from the screen.

| Time (UTC) | Scenario | Level | Critical | Warning | Findings |
|---|---|---|---|---|---|
| 04:27:47 | (a) Proxy on, mitmproxy root **not** trusted | 2 underAttack | 5 | 5 | 21 |
| 04:52:21 | (b) mitmproxy root **fully trusted** | 2 underAttack | 4 | 10 | 25 |
| 04:59:25 | (c) Cleaned up: profile removed, proxy off | 0 secure | 0 | 0 | 3 info |

## Detected

- **(a):** "Fake certificate presented" for apple, chase, coinbase, google and microsoft, all confirmed twice. The proxy itself was also flagged: "All web traffic goes through a proxy … 192.168.0.16:8080".
- **(b):** with iOS accepting the forged certificates, the app still caught them by issuer: "HTTPS traffic is being decrypted … issued by "mitmproxy", an interception proxy". Confirmed for coinbase, google and microsoft. The proxy warning stayed.
- **(c):** clean. No proxy and no certificate findings, so the cleanup was confirmed.

## Bugs found and fixed

1. **Confirmation re-test used a new random sample (233463d).** Every randomly sampled site (amazon, github, venmo, paypal, chase, instagram, icloud and more) was downgraded to "Possible … not on an immediate re-test", although it was intercepted on every connection. It had never been re-tested. The confirmation pass now re-tests exactly the flagged sites.
2. **www.apple.com read "iOS rejected" while the root was trusted.** That's true, not a detection error: iOS refuses user-installed roots for some Apple sites. The finding now names the issuer and says this (CertificateHeuristics.rejectedIssuerNote).
3. **Doubled period after iOS's error text (2322ca0).**

## Verified on the fixed build (5ce1598)

Scenario (b) was rerun with the same proxy, phone and trust state: level 2, 10 critical, 1 warning (the proxy), 22 findings, **0 "Possible:" titles**.

| Site | Finding | Result |
|---|---|---|
| www.apple.com | Fake certificate presented (names "mitmproxy" and explains iOS's refusal) | Confirmed, critical |
| github.com, login.yahoo.com, outlook.live.com, signal.org, www.chase.com, www.google.com, www.instagram.com, www.microsoft.com, www.wellsfargo.com | HTTPS traffic is being decrypted | Confirmed, critical |

The randomly sampled sites, including chase, wellsfargo, yahoo and outlook, are now confirmed as critical. The old build labelled sites like these a "passing glitch".

Cleanup after the rerun: level 0, 0 critical, 0 warning (2026-12-07T05:47:01Z, read from the device). Proxy off, profile and trusted root removed; on the Mac, mitmdump stopped and the flows file and ~/.mitmproxy deleted. Interception testing complete.

## Reading results off the phone

`devicectl` can't copy a single file from the app container (sandbox EPERM), and copying all of `Library` aborts on the SplashBoard screenshot cache. Terminate the app, then copy `Library/Application Support` only. It contains `scan-history.json`.
