import Foundation

/// Two-pass confirmation for critical results. Network glitches (a Wi-Fi handoff, a
/// sign-in page appearing mid-scan) can produce one-off alarming results, so any check
/// that reports something critical is run again; only results that reproduce stay critical.
enum FindingConfirmation {
    static let confirmedNote = " Confirmed by a second, independent test."
    static let unconfirmedNote = " This appeared once but not on an immediate re-test, so it may have been a passing glitch. Scan again to be sure."

    /// Merges the first and second runs of the same check.
    static func reconcile(first: [Finding], second: [Finding]) -> [Finding] {
        let secondCritical = Set(second.filter { $0.severity == .critical }.map(\.id))
        var out: [Finding] = first.map { f in
            guard f.severity == .critical else { return f }
            var g = f
            if secondCritical.contains(f.id) {
                g.detail += confirmedNote
            } else {
                g.severity = .warning
                g.title = "Possible: " + f.title
                g.detail += unconfirmedNote
            }
            return g
        }
        // A critical result that only the re-test saw is equally unconfirmed.
        let firstIDs = Set(first.map(\.id))
        for f in second where f.severity == .critical && !firstIDs.contains(f.id) {
            var g = f
            g.severity = .warning
            g.title = "Possible: " + f.title
            g.detail += unconfirmedNote
            out.append(g)
        }
        // The first run's pass finding for this check is no longer true if anything was kept.
        if out.contains(where: { $0.severity >= .warning }) {
            out.removeAll { $0.severity == .pass }
        }
        return out
    }
}
