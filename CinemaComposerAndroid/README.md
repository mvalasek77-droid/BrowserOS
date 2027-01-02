# Cinema Composer — Final Cut Pro for Android

A professional non-linear editor for Android, built on a magnetic timeline, with
AI shot generation wired into the cut.

Android only. There is no shared layer and no iOS target: being Android-only is
what lets the app reach MediaCodec, Media3 and GLES, which is exactly what an
editor needs and what a cross-platform core could never touch.

## Status

| Part | State |
|---|---|
| `engine/` — timeline, exact time, render path, AI orchestration, planning | **216 tests, 0 failures** |
| `app/` — Compose editor, keys, generation, takes, producer's room | **65 tests, 0 failures; builds a debug APK** |
| Playback and export | **Not built.** See *The media layer*, below |

```bash
cd CinemaComposerAndroid
gradle :engine:test :app:testDebugUnitTest   # 281 tests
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

**AI shot generation, end to end.** Pick shots in the cut, pick a generator, see
what it will cost, run it, and the files come back onto the clips that asked for
them.

*Vendors are data.* A tool pack is JSON, so a new model or a whole new vendor
arrives without a build. Runway, Luma, Kling and ElevenLabs ship with the app.
One driver, no code per vendor — tested against a mock server replying in all
three real shapes: Runway's flat `output.0`, Luma's `assets.video` under
`state`, Kling's `data.task_result.videos.0.url`. Packs are validated before
they are handed a key or money: a plaintext endpoint is refused because the key
travels in a header, and an async tool with no `statusEndpoint` is refused
because the POST returns "queued", that reads as success, and the run would
report a finished film with nothing on disk.

*The bill is honest.* Every one of these vendors charges a five-second minimum
and rounds up to whole seconds, so a two-second cutaway costs five seconds. The
estimate says how much of the bill is minimum-charge padding rather than
footage — on a cutaway-heavy sequence that is most of it.

*The guardrails are the point.* The budget ceiling is checked before each call,
so a run stops at the last one that fits rather than discovering the overspend
in the ledger. A vendor's refusal is never retried, because it will refuse
again and bill for both. A tool with no endpoint is refused rather than quietly
simulated, and a dry run marks every entry simulated — a full ledger must never
be mistakable for a full disk. Partial runs keep their files. API keys live in
the hardware Keystore and a test asserts one never reaches a log or a report.

*Vendors can be compared.* You cannot tell in advance which generator reads a
prompt the way you meant, so a second pass against a different vendor adds a
take rather than overwriting the first, and choosing a take swaps the picture on
the cut.

**The producer's room.** Describe a film — ninety-six minutes, thriller,
festival finish — and the app breaks it down into scenes and shots, assigns a
tool to every department, schedules it, prices it, and then lays the shot list
into the timeline as clips of the right length with the prompt each one will be
generated from already attached. Budget and cut are the same object seen twice;
the budget cannot go stale against the film because it *is* the film.

*The breakdown is deterministic.* The same spec always yields the same thousand
shots, because a budget that changes every time you open it is not a budget. The
shot lengths vary like a real cut but are normalised against the runtime, so
they add up to the film you asked for — drawing each length independently and
subtracting as you go systematically loses the tail of the picture.

*Every department, not just picture.* Script, previs, photography, sound, QC,
finishing, delivery, storage, egress, the generations that failed and were
billed anyway, and the person who has to watch all of it. A department the rack
cannot staff is reported as a gap and the total is labelled a floor rather than
a quote — a budget that silently omits Photography is worse than no budget,
because it looks like an answer.

*Savings are measured, not claimed.* Each efficiency pass — draft ladder, shot
reuse, billing fit, QC gate, prompt cache — is priced by replanning the whole
film without it. The baseline is "best model for every job, nothing optimised",
so the headline saving is a number you can audit rather than one someone liked.

*Shot reuse is executable.* Coverage an editor would reuse anyway is served from
a render you already paid for, and the reused clip points at that render — so
one generation fills every clip sharing it, and the run asks for it once. Render
requests are keyed by asset rather than by clip for exactly this reason: a
request per clip would buy the same footage twice and bill for it twice.

*The advisor replans before it advises.* Every recommendation reports the real
delta from replanning the picture with the change applied, and states what
taking it costs you, because a saving with no tradeoff is a lie. One tap applies
it. It also names where the money actually is — which, on a realistic feature,
is human review rather than any vendor.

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

Still unported from the earlier Swift work: the FCPXML / EDL / OTIO exporters.
They are the cheapest high-value items left, since they are pure string output
and testable without a device.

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
| API keys at rest | `EncryptedSharedPreferences` over the hardware Keystore (`SecureKeyStore`), behind a small `KeyVault` interface so the generation path is testable without a device |
| Purchases | Play Billing (`billing-ktx`) |
| HTTP | OkHttp |
| Generated media | `filesDir`, `allowBackup="false"` |
| Privacy | Play Data safety form; keys never enter the project file or an export |

## A note on Maven rate limiting

Maven Central rate-limits by IP, and a shared build container hits it often.
When it does, it answers `429` — but for some requests it answers **HTTP 200
with a plain-text rate-limit notice as the body**. Gradle then caches that
notice where a POM should be and afterwards reports the artifact as simply
*missing*, which sends you looking for a dependency problem that does not exist
and which `--refresh-dependencies` does not clear.

`settings.gradle.kts` therefore lists Google's GCS mirror of Central ahead of
Central itself. If resolution still breaks in a way that makes no sense, the
cache is poisoned: `rm -rf ~/.gradle/caches/modules-2/metadata-*` discards the
resolution results while keeping the downloaded artifacts.

A failed resolve also leaves **stale** files in `build/test-results`, so delete
that directory before trusting a run that followed a failure.
