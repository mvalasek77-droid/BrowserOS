# AI Threat Scan: finish testing and submit (checklist for Codex)

**Branch:** `claude/intelligent-sagan-e9xt98` · **Bundle ID:** `com.aishield.app` · **Last uploaded build:** 1.0.0 (3) · **Expected tests:** 139 unit (125 Core + 14 App), 6 UI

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

## 1. Why the app says "Subscription Unavailable"

TestFlight builds ask the App Store sandbox for the real products. The App Store returns them only when **all** of these are true. Check each one, and stop at the first that fails.

- [ ] **[User] Paid Apps agreement is Active.** App Store Connect → Business. It must show **Active**, not "Pending" or "New", with tax and banking complete. **This is the most common cause.** If it isn't active, every product comes back empty, whatever else is set up.
- [ ] **[User] Both subscriptions are "Ready to Submit", not "Missing Metadata".** Open each one (Monetization → Subscriptions → AI Threat Scan Plans). The yellow banner at the top names the missing field. Usual culprits:
  - [ ] Subscription group localization (display name). Codex added en-US "AI Threat Scan Plans". Confirm it's there.
  - [ ] Each subscription's localization: display name ("Ultra" / "Max") and description.
  - [ ] Price set for every territory (175).
  - [ ] Review screenshot. The mockup was uploaded and approved by the user. Confirm it shows "Complete".
  - [ ] Review notes for the subscription (optional, but fill it in: "Unlocks deeper scans and cloud AI investigations; see App Review notes").
  - [ ] Availability: territories selected.
- [ ] **[Codex] Product IDs match exactly:** `com.aishield.ultra.monthly` and `com.aishield.max.monthly` in App Store Connect, in `SubscriptionManager.ProductID`, and in AIShield.storekit.
- [ ] **[Codex] The build's bundle ID is `com.aishield.app`** and the app record in App Store Connect uses the same one.
- [ ] **[User] The phone uses a Sandbox account.** Settings → App Store → Sandbox Account (iOS 18+; on older iOS it's under Developer). Sign in with a sandbox tester created in App Store Connect → Users and Access → Sandbox. TestFlight purchases are free.
- [ ] **[User] After fixing anything above, wait up to an hour,** then delete and reinstall the TestFlight build. App Store Connect changes take time to reach the sandbox.
- [ ] **[Codex] Report** which item was the cause.

**Expected result:** in TestFlight, Settings → AI Investigator → tap Claude shows Ultra **$4.99** (1 week free) and Max **$19.99** (3 days free).

## 2. Build 4: regression and upload

- [ ] **[Codex]** Pull the branch (f03b8c8 or later) and run `xcodegen generate`.
- [ ] **[Codex]** Bump `CURRENT_PROJECT_VERSION` to **4**, then commit and push.
- [ ] **[Codex]** Uninstall the app, then run AIShieldTests and AIShieldUITests on the iPhone (Debug). Expect **139 unit, 6 UI, 0 failures**. Fewer tests means one silently stopped running. Report it.
- [ ] **[Codex]** Switch the scheme's Run configuration to **Release**, install on the phone, and have the user scan:
  - 3 times on home Wi-Fi with the VPN off
  - once with ExpressVPN on
  - once on cellular

  Report any crash with its `.ips` file. Then set the scheme back to Debug.
- [ ] **[User]** Check the home screen name. If "AI Threat Scan" is cut off (for example "AI Threat S…"), tell Claude, which can set a shorter home screen name.
- [ ] **[Codex]** Archive in Release. At export, confirm the App Store provisioning profile with `get-task-allow` false. Upload **build 4** and report when processing finishes.
- [ ] **[Codex]** Keep the archive in `~/Library/Developer/Xcode/Archives`. It has the dSYM for symbolicating crash reports.

## 3. Subscriptions: purchase testing (TestFlight build 4, sandbox account)

Do these on the phone, in order. Report each result. Monthly plans renew roughly daily in TestFlight, up to 6 times.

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

- [ ] **[User]** Settings → AI Investigator → the provider. Paste the key, then tap **Test Key** without saving first. Expected: a green line, "Works. <model> answered in X s."
  - If it's red, the message says why:
    - **Key rejected:** copy the key again.
    - **No credit:** add billing in the provider's console.
    - **Unknown model:** change the model ID. For ChatGPT, if gpt-5.5 is rejected, try the model OpenAI's pricing page lists as current.
    - **Rate limited:** wait a minute.
- [ ] **[User]** Tick the consent toggle and tap **Save**. The row shows the checkmark, and Settings shows "Ultra Protection · <provider>".
- [ ] **[User]** **Check All Keys** in AI Investigator: one green line per saved key.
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
