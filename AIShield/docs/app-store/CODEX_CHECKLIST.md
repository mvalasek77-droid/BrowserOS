# AI Threat Scan: finish testing and submit (checklist for Codex)

**Branch:** `claude/intelligent-sagan-e9xt98` · **Bundle ID:** `com.aishield.app` · **Last uploaded build:** 1.0.0 (4) · **Expected tests on this branch:** 145 unit (125 Core + 20 App), 7 UI

Work top to bottom and tick each box. Report each section's result before starting the next. Who does each step is in brackets: **[Codex]** on the Mac, **[User]** on the phone or in App Store Connect.

## Ground rules

- **Never handle API keys.** The user enters keys on the phone only. Don't ask for them in chat, put them in files or log them.
- **Fix the app, never loosen a test.** Don't edit tests to make them pass. If a test is wrong, report it with evidence first.
- **Test a Release build on the phone before every upload.** Debug-only testing missed the build 2 crash (`docs/bug-reports/BR-002`).
- **Don't use `async let`** anywhere in the app. Use `Started { }` (Services/Started.swift).
- **StoreKit facts already settled:**
  - Local test products (AIShield.storekit) load only when the app is started with Xcode's **Run (⌘R)**. They work on the phone, not just in the Simulator.
  - `xcodebuild test`, devicectl and test plans never load them.
  - After ⌘R, don't run anything that reinstalls or ends the app (tests, devicectl install). That replaces the configured app.
  - XcodeGen adds `../../` to the StoreKit path. `project.yml` says `../AIShield.storekit` on purpose. Don't "fix" it.
- **Build numbers aren't scarce.** Bump `CURRENT_PROJECT_VERSION` in `project.yml` for every upload.
- Push only to this branch. Don't force-push. If a push is rejected, fetch and merge, then push.

---

## 1. Why the app said "Subscription Unavailable" — complete

**2026-12-13 · TestFlight 1.0.0 (3), iPhone 17 Pro Max.** The phone was signed out of the Sandbox Apple Account, and both subscriptions had a monthly price only in the United States. After adding prices for the other 174 territories and signing in, the tester confirmed that Settings → AI Investigator → Claude showed both plans with prices. The two changes were verified together.

- [x] **[User] Paid Apps agreement is Active.** The bank account and all three tax forms also showed Active.
- [x] **[User] Both subscriptions show “Prepare for Submission.”** Neither page flagged missing metadata. Apple's blue notice says the first subscriptions must accompany a new app version. Attach both to the version in section 5.
  - [x] English (U.S.) group display name is “AI Threat Scan Plans.”
  - [x] Ultra and Max have English (U.S.) display names and descriptions.
  - [x] Verified every saved monthly price against Apple's preview for all 175 territories. [Ultra](https://appstoreconnect.apple.com/apps/6845330231/distribution/subscriptions/6845330551/pricing) is US$4.99 / CA$6.99 with one week free. [Max](https://appstoreconnect.apple.com/apps/6845330231/distribution/subscriptions/6845330202/pricing) is US$19.99 / CA$24.99 with three days free. Both trials still cover 175 regions.
  - [x] The approved review screenshot renders on each subscription. Neither page displayed a separate “Complete” label.
  - [x] Both optional review notes were already populated with “AI Shield subscription.” No changes were made to the notes.
  - [x] Availability includes all countries and regions.
- [x] **[Codex] Product IDs match exactly.** Verified `com.aishield.ultra.monthly` and `com.aishield.max.monthly` in App Store Connect, `SubscriptionManager.ProductID`, `AIShield.storekit`, and the build 3 executable.
- [x] **[Codex] Bundle ID matches.** Verified `com.aishield.app` in App Store Connect, the archive and the exported app.
- [x] **[User] Sandbox Apple Account signed in** on the test iPhone.
- [x] **[User] TestFlight paywall retested.** Both plans displayed prices. Purchase testing remains in section 3.
- [x] **[Codex] Reported both issues and the successful retest.**

## 2. Build 4: regression and upload — complete

**2026-12-14 · iPhone 17 Pro Max, iOS 27.3 · 1.0.0 (4)**

Tested `401e088` with the local StoreKit project reference. Both Debug runs passed all **125 Core, 14 App and 6 UI tests** with no failures or skips. The clean-run paywall screenshot showed one Close button, a $24.99/month renewal price and Restore Subscription. No purchase was made.

The first run reused the app's data container. Its Documents and Library folders predated the tests, even though `devicectl device info apps` returned an empty list before and after installation. The UI tests reset onboarding and cleared scan history. For the clean run, the phone confirmed removal of `com.aishield.app` and new Documents and Library folders appeared on reinstall.

