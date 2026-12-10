# Lucia Field Guide

An unofficial, source-linked iOS 26 guide to **Lucia Caminos** and the world of *Grand Theft Auto VI*. SwiftUI with Liquid Glass. A $1.99 one-time unlock through StoreKit 2.

- **286 tips in 25 categories, citing 259 sources.** Every tip carries a confidence label (Official / Confirmed / Reported / Theory) and links to its sources.
- **120 "hidden gems"**: details most players miss, such as the cash-revealing parrot, the hidden prologue details, the free bunker rifle, the Chapter 1 money reset, the shared-workout trick, the parole cover-up, the stash-bag limit, the 100-of-112 WAiNK rule, the turn-signal input, the free Chapter 1 Thrax and the one-scan secret radio station.
- **Laid out like a printed strategy guide.** Five parts and 25 numbered chapters. Every tip is a numbered section (for example "7.3"). Chapter openers carry key figures, with Strategy, Secret and Caution callouts and an A–Z index.
- **10 tickable checklists (60 items):** Before Recalibration, Before Checking Out, Before Protective Custody, best ending, 100% completion, free weapons, secret radio, cheat challenges and more. Each item links to the section that explains it.
- **Map of Leonida (33 spots).** A detailed neon map drawn by `Scripts/render_map.py`: terrain relief, Mount Kalaga, the Grassrivers wetlands, lit cities, glowing highways, the Keys chain and Vice City's districts, which are labelled once you zoom in. It's schematic with free weapons, vehicles, secrets, collectibles, radio posters, shops and story places. Pins sit in their area, not at exact coordinates. Pinch or tap an area to zoom. Each pin opens its section, and the same spots are listed under the map. Spoiler spots stay hidden until spoilers are on, and free users see the exact place only for sections they can read.
- **Miami neon look, drawn in code.** Synthwave posters (striped sunset, perspective grid, palms) head Home, the Guidebook cover, every chapter opener, the map and the paywall. No game art, logos or fonts are used.
- **Full walkthrough** of every chapter with each point of no return, plus Weapons, Garage and Radio & Music sections.
- **Terms acceptance.** Onboarding ends with a required "I agree" checkbox. Acceptance is tied to `AppInfo.legalVersion`, so changing the documents asks users to agree again.
- **Spoiler-safe.** Story reveals stay hidden until the reader opts in.
- **Free preview.** At least one free tip in every category. The rest unlocks with **Full Guide** (`com.luciaguide.app.fullguide`, non-consumable, $1.99 / Tier 2).
- **Private by design.** No accounts, analytics, ads or network calls. Progress lives in `UserDefaults` on the device.

## Build & run

