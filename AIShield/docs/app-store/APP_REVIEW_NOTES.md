# App Review notes

Paste the "Notes" section into App Store Connect → App Review Information → Notes.

## Notes (paste this)

AI Threat Scan checks the iPhone and its current network for attacks (forged HTTPS certificates, DNS tampering, captive portals and rogue VPN or configuration profiles) and checks pasted messages for scams. It needs no account or sign-in.

How to try it:
1. On first launch, read the tutorial and accept the terms and limitations.
2. Tap Scan Now. A summary appears in about 10 seconds. On a normal network it reports "No attack detected".
3. Check Message tab: paste "Your Apple ID is locked. Verify now at https://apple-giftcard-verify.top/redeem". Tap Analyze. It is flagged as a likely scam.
4. Settings → What Each Plan Tests explains every check and which plan includes it.

Subscriptions (Ultra and Max, one group, monthly, with free trials) unlock extra checks: a full banking-site certificate sweep, DNS Deep Dive, a password breach check, watched sites and a full audit. They also let the user add their own API key for cloud AI investigations. The free plan is fully functional with on-device Apple Intelligence.

If the paywall shows Apple's "Subscription Unavailable" screen, the products aren't live in that storefront or sandbox yet. The sheet still has a Close button, and the rest of the app works on the free plan. The two subscriptions are submitted with this version.

Cloud AI (guideline 5.1.2): no personal data goes to a third-party AI unless the user adds their own API key for that provider and accepts a per-provider consent screen that names the provider and what will be sent. Requests go directly from the device to the provider under the user's own account. We operate no servers. Reviewers don't need an API key: the app works fully without one.

VPN (answering App Review's automated VPN question): AI Threat Scan has no VPN functionality. It does not use the NetworkExtension framework, has no VPN or network-extension entitlement, creates no VPN tunnel or profile, and does not route, filter, inspect or modify any traffic. As one of its security checks, it only detects whether a VPN from another app is already active, by reading the device's network interface list (getifaddrs) and the system proxy settings. When it finds one, it asks the user whether that VPN is theirs, so a rogue VPN or configuration profile can be flagged. No user information is collected through this check. Its result stays on the device, and nothing is sent to us or to any third party.

Permissions:
- Local Network: requested only when the user starts a DNS Deep Dive, to ask the Wi-Fi router which DNS software it runs.
- Notifications: to alert the user when a background scan finds a problem.
- Background App Refresh (com.aishield.app.refresh): periodic scans whose results stay on the device.

The app sends test DNS queries and opens TLS connections (without loading pages) to public DNS services and well-known banking sites, in order to compare their answers and certificates. No user data is included.

## Checklist before submitting

- [x] Privacy policy and support pages published at https://mvalasek77-droid.github.io/BrowserOS/ai-threat-scan/ (docs/ai-threat-scan on master); `AppLinks.privacy` and `AppLinks.support` point there.
- [x] Date and contact filled in on the published policy.
- [ ] Decide on the terms link. `AppLinks.terms` points to Apple's standard EULA, which is fine unless you publish your own.
- [ ] Paid Apps agreement, tax and banking set up.
- [ ] Subscription group with `com.aishield.ultra.monthly` ($4.99, 1-week trial) and `com.aishield.max.monthly` ($19.99, 3-day trial). Each needs a display name, description and review screenshot (the paywall).
- [ ] Submit the subscriptions with the first app version. Reviewers can't buy subscriptions that weren't submitted with it.
- [ ] Remove the DEBUG probe logging (VPNProbeLog.swift), and set `debug.forceTier` and `-UITestPlan` to DEBUG only. They already are; check the Release build.
- [ ] Age rating questionnaire: no objectionable content. Expect 4+.

## App Privacy answers (App Store Connect → App Privacy)

**Recommended:** "Data Not Collected". The developer receives nothing. Apple counts data as collected when it's sent off the device and kept by you or your partners. Here, the cloud AI requests go to a provider the user signs up with directly, under the user's own key, so those providers aren't your partners.

**Conservative alternative,** if you'd rather declare the AI requests: User Content → Other User Content. Not linked to the user, not used for tracking, purpose App Functionality.

Tracking: **No.** There is no IDFA, no third-party SDKs and no analytics.
