# Consuming the shared engine from iOS

The engine compiles to a static XCFramework that the Xcode project links like
any other binary dependency. Nothing in it is Android-specific; `commonMain` has
no dependency on either platform's SDK.

> **Not yet verified on a Mac.** Everything below is derived from the Kotlin
> Multiplatform contract and from the module as it is configured, and the Gradle
> side is confirmed (`assembleCinemaEngineXCFramework` exists and the three iOS
> targets configure). The Swift side has never been compiled — there is no Swift
> toolchain in the environment this was written in. Treat the snippets as a
> starting point to compile and correct, not as tested code.

## Build the framework

On macOS, with Xcode installed:

```bash
cd CinemaComposerAndroid
./gradlew :engine:assembleCinemaEngineReleaseXCFramework
# → engine/build/XCFrameworks/release/CinemaEngine.xcframework
```

Apple targets are **host-gated**: Kotlin/Native cannot link them anywhere but
macOS, so on Linux and in CI only the JVM target exists and the iOS tasks are
absent. That is deliberate — declaring them unconditionally breaks
`:engine:jvmTest` everywhere else. Force them on with `-Pccp.appleTargets=true`
if you ever have a cross-toolchain.

## Link it

Either drag `CinemaEngine.xcframework` into the target's *Frameworks, Libraries,
and Embedded Content* and set it to **Do Not Embed** (it is static), or let
Gradle build it as part of the Xcode build with a run-script phase:

```sh
cd "$SRCROOT/../CinemaComposerAndroid"
./gradlew :engine:embedAndSignAppleFrameworkForXcode
```

`embedAndSignAppleFrameworkForXcode` reads Xcode's own environment variables, so
it picks the right architecture and configuration automatically. Put the phase
before *Compile Sources*.

Then `import CinemaEngine`.

## What the engine gives you

```swift
import CinemaEngine

// Application Support, not Documents: generated footage is reproducible and
// should not go into the user's iCloud backup.
let root = try FileManager.default.url(
    for: .applicationSupportDirectory, in: .userDomainMask,
    appropriateFor: nil, create: true
).appendingPathComponent("Renders", isDirectory: true)

let store  = MediaStore(rootPath: root.path)
let client = RenderClient(mediaStore: store)

do {
    let output = try await client.render(tool: tool, target: target, apiKey: key)
    if let urlString = output.localUrl, let url = URL(string: urlString) {
        // A real file on disk, ready for AVAsset.
    }
} catch let error as NSError {
    // See "Errors" below.
}
```

`MediaStore` takes a **path string**, not an okio `Path`. okio and Ktor are
implementation details and are not exported into the framework's headers, so
Swift never sees them.

## Four interop details that will bite

**1. Kotlin default arguments do not cross into Swift.** `VendorTool` has
thirteen parameters, eleven of them defaulted in Kotlin, and Swift's generated
initialiser requires *all* of them. Either write a small Swift factory, or add a
Kotlin factory function to the engine and call that instead. This is the main
ergonomic cost of B and it is worth deciding deliberately rather than
discovering it halfway through the rewiring.

**2. Errors arrive as `NSError`, not as a Swift `Error` enum.** A Kotlin
exception bridges into the `KotlinException` domain with the throwable itself in
`userInfo`:

```swift
catch let error as NSError {
    if let render = error.userInfo["KotlinException"] as? RenderError {
        if render.isRetryable { /* back off and try again */ }
        if render is RenderErrorJobFailed { /* the vendor refused; do not bill again */ }
    }
}
```

Only functions marked `@Throws` in Kotlin bridge this way. Everything that can
refuse is annotated — the eleven timeline edits and `render` — because an
unannotated Kotlin exception does not become a Swift error, it **terminates the
process**. If you add a throwing function to the engine, annotate it, or a
locked clip will crash the app.

**3. The timeline is immutable; every edit returns a new one.** Kotlin's
`copy()` is exported as `doCopy()`. In SwiftUI this is an advantage — hold the
timeline in `@Published` and assignment is the update — and undo is a stack of
previous values rather than a snapshot mechanism:

```swift
@Published private(set) var timeline: MagneticTimeline
private var undoStack: [MagneticTimeline] = []

func blade(_ itemId: String, at: RationalTime) throws {
    let next = try timeline.blade(itemId: itemId, at: at)   // throws EditException
    undoStack.append(timeline)
    timeline = next
}
```

**4. Kotlin types are reference types in Swift.** `MagneticTimeline`,
`RationalTime` and `TimelineItem` arrive as classes, not structs, so they have
reference identity and do not participate in SwiftUI's value-diffing.
`RationalTime` in particular is a value in every sense that matters and is now a
class in Swift; compare with `isEqual(_:)`, not `==` on identity. `Pair` becomes
`KotlinPair`, `Int`/`Long` become `KotlinInt`/`KotlinLong` when they appear
inside generics.

## Migrating the existing Swift engine

The iOS app currently has its own Swift engine, and it is **ahead** of the
Kotlin one: `Planner`, `BudgetEngine`, `BreakdownEngine`, `Advisor`, the FCPXML,
EDL and OTIO exporters, effects and colour are not ported yet. So this is not a
switch to flip.

Do it in this order, on a Mac, compiling at each step:

1. Link the framework and build. Nothing uses it yet; this only proves the link
   and the code signing.
2. Move `RationalTime` first. It is the smallest type with the widest reach and
   the one whose 16 tests already pass on the Kotlin side.
3. Move the render path (`RenderClient`, `MediaStore`), which has no SwiftUI
   surface and replaces the Swift `HTTPToolAdapter` wholesale.
4. Move `MagneticTimeline` last, since every editing view touches it, and expect
   the immutability change to be the bulk of the work: the Swift version mutates
   in place through `CutDocument`, the Kotlin one returns new values.
5. Only then port the remaining engine pieces to `commonMain`, deleting each
   Swift original as its Kotlin replacement passes the same assertions.

Keeping both engines alive during the move is the point: the Swift suite and the
Kotlin suite were written against the same assertions, so a disagreement shows
up as a failing test rather than as a bug in the field.