Requires macOS with **Xcode 26** (iOS 26 SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
cd LeonidaGuide
xcodegen                       # generates LeonidaGuide.xcodeproj from project.yml
open LeonidaGuide.xcodeproj
```

The scheme is wired to `LeonidaGuide.storekit`, so in the Simulator the $1.99 purchase, Restore, Ask to Buy (pending) and refunds can all be exercised with no App Store Connect setup. Use **Debug › StoreKit › Manage Transactions** to refund or delete a purchase and confirm the app re-locks.

Tests: `⌘U` in Xcode, or:

```sh
xcodebuild test -scheme LeonidaGuide -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Content checks also run without Xcode:

```sh
python3 Scripts/validate_content.py            # schema, sources, free preview per category, guideline 1.1 guard
python3 Scripts/validate_content.py --release  # also fails on unfilled legal placeholders
python3 Scripts/simulate_flows.py              # walks free/paid flows, consent gate, gating, search, index, perf budget
python3 Scripts/build_legal_pages.py           # regenerates docs/lucia-guide/*.html from the bundled Markdown
```

## Architecture

```
App/
  LeonidaGuideApp.swift     App entry, GuideLibrary (content loader)
  Model/Guide.swift         Decodable content model, search, tip-of-the-day
  Model/ProgressStore.swift @Observable on-device progress & preferences
  Store/PurchaseManager.swift StoreKit 2: entitlement derived from verified transactions only
  Design/Theme.swift        Glass card, ambient mesh background, badges, progress ring
  Design/ViceArt.swift      Neon palette, NeonText, SynthwaveScene (Canvas), VicePoster
  Views/                    Home, Guidebook (contents + index), Map, Checklists, Category (chapter opener),
                            TipDetail, Search, Saved, Settings, Paywall, Onboarding (+ consent), Legal
  Resources/guide.json      All guide content (edit this, then run the validator)
  Resources/*.md            Terms of Use & Privacy Policy (bundled + rendered to docs/)
Tests/                      Swift Testing: content integrity, search, progress persistence, legal parser
```

- **Gating lives in one place.** `TipLink` and `ChecklistLink` send free or unlocked content to its screen and locked content to the paywall.
- **Book numbering is derived, not authored.** Chapter and section numbers come from the order of `parts` and `categories` in `guide.json`, computed once at decode time. Reordering content renumbers the book automatically, and the validator rejects a table of contents that skips or repeats a chapter.
- **Entitlement is never a stored flag.** It is rebuilt on every launch from `Transaction.currentEntitlements` and kept current by `Transaction.updates`, which covers refunds, Ask to Buy approvals and purchases on other devices. Unverified transactions are ignored.
- **Accessibility.** Dynamic Type text styles throughout, a VoiceOver label on every card that summarises it (title, confidence, locked/read state), header traits, and Reduce Motion (the background mesh freezes). Reduce Transparency and Increase Contrast are handled by system glass.
- **Haptics.** `sensoryFeedback` on tab and filter changes, save, spoiler reveal and purchase success.

## Before you submit — checklist

1. **Fill in the legal placeholders** in `App/Resources/TermsOfUse.md` and `PrivacyPolicy.md`: `{{DEVELOPER_LEGAL_NAME}}`, `{{DEVELOPER_ADDRESS}}`, `{{SUPPORT_EMAIL}}`. Then run `build_legal_pages.py` and `validate_content.py --release`.
2. **Host `docs/lucia-guide/`** (GitHub Pages from `/docs` works). Confirm the URLs in `AppInfo` (`LegalDocumentView.swift`) resolve. Enter the Privacy Policy URL and support URL in App Store Connect.
3. **Create the IAP** in App Store Connect: non-consumable, product ID `com.luciaguide.app.fullguide`, price $1.99, with a review screenshot of the paywall.
4. **App Privacy:** answer "Data Not Collected". `PrivacyInfo.xcprivacy` already declares no tracking, no collected data, and the UserDefaults reason `CA92.1`.
5. **Age rating:** answer the questionnaire honestly. The app has no explicit imagery but discusses a mature-rated game; expect 12+ or higher.
6. **App icon:** `AppIcon.png` is a generated placeholder. For a proper Liquid Glass icon, build layered artwork in Icon Composer.
7. **Device QA I could not do here** (built in a Linux container without Xcode). See "Verification status" below.

### IP / review risk (read this)

The app is a guide *about* a Rockstar game. It uses the game's names descriptively, carries a non-affiliation notice on Home, Settings, the paywall, onboarding and in the Terms, uses no Rockstar logos, art, screenshots or trailer frames, and avoids Rockstar's trademarks in the app name. App Review can still reject a paid app built around third-party IP under guideline **5.2**. Unofficial game guides do get approved, but there is no guarantee. Don't add game art or logos.

## Verification status

| Check | Status |
|---|---|
| Content schema, sources, free previews, guideline 1.1 guard | ✅ `validate_content.py` passes |
| Flow simulation (free/paid, consent gate, gating, spoilers, search, index, perf) | ✅ `simulate_flows.py` passes |
| Legal version ↔ document effective dates | ✅ checked by `validate_content.py` |
| Swift syntax (all 20 files) | ✅ parsed with tree-sitter-swift, 0 errors |
| Swift type-check / compile | ⚠️ **Not run** — needs Xcode 26 on macOS |
| Unit tests | ⚠️ Written (Swift Testing), **not executed** |
| Simulator / device flows, performance, VoiceOver pass | ⚠️ **Not done** — do this before submitting |

## Content sourcing

The tips were researched from launch-window (Nov–Dec 2026) coverage: Rockstar's site, GameSpot, PC Gamer, GamesRadar+, Push Square, Forbes, VICE, Red Bull, GTABase, PowerPyx, fan wikis and others. Where sources disagree, the tip says so and is labelled **Reported** or **Theory** rather than presented as fact. Re-check fast-moving details (patch behaviour, payouts, collectible counts) at each content update and bump `contentVersion`.
