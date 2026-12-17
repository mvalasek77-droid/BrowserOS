import Foundation
import SwiftUI
import os

/// Runs checks, publishes the latest report, keeps history and raises alerts.
@MainActor
final class ScanEngine: ObservableObject {
    @Published private(set) var latest: ScanReport?
    @Published private(set) var isScanning = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var currentStep: String = ""

    let history: HistoryStore
    private let log = Logger(subsystem: "com.aishield.app", category: "scan")

    nonisolated static let networkChecks: [any SecurityCheck] = [
        NetworkPathCheck(), TLSInterceptionCheck(), TLSTerminationCheck(), DNSIntegrityCheck(), DNSWatchCheck(), ProxyVPNCheck(), HTTPTamperCheck(), WatchedSitesCheck(),
    ]
    nonisolated static let deviceChecks: [any SecurityCheck] = [
        DeviceIntegrityCheck(), DeviceHygieneCheck(),
    ]

    init(history: HistoryStore) {
        self.history = history
        self.latest = history.reports.first
    }

    /// Picks up a newer report written by a background scan.
    func syncFromHistory() {
        if let newest = history.reports.first, newest.date > (latest?.date ?? .distantPast) {
            latest = newest
        }
    }

    func runFullScan() async {
        await run(kind: .full, checks: Self.networkChecks + Self.deviceChecks)
    }

    /// Max: every network and device check, watched sites and the DNS deep dive together.
    /// (The full banking sweep is already on for Max in every scan.)
    func runFullAudit() async {
        await run(kind: .full, checks: Self.networkChecks + Self.deviceChecks + [DNSDeepDiveCheck()])
    }

    /// Network-only rescan, used when the connection changes.
    func runNetworkScan() async {
        // Keep the device findings from the last full scan so the dashboard stays complete.
        await run(kind: .network, checks: Self.networkChecks)
    }

    private func run(kind: ScanReport.Kind, checks: [any SecurityCheck]) async {
        guard !isScanning else { return }
        isScanning = true
        progress = 0
        currentStep = "Starting…"
        defer { isScanning = false; currentStep = "" }

        let previous = latest
        let findings = await Self.execute(checks) { [weak self] done, total, name in
            Task { @MainActor in
                self?.progress = Double(done) / Double(total)
                self?.currentStep = name
            }
        }

        var all = findings
        if kind == .network, let previous {
            all += previous.findings(in: .device)
        }
        var scanned = ScanReport(kind: kind, findings: all)
        scanned.planTier = PlanTier.stored
        let report = VPNTrust.applyRemembered(to: scanned)
        log.info("\(kind.rawValue, privacy: .public) finished: \(report.assessment.level.title, privacy: .public), \(report.assessment.criticalCount) critical, \(report.assessment.warningCount) warnings")
        withAnimation(.smooth(duration: 0.5)) { latest = report }
        history.add(report)
        await AlertService.shared.notifyIfNeeded(new: report, previous: previous)
    }

    /// Records the user's answer to "Are you using a VPN?" for the latest scan. The answer is
    /// remembered for future scans only when a VPN tunnel was actually seen, so it attaches to
    /// that VPN rather than excusing DNS interception on networks without one. Remembered
    /// answers expire after `VPNAnswerFreshness.maxAge`; see `resetVPNAnswer()`.
    func answerVPNQuestion(_ answer: VPNAnswer) {
        guard let report = latest else { return }
        if VPNContext.tunnelDetected(report.findings), answer != .notSure {
            VPNTrust.record(answer)
        }
        let updated = report.applyingVPNAnswer(answer)
        withAnimation(.smooth(duration: 0.4)) { latest = updated }
        history.replace(updated)
        log.info("VPN answer \(answer.rawValue, privacy: .public) applied to latest scan")
    }

    /// Forgets the remembered VPN answer and immediately rescans, so VPN-shaped findings are
    /// judged again from scratch and the question comes back. A rescan is the only honest way
    /// to undo an answer: the stored report was already re-written with that answer applied.
    func resetVPNAnswer() async {
        VPNTrust.reset()
        log.info("VPN answer reset; rescanning without it")
        await runNetworkScan()
    }

    /// Runs checks concurrently. Usable off the main actor (background refresh).
    /// Any network check that reports something critical is re-run once after a short pause,
    /// and only reproducible results stay critical (see `FindingConfirmation`).
    nonisolated static func execute(_ checks: [any SecurityCheck],
                                    progress: (@Sendable (Int, Int, String) -> Void)? = nil) async -> [Finding] {
        let firstPass = await withTaskGroup(of: (Int, [Finding]).self) { group in
            for (index, check) in checks.enumerated() {
                group.addTask { (index, await check.run()) }
            }
            var results = [[Finding]](repeating: [], count: checks.count)
            var done = 0
            for await (index, findings) in group {
                done += 1
                progress?(done, checks.count, checks[index].name)
                results[index] = findings
            }
            return results
        }

        let suspicious = checks.indices.filter { i in
            checks[i].category == .network && firstPass[i].contains { $0.severity == .critical }
        }
        guard !suspicious.isEmpty else { return firstPass.flatMap { $0 } }

        progress?(checks.count, checks.count, "Confirming what we found")
        try? await Task.sleep(for: .seconds(2))
        let confirmed = await withTaskGroup(of: (Int, [Finding]).self) { group in
            for i in suspicious {
                group.addTask { (i, FindingConfirmation.reconcile(first: firstPass[i], second: await checks[i].confirm(after: firstPass[i]))) }
            }
            var out: [Int: [Finding]] = [:]
            for await (i, findings) in group { out[i] = findings }
            return out
        }
        return checks.indices.flatMap { confirmed[$0] ?? firstPass[$0] }
    }
}
