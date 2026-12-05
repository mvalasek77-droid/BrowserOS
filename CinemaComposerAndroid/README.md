# Cinema Composer — Final Cut Pro for Android

A professional non-linear editor for Android, built on a magnetic timeline, with
AI shot generation wired into the cut.

Android only. There is no shared layer and no iOS target: being Android-only is
what lets the app reach MediaCodec, Media3 and GLES, which is exactly what an
editor needs and what a cross-platform core could never touch.

## Status

| Part | State |
|---|---|
| `engine/` — timeline, exact time, render path | **81 tests, 0 failures** |
| `app/` — Compose editor | **26 tests, 0 failures; builds a debug APK** |
| Playback and export | **Not built.** See *The media layer*, below |

```bash
cd CinemaComposerAndroid
gradle :engine:test :app:testDebugUnitTest   # 107 tests
gradle :app:assembleDebug                    # → app/build/outputs/apk/debug/
```

The Android SDK is installed by the environment's setup script (cmdline-tools,
platform 35, build-tools 35) and `local.properties` is written to point at it.
`local.properties` is gitignored as machine-specific.

## What works today

**The magnetic timeline, properly.** Not a track sheet. The primary storyline is
one continuous row with no gaps to manage, and everything else hangs off it on a
lane at an offset from its anchor — so deleting a shot closes the hole and the
title attached to it travels with it, because the title belongs to the shot
rather than to a timecode.

**The edits that distinguish an NLE from a clip joiner:**

| | |
|---|---|
| Blade / Blade all | storyline only, or everything the playhead crosses including lanes |
| Ripple delete / Lift | close the hole, or leave a gap — the distinction editors rely on |
| Ripple trim | move either edge and let the rest slide |
| Roll | move a cut point between two shots, running time unchanged |
| Slip | move the source inside a clip without moving the clip |
| Slide | move a clip between its neighbours, running time unchanged |

Each is one engine call. The engine refuses a trim with no handle left rather
than silently producing a different edit, and a refusal costs neither the cut
nor an undo step.

**Exact time.** Rational, the way FCPXML stores it (`1001/30000s`), not floating
seconds — a few thousand edits in floating point drift off frame boundaries.
Real SMPTE drop-frame timecode. The comparison is overflow-hardened because a
naive cross-multiply inverts once denominators grow, which in an editor means
clips sorting backwards and hit-testing picking the wrong one.

**AI shot generation.** `RenderClient` drives an asynchronous generator to a
file: submit, poll to a terminal state, read the result URL by the tool pack's
own JSON paths, download into the media store. Tested against a mock server
replying in all three real shapes — Runway's flat `output.0`, Luma's
`assets.video` under `state`, Kling's `data.task_result.videos.0.url`. One
driver, no code per vendor. A vendor that says "failed" is never retried, and a
cancelled render stays cancelled rather than being billed again.

## What is honestly not there

**The viewer does not decode frames.** It names the clip under the playhead and
says whether media is linked. A placeholder pretending to be the frame would
misrepresent what has been decoded. Audio clips get a role band rather than a
waveform for the same reason — a drawn waveform would be a lie about what has
been analysed.

**Nothing plays, and nothing exports.** Both need the media layer.

## The media layer

This is the next and largest piece of work, and the reason Android-only is the
right call. It belongs in its own `media/` Android library module, so the
engine's tests stay on the JVM and fast:

- **Decode and seek** — `MediaCodec` + `MediaExtractor`. Frame-accurate seeking
  means seeking to the preceding sync sample and decoding forward; `seekTo` on a
  player lands on keyframes, which is not good enough to cut on.
- **Playback** — Media3/ExoPlayer for transport, with a custom timeline source
  so the player follows the cut rather than a single file.
- **Compositing** — GLES or Vulkan for lanes, transitions, colour and effects.
- **Audio** — `AudioTrack` or Oboe for the mix, with real waveform analysis.
- **Export** — `MediaCodec` encode plus `MediaMuxer`.

Also unported from the earlier Swift work: `Planner`, `BudgetEngine`,
`BreakdownEngine`, `Advisor`, and the FCPXML / EDL / OTIO exporters. The export
formats are the cheapest high-value items left, since they are pure string
output and testable without a device.

## Layout

```
engine/   pure Kotlin, Java 17 bytecode, no Android SDK — fast JVM tests
app/      Compose editor, Play Billing, Keystore-backed key storage
```

The engine targets Java 17 rather than 21 on purpose: `app` depends on it and
D8 cannot read class files newer than 17, and the failure shows up at dex time
pointing at the app rather than at the engine.

| Concern | How |
|---|---|
| API keys at rest | `EncryptedSharedPreferences` over the hardware Keystore (`SecureKeyStore`) |
| Purchases | Play Billing (`billing-ktx`) |
| HTTP | OkHttp |
| Generated media | `filesDir`, `allowBackup="false"` |
| Privacy | Play Data safety form; keys never enter the project file or an export |

## A note on Maven rate limiting

Dependency fetches here intermittently fail with `429 Too Many Requests` from
`repo1.maven.org`. It is transient — Gradle caches partial progress, so retrying
with a short backoff accumulates and succeeds. A failed resolve leaves **stale**
files in `build/test-results`, so delete that directory before trusting a run
that followed a 429.
