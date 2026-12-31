import Foundation

/// Keeps the last 50 scan reports as JSON in Application Support.
@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var reports: [ScanReport] = []
    private let url: URL
    private let limit = 50

    init(filename: String = "scan-history.json") {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent(filename)
        load()
    }

    func add(_ report: ScanReport) {
        reports.insert(report, at: 0)
        if reports.count > limit { reports.removeLast(reports.count - limit) }
        save()
    }

    /// Replaces a stored report with an updated version of itself (same id).
    func replace(_ report: ScanReport) {
        guard let i = reports.firstIndex(where: { $0.id == report.id }) else { return }
        reports[i] = report
        save()
    }

    func delete(at offsets: IndexSet) {
        reports.remove(atOffsets: offsets)
        save()
    }

    func clear() {
        reports = []
        save()
    }

    /// Re-reads the file, picking up reports written by background scans.
    func reload() { load() }

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        reports = (try? decoder.decode([ScanReport].self, from: data)) ?? []
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(reports) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}
