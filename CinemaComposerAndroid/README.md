# Cinema Composer — shared engine + Android app

A Kotlin Multiplatform build holding the engine both apps run on, and the
Android app. The iOS app is in `../CinemaComposerPro`.

> The directory is still called `CinemaComposerAndroid` for continuity. It is a
> misnomer now that the engine is shared rather than Android-specific — say the
> word and it gets renamed.

## Status

| Part | State |
|---|---|
| `engine/` — timeline, exact time, render path | **Built and tested: 78 tests, 0 failures** on the JVM target |
| `engine/` on iOS targets | Configures correctly; **never linked** — needs a Mac |
| `app/` — Compose UI, Play Billing, key store | Scaffolded; not yet buildable here |
| iOS app consuming the engine | Not started; see `docs/ios-integration.md` |

```bash
cd CinemaComposerAndroid
gradle :engine:jvmTest          # the suite
gradle :engine:assembleCinemaEngineReleaseXCFramework   # macOS only
```

Worth saying plainly: **the engine is the only code in this project that has
actually been compiled.** The iOS app has never been built — there is no Swift
toolchain in the environment it was written in — so the Kotlin engine is better
verified than the Swift it was ported from. If the two disagree, trust this one.

## What the engine covers

All of it is in `commonMain`, so iOS and Android run the same code rather than
two implementations that drift.

- **`RationalTime` / `FrameRate`** — exact rational time the way FCPXML stores
  it (`1001/30000s`), overflow-hardened, with real SMPTE drop-frame timecode and
  a parser. A naive cross-multiply in the comparison overflows once denominators
  grow and silently *inverts* the result, which in an editor means clips sorting
  backwards and hit-testing picking the wrong one; every product is checked, and
  on overflow the value falls back to a bounded rational approximation.
- **`MagneticTimeline`** — primary storyline, connected clips on lanes, blade,
  ripple delete vs lift, all four trims (ripple, roll, slip, slide), auditions
  that carry footage, and linking rendered files onto the cut. Immutable: every
  edit returns a new timeline, which is what Compose and SwiftUI both want and
  makes undo a matter of keeping the previous value.
- **`RenderClient`** — drives an asynchronous video generator to a file:
  submit, poll to a terminal state, read the result URL by the pack's own JSON
  paths, download into the media store. Ktor supplies HTTP and okio the
  filesystem, so the state machine is shared and each platform contributes only
  an engine — OkHttp on the JVM and Android, NSURLSession on iOS. Tested against
  a mock server replying in all three real shapes: Runway's flat `output.0`,
  Luma's `assets.video` under `state`, Kling's `data.task_result.videos.0.url`.

Not yet ported from Swift: `Planner`, `BudgetEngine`, `BreakdownEngine`,
`Advisor`, the exporters (FCPXML/EDL/OTIO), effects and colour. The Swift engine
is still ahead, which is why the iOS migration is staged rather than a switch.

## How the targets are arranged

```
engine/src/commonMain   RationalTime, MagneticTimeline, RenderJob, RenderClient
engine/src/commonTest   64 tests — run on every target
engine/src/jvmMain      the Ktor OkHttp engine
engine/src/jvmTest      14 RenderClient tests against MockWebServer
```

Apple targets are **host-gated**. Kotlin/Native can only link them on macOS, so
declaring them unconditionally would break `:engine:jvmTest` on Linux and in CI.
A Mac gets `iosArm64`, `iosSimulatorArm64`, `iosX64` and a static `CinemaEngine`
XCFramework; everywhere else gets the JVM target and identical shared code.
Override with `-Pccp.appleTargets=true`.

The HTTP tests stay on the JVM deliberately. A real socket and a real engine
test this logic harder than Ktor's `MockEngine` would, and the logic they cover
is the shared copy either way.

Ktor and okio are **not** exported into the iOS framework's headers. Anything in
the public API would have to be, and an HTTP client and a filesystem library in
front of Swift buy nothing — so `MediaStore` is constructed from a path string
and `RenderClient` from the store alone.

## Platform mapping

| iOS | Android |
|---|---|
| SwiftUI | Compose |
| Keychain + access group | `EncryptedSharedPreferences` over Keystore (`SecureKeyStore`) |
| StoreKit 2 | Play Billing (`billing-ktx`) |
| Ktor Darwin (NSURLSession) | Ktor OkHttp |
| Application Support, excluded from backup | `filesDir` + `allowBackup="false"` |
| `PrivacyInfo.xcprivacy` | Play Data safety form |
| FCPXML / EDL / OTIO export | unchanged — the formats are platform-neutral |

## Turning the app module on

`app/` is deliberately **not** in `settings.gradle.kts`. The Android SDK is not
installed in the environment this was written in, and an unbuildable module
would break `:engine:jvmTest` for everyone. To switch it on:

1. Install the Android SDK and point `local.properties` at it.
2. Add `include(":app")` to `settings.gradle.kts`.
3. Add the AGP and Compose compiler plugins to the root `build.gradle.kts`.

Then `gradle :app:assembleDebug`.

## A note on Maven rate limiting

Fetching dependencies here intermittently fails with `429 Too Many Requests`
from `repo1.maven.org`. It is transient, not a block — Gradle caches partial
progress, so retrying with a short backoff accumulates and eventually succeeds.
A failed resolve leaves **stale** results in `build/test-results`, so delete
that directory before trusting a run that followed a 429.
