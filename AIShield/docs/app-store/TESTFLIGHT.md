# TestFlight plan and checklist

**Goal:** get AI Threat Scan onto TestFlight. Real StoreKit purchases (free in TestFlight) and the AI investigator can then be tested on real devices, with no USB cable or Mac in the loop. You'll also find out early whether App Store processing rejects anything.

**Who does what:** **You** = App Store Connect and Apple Developer website (needs your Apple ID). **DeepSeek** = the Mac: archive and upload. **Claude** = code and docs changes in the repo.

---

## Phase 0: Prerequisites (you, once)

- [ ] **Apple Developer Program membership, paid ($99 a year).** A free personal team can install to your own phone but **cannot upload to TestFlight**. Check developer.apple.com → Account → Membership. The project's team ID is `UDM4W27W9V`, and it must be that paid team.
- [ ] **Agreements:** App Store Connect → Business → accept the **Paid Apps** agreement and fill in tax and banking. Subscriptions can't be tested until this shows "Active".
- [ ] **Bundle ID:** developer.apple.com → Identifiers → `com.aishield.app`, with **In-App Purchase** ticked. Automatic signing usually creates it. Just confirm it exists under the paid team.

## Phase 1: App Store Connect setup (you)

- [ ] **Create the app.** My Apps → + → New App: iOS, name "AI Threat Scan" (if it's taken, try "AI Threat Scan: Scam & Network"), primary language, bundle ID `com.aishield.app`, SKU `aishield-ios`.
- [ ] **Subscriptions.** Monetization → Subscriptions → create a group "AI Threat Scan Plans":
  - `com.aishield.ultra.monthly`: Ultra, 1 month, $4.99, introductory offer free 1 week.
  - `com.aishield.max.monthly`: Max, 1 month, $19.99, introductory offer free 3 days.
  - Rank Max above Ultra in the group, so moving from Ultra to Max counts as an upgrade.
  - Give each one a display name and a description. Their status needs to reach **"Ready to Submit"**, which is enough for TestFlight purchases. The review screenshot can wait until submission.
- [ ] **TestFlight → Test Information:** a beta description, a feedback email (a support address, not your personal one) and the privacy policy URL. The URL is needed only for **external** testers.

## Phase 2: Build and upload (DeepSeek, on the Mac)

- [ ] Pull `claude/intelligent-sagan-e9xt98` (latest). `xcodegen generate`.
- [ ] **Version numbers:** `MARKETING_VERSION` 1.0.0 is fine. **`CURRENT_PROJECT_VERSION` must go up with every upload** (1, 2, 3…), or the upload is rejected. Bump it in `project.yml`.
- [ ] **Archive a Release build:**
  ```
  xcodebuild -project AIShield.xcodeproj -scheme AIShield -configuration Release \
    -destination 'generic/platform=iOS' -archivePath build/AIShield.xcarchive \
    -allowProvisioningUpdates archive
  ```
- [ ] **Upload:** Xcode → Window → Organizer → the archive → Distribute App → **App Store Connect** → Upload. Or on the command line, `xcodebuild -exportArchive` with an ExportOptions.plist (`method` = `app-store-connect`, `destination` = `upload`). Use your Apple ID signed into Xcode → Settings → Accounts. Never paste passwords or keys into chat.
- [ ] Wait for the processing email (10 to 30 minutes). If it reports ITMS errors, send them to Claude word for word.

**Already handled in the repo:** the 1024 px app icon (no transparency), the privacy manifest (UserDefaults reason CA92.1), `ITSAppUsesNonExemptEncryption` = NO (so no compliance question on each build), the Local Network wording, and the background task ID. Debug-only features (probe logging, `-UITestPlan`, `debug.forceTier`) are compiled out of Release builds.

## Phase 3: Internal testing (you), with no Apple review needed

- [ ] TestFlight → Internal Testing → create a group, add yourself (up to 100 people from your team), and enable the build.
- [ ] Install the **TestFlight** app on the iPhone and accept the invite. **Delete the Xcode-installed copy first:** Debug and TestFlight builds share a bundle ID, and the debug build's settings would carry over.

### Sandbox tester on iPhone

TestFlight automatically uses Apple's sandbox. Follow these steps to associate the transactions with this project's dedicated sandbox tester and access its testing controls. [Apple explains how TestFlight handles purchases and renewals.](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testing-subscriptions-and-in-app-purchases-in-testflight/)

1. Install the beta from TestFlight using the regular Apple Account.
2. In **Settings → your name → Media & Purchases**, sign out of that service only. Leave iCloud signed in. This can temporarily affect access to purchased content on the device.
3. Open **Settings → Developer** with Developer Mode enabled. Scroll to **Sandbox Apple Account** and sign in on the phone with the test account.
4. Open **AI Threat Scan → Settings → AI Investigator → Claude**. Check the plan names, prices and offer terms before testing a transaction.

Signing back into Media & Purchases switches TestFlight purchases back to the regular account. After a reinstall, recheck the tester before testing Restore. [Apple's sandbox account guide](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-sandbox) covers this process.

## Phase 4: What to test in TestFlight

TestFlight purchases use the sandbox and **cost nothing**. Subscriptions renew fast (a monthly plan renews about daily, up to 6 times) so you can watch renewals and expiry.

| # | Test | Expected |
|---|---|---|
| 1 | Fresh install: tutorial, then accept terms | "Accept & Continue" stays disabled until the box is ticked |
| 2 | Scan Now, VPN off, home Wi-Fi | Green, "No attack detected" |
| 3 | Scan Now, ExpressVPN on | "Is this VPN yours?" Answer "Mine": no repeat |
| 4 | Message Check with the scam sample | Likely scam |
| 5 | Settings → AI Investigator → Claude on Free | Paywall **with prices** (not "Unavailable") |
| 6 | Start the Ultra trial | Purchase sheet says the 1-week trial is free; Ultra tests unlock right away |
| 7 | DNS Deep Dive (Ultra) | Local Network prompt once, then a verdict |
| 8 | Password breach check: try "password123" | Says it's been seen in breaches many times |
| 9 | Upgrade Ultra → Max | Max unlocks; Watched sites and Full audit appear |
| 10 | Delete the app, reinstall, Restore Purchases | Plan comes back |
| 11 | Let the subscription lapse, or cancel it in Settings → Apple ID → Subscriptions | Back to Free; a cloud AI choice falls back to Apple Intelligence with a "subscription ended" note |
| 12 | Add your Anthropic key (**with a spending limit set in the Anthropic Console**) and investigate the scam sample | Report with a verdict; cost shows in the Console, cents per run |
| 13 | Leave it overnight with notifications on | Background scan ran (History shows it); no false alerts |

Report anything odd with a screenshot, using TestFlight's own screenshot feedback (take a screenshot, then Share Beta Feedback).

## StoreKit config: two traps, both verified 2026-12-12

Both cost real time while chasing the paywall screenshot. Recorded so nobody re-derives them.

**1. XcodeGen prepends `../../` to whatever path you give it.** The scheme resolves that
identifier relative to `.xcodeproj/xcshareddata/xcschemes/`, so the StoreKit file — which
sits beside the `.xcodeproj` — needs **three** levels up. Writing the obvious value produces
a path that does not exist:

| `project.yml` | generated identifier | real file? |
|---|---|---|
| `AIShield.storekit` | `../../AIShield.storekit` | ❌ `.xcodeproj/../..` |
| `../AIShield.storekit` | `../../../AIShield.storekit` | ✅ |

So the extra `../` is deliberate; `project.yml` carries a comment saying so. Verify after any
regeneration rather than trusting it:

```bash
cd AIShield && xcodegen generate
grep -A2 StoreKitConfiguration AIShield.xcodeproj/xcshareddata/xcschemes/AIShield.xcscheme
ls AIShield.xcodeproj/xcshareddata/xcschemes/../../../AIShield.storekit   # must exist
```

A wrong path fails silently — the paywall simply reports products unavailable, exactly as it
does when products genuinely aren't for sale. Row 5 of Phase 4 depends on this being right.

**2. `xcodebuild test` never loads local StoreKit products.** Confirmed with both supported
hooks and the provably-correct path: a `StoreKitConfigurationFileReference` in `TestAction`,
and an `AIShield.xctestplan` with `defaultOptions.storeKitConfigurationFileReference`. Both
still produced a screenshot named *"Paywall open, StoreKit products unavailable"*. Under test
the app talks to the real App Store, where these subscriptions are `MISSING_METADATA` until
they have a review screenshot — a loop tests cannot break.

**Consequence: the paywall screenshot for App Review has to come from a real Xcode Run
(⌘R), not from an automated test.** Then take it on the phone with Side + Volume Up — that
gives exact device pixels. `devicectl` has no screenshot command, and a capture of the
iPhone Mirroring window includes the Mac's window frame and needs cropping.


## Phase 5: External testing (optional, later)

- [ ] Publish the privacy policy (docs/app-store/PRIVACY_POLICY.md) at a public URL and put it in Test Information.
- [ ] Create an external group, add up to 10,000 people by email or public link, and submit the build for **Beta App Review** (usually under a day). Paste the App Review notes from APP_REVIEW_NOTES.md.

## Then: App Store submission

Follow the checklist in APP_REVIEW_NOTES.md: screenshots, App Privacy answers, the subscription review screenshot, and **submit the subscriptions together with the version**.
