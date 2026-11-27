# Cinema Composer — Android

The Android counterpart of the iOS app in `../CinemaComposerPro`.

## Status

| Part | State |
|---|---|
| `engine/` — timeline, exact time, render path | **Built and tested: 68 tests, 0 failures** |
| `app/` — Compose UI, Play Billing, key store | Scaffolded; not yet buildable here |

The engine is real, compiled Kotlin with a passing suite. Run it:

```bash
cd CinemaComposerAndroid
gradle :engine:test
```

Worth saying plainly: **this is the first code in the whole project that has
actually been compiled.** The iOS app has never been built — there is no Swift
toolchain in the environment it was written in — so the Kotlin port is better
verified than the Swift it was ported from. If the two disagree, trust this one.

## What the engine covers

- **`RationalTime` / `FrameRate`** — exact rational time the way FCPXML stores
  it (`1001/30000s`), overflow-hardened, with real SMPTE drop-frame timecode and
  a parser. Overflow checks are hand-written rather than using `Math.*Exact` so
  the file stays valid Kotlin *common* code if this becomes multiplatform.
- **`MagneticTimeline`** — primary storyline, connected clips on lanes, blade,
  ripple delete vs lift, all four trims (ripple, roll, slip, slide), auditions
  that carry footage, and linking rendered files onto the cut.
  Immutable: every edit returns a new timeline, which is what Compose wants and
  makes undo a matter of keeping the previous value.
- **`RenderClient`** — drives an asynchronous video generator to a file:
  submit, poll to a terminal state, read the result URL by the pack's own JSON
  paths, download into the media store. Tested against a mock server that
  replies in all three real shapes — Runway's flat `output.0`, Luma's
  `assets.video` under `state`, Kling's `data.task_result.videos.0.url`.

Not yet ported: `Planner`, `BudgetEngine`, `BreakdownEngine`, `Advisor`,
the exporters (FCPXML/EDL/OTIO), effects and colour.

## The one decision that is yours

Two ways to carry this forward, and it is worth choosing deliberately because it
decides months of work:

**A — Two codebases.** Keep the Swift engine for iOS and this Kotlin engine for
Android. Fastest to ship Android; every engine change has to be made twice, and
the two will drift. The test suites are deliberately ported one-to-one so drift
shows up as a failure rather than as a bug in the field.

**B — Kotlin Multiplatform.** This engine becomes the shared module and the iOS
app consumes it instead of its Swift engine. One implementation, one suite.
Costs a rewiring of the iOS app, and SwiftUI then talks to Kotlin types.

Recommendation: **B**, and this module is already shaped for it — the engine has
no Android or JVM-only dependency in its core files, and the overflow arithmetic
avoids `java.lang.Math` precisely so it can move into `commonMain` unchanged.
The pieces that cannot be shared (`RenderClient`'s OkHttp calls, the key store,
billing) are already separate.

## Platform mapping

| iOS | Android |
|---|---|
| SwiftUI | Compose |
| Keychain + access group | `EncryptedSharedPreferences` over Keystore (`SecureKeyStore`) |
| StoreKit 2 | Play Billing (`billing-ktx`) |
| `URLSession` | OkHttp (`RenderClient`) |
| Application Support, excluded from backup | `filesDir` + `allowBackup="false"` |
| `PrivacyInfo.xcprivacy` | Play Data safety form |
| FCPXML / EDL / OTIO export | unchanged — the formats are platform-neutral |

## Turning the app module on

`app/` is deliberately **not** in `settings.gradle.kts`. The Android SDK is not
installed in the environment this was written in, and an unbuildable module
would break `:engine:test` for everyone. To switch it on:

1. Install the Android SDK and point `local.properties` at it.
2. Add `include(":app")` to `settings.gradle.kts`.
3. Add the AGP and Compose compiler plugins to the root `build.gradle.kts`.

Then `gradle :app:assembleDebug`.
