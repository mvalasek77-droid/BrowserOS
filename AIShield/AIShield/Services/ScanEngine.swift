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
        NetworkPathCheck(), TLSInterceptionCheck(), DNSIntegrityCheck(), ProxyVPNCheck(), HTTPTamperCheck(),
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
        let report = ScanReport(kind: kind, findings: all)
        log.info("\(kind.rawValue, privacy: .public) finished: \(report.assessment.level.title, privacy: .public), \(report.assessment.criticalCount) critical, \(report.assessment.warningCount) warnings")
        withAnimation(.smooth(duration: 0.5)) { latest = report }
        history.add(report)
        await AlertService.shared.notifyIfNeeded(new: report, previous: previous)
    }

    /// Runs checks concurrently. Usable off the main actor (background refresh).
    nonisolated static func execute(_ checks: [any SecurityCheck],
                                    progress: (@Sendable (Int, Int, String) -> Void)? = nil) async -> [Finding] {
        await withTaskGroup(of: (String, [Finding]).self) { group in
            for check in checks {
                group.addTask { (check.name, await check.run()) }
            }
            var all: [Finding] = []
            var done = 0
            for await (name, findings) in group {
                done += 1
                progress?(done, checks.count, name)
                all += findings
            }
            return all
        }
    }
}
