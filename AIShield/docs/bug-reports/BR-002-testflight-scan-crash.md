# BR-002: TestFlight build crashes during a scan

**Build:** 1.0.0 (2), TestFlight · **Device:** iPhone17,2, iOS 26.7.3 · **Fixed in:** build 3

## Symptom

The app quits before a scan finishes. Every scan, Release build only. Debug builds installed from Xcode passed all 135 device tests.

## Crash report

```
Exception Type:  EXC_CRASH (SIGABRT)
Thread 1 Crashed:
3   libswift_Concurrency  swift_Concurrency_fatalError
10  libswift_Concurrency  _swift_task_dealloc_specific
11  libswift_Concurrency  asyncLet_finish_after_task_completion
12  AIShield              specialized DNSWatchCheck.run() (DNSWatchCheck.swift:21)
14  AIShield              ScanEngine.execute(_:progress:) (ScanEngine.swift:108)
```

The Swift runtime aborted while freeing an `async let`'s storage on the task's stack allocator. The deallocation wasn't the most recent allocation, which is a fatal error. Line 21 is the call to `DNSDeepDiveRunner.observe`, inlined into the DNS watch. That function started 13 `async let`s, including a closure invoked on the spot, and awaited another async call (the DoH retry) while they were pending. Only the optimized build arranges the allocations in the order that fails.

## Fix

The app no longer uses `async let`. Every site (DNSDeepDiveRunner, DNSIntegrityCheck, HTTPTamperCheck, WatchedSitesCheck, InvestigatorToolbox) now uses `Started { … }` (Services/Started.swift). It's a Task started at once and awaited later, with cancellation passed through. Task storage is on the heap, not the parent task's stack, so this failure can't recur. The probes still run in parallel.

## Verified

Build 1.0.0 (3) from TestFlight on the same iPhone: scans complete with no crash.

## Lesson

Device tests ran Debug builds only. **Run a Release-configuration build on the phone before every TestFlight upload.** In Xcode: Edit Scheme → Run → Build Configuration → Release. Or archive and install it as an ad hoc build.