The tester completed the five requested Release scans. The phone saved six full scans (five Wi-Fi, one cellular) and two automatic network scans. All eight reported zero warnings and zero critical findings. No AIShield crash reports were found for the run. The USB developer connection appeared as an extra VPN tunnel, including during the VPN-off scans. See [BR-003](../bug-reports/BR-003-developer-tunnel.md) for the evidence and unplugged retest.

- [x] **[Codex]** Pull the branch (f03b8c8 or later) and run `xcodegen generate`.
- [x] **[Codex]** Bump `CURRENT_PROJECT_VERSION` to **4**, then commit and push.
- [x] **[Codex]** Uninstalled the app and ran AIShieldTests and AIShieldUITests on the iPhone (Debug). Confirmed **139 unit, 6 UI, 0 failures, 0 skipped**. Reinstalled and launched the same signed Release app after the tests.
- [x] **[Codex]** Built with `xcodebuild -configuration Release`, verified the signature, installed and launched on the phone without a debugger. The scheme's Run setting remains Debug.
- [x] **[User]** Confirm the following full scans finish in the Release app on the phone.
  - [x] 3 times on home Wi-Fi with the VPN off
  - [x] once with ExpressVPN on
  - [x] once on cellular

  Report any crash with its `.ips` file.
- [x] **[User]** Confirmed the full name "AI Threat Scan" fits on the Home Screen.
- [x] **[Codex]** Archived Release and exported the App Store IPA. Verified the signature, bundle ID, version and both product IDs. The App Store profile and signed app both have `get-task-allow` set to false.
- [x] **[Codex]** Kept `~/Library/Developer/Xcode/Archives/2026-12-14/AIShield-1.0.0-4.xcarchive`. The exported executable and dSYM share arm64 UUID `DE715A9F-C38F-3E17-BFF6-8874834BBA2E`.
- [x] **[Codex]** Uploaded **1.0.0 (4)** from the verified archive with symbols. App Store Connect accepted the upload on December 14.
- [x] **[Codex]** Apple finished processing [build 4](https://appstoreconnect.apple.com/apps/6845330231/testflight/ios/935501ba-980b-4b55-9606-bf71369657fa). Added it to the existing Internal group and verified **Testing** for the group's single tester. No external group or App Review submission.

The upload returned an SDK warning. This build used iOS SDK 26.1. Apple's upload message calls for SDK 27 or later starting in April 2027. Xcode also warned that the local `finish` function in `DNSDeepDiveRunner.swift` needs `@Sendable` for Swift 6 language mode.

## 3. Subscriptions: purchase testing (TestFlight build 4, sandbox account)

Use the [dedicated sandbox tester setup](TESTFLIGHT.md#sandbox-tester-on-iphone) for this run. Install the beta first. Verify the tester under **Settings → Developer → Sandbox Apple Account** after installation, including after any reinstall for Restore.

Run these checks in order and record each result in [TR-002](../test-reports/TR-002-subscriptions.md). Disconnect Xcode for the [VPN retest](../bug-reports/BR-003-developer-tunnel.md).

- [ ] **[User] Fresh install:** the tutorial appears, then the terms. "Accept & Continue" stays disabled until the box is ticked.
- [ ] **[User] Free plan:** Settings → AI Investigator → Claude opens the paywall **with prices**, not "Subscription Unavailable".
- [ ] **[User] Start the Ultra trial.** The purchase sheet says the first week is free. Afterwards, Ultra features unlock right away:
  - [ ] Settings → Tests lists Ultra tests without a lock.
  - [ ] DNS Deep Dive runs. Allow Local Network once, and expect a verdict.
  - [ ] Password breach check: "password123" says it was found in breaches.
  - [ ] A scan runs the HTTPS test on all the banking, email and payment sites, not 6 at random.
- [ ] **[User] Upgrade Ultra → Max.** Watched sites, Full audit and Claude Fable unlock.
- [ ] **[User] Restore:** delete the app, reinstall from TestFlight, Settings → Restore Purchases. The plan comes back.
- [ ] **[User] Lapse:** cancel in Settings → your name → Subscriptions, or let renewals run out.
  - [ ] The app goes back to Free.
  - [ ] A chosen cloud AI falls back to Apple Intelligence with a "subscription ended" note.
- [ ] **[User] Resubscribe:** the previous AI choice comes back automatically.
- [ ] **[Codex]** Record the results in `docs/test-reports/TR-002-subscriptions.md`.

## 4. AI provider keys

**Before adding any key:** set a monthly spending limit in that provider's console. Each test costs a fraction of a cent, and an investigation costs cents to about a dollar (Claude Fable up to the cap you set, default $5).

Without a purchase (Debug build only): Codex can start the app on Max with
`xcrun devicectl device process launch --device <id> --terminate-existing com.aishield.app -- -UITestPlan max`.
Or test in TestFlight with the trial from section 3.

For each provider you have a key for:

| Provider | Key from | Default model |
|---|---|---|
| Claude (Anthropic) | console.anthropic.com → API Keys | claude-opus-5-5 |
| Claude Fable (Max) | the same Anthropic key | claude-fable-5-2 |
| ChatGPT (OpenAI) | platform.openai.com → API keys | gpt-5.5 |
| Gemini (Google) | aistudio.google.com → Get API key | gemini-2.5-pro |
| Grok (xAI) | console.x.ai → API Keys | grok-4 |
| Apex AI | your provider: key, base URL and model | (none) |

- [ ] **[User]** Settings → AI Investigator → the provider. Paste the key and tap **Test Key**. A green “Works” response confirms that the provider accepted the test. Save is a separate step.
  - If it's red, the message says why:
    - **Key rejected:** copy the key again.
    - **No credit:** add billing in the provider's console.
    - **Unknown model:** change the model ID. For ChatGPT, if gpt-5.5 is rejected, try the model OpenAI's pricing page lists as current.
    - **Rate limited:** wait a minute.
- [ ] **[User]** Turn on the sharing agreement and tap **Save**. On a build with the setup fix, check for **Key saved**. Close and reopen the app. Swipe left on the provider, tap **Edit**, and confirm the saved status and a blank key field. Check that a model-only edit keeps the key.
- [ ] **[User]** Run **Check All Keys** in AI Investigator. Expect one result for each configured provider, including Claude Fable only if you set it up separately.
- [ ] **[User]** Message Check: paste the sample scam ("Your Apple ID is locked. Verify now at https://apple-giftcard-verify.top/redeem") and investigate. Expected: a report with VERDICT "Likely scam". The cost then shows up in the provider's console.
- [ ] **[User]** Claude only: the report mentions web search results. Fable (Max): the cost stays under the cap.
- [ ] **[User]** Remove a key (swipe the provider → Remove). Investigations fall back to Apple Intelligence.
- [ ] **[Codex]** Record per provider: Test Key result, investigation result, approximate cost. Add it to TR-002.

## 5. Finish App Store Connect and submit

**Store listing (version 1.0.0)**
- [ ] **[User]** Name "AI Threat Scan", plus subtitle, promotional text, description and keywords. Mention scam detection, network checks and AI investigations, and that cloud AI needs your own API key.
- [ ] **[User]** Support URL and Marketing URL.
- [ ] **[User] Privacy policy URL:**
  - Fill in the placeholders in `docs/app-store/PRIVACY_POLICY.md` ([DATE], [DEVELOPER NAME], [CONTACT EMAIL], using a support address, not a personal one).
  - Publish it at a public URL.
  - Give Claude the URL so `AppLinks.privacy` in the app can point to it (it's a placeholder today). That needs a new build.
- [ ] **[User]** Screenshots for the 6.9" iPhone (1320 × 2868), following `docs/app-store/SCREENSHOTS.md`. Take them on the phone from a TestFlight or Release build, with no real IP addresses or network names visible.
- [ ] **[User]** App Privacy: "Data Not Collected" (see APP_REVIEW_NOTES.md for why). Tracking: No.
- [ ] **[User]** Age rating questionnaire: expect 4+. Category: Utilities (or Productivity), secondary: Reference.
- [ ] **[User]** Pricing: the app itself is Free, with availability in all territories.

**App Review**
- [ ] **[User]** App Review Information: contact details, and the notes from `docs/app-store/APP_REVIEW_NOTES.md` (update "AI Shield" to "AI Threat Scan" if anything still says it). Sign-in: not required.
- [ ] **[User]** Export compliance is already answered by the build (`ITSAppUsesNonExemptEncryption` = NO).

**Subscriptions with the version**
- [ ] **[User]** Both subscriptions are **Ready to Submit** (section 1).
- [ ] **[User]** On the version page, under **In-App Purchases and Subscriptions**, add both. The first subscriptions can only be reviewed together with an app version.
- [ ] **[User]** Update both subscription descriptions to list "Claude, ChatGPT, Gemini, Grok and Apex AI".

**Submit**
- [ ] **[User]** Select build 4 (or later) for version 1.0.0.
- [ ] **[User]** Version release: "Manually release this version", so you choose the launch moment.
- [ ] **[User]** Submit for Review. Review usually takes 1–2 days. If it's rejected, send Claude the full rejection text.

## 6. Before or right after launch

- [ ] **[Claude]** Point `AppLinks.privacy` at the published policy, and `AppLinks.terms` if you publish your own terms.
- [ ] **[Codex]** Remove the DEBUG probe logging (Checks/VPNProbeLog.swift and its call sites). It's compiled out of Release already, but it's clutter.
- [ ] **[User]** After release, check App Store Connect → TestFlight / App Analytics → Crashes for the first few days.
