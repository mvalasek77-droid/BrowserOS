import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var history: HistoryStore
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Group {
                if history.reports.isEmpty {
                    ContentUnavailableView("No scans yet", systemImage: "clock",
                                           description: Text("Scans you run, plus automatic ones when your network changes, appear here."))
                } else {
                    List(history.reports) { report in
                        NavigationLink(value: report) {
                            HStack(spacing: 12) {
                                Image(systemName: report.assessment.level.symbol)
                                    .foregroundStyle(report.assessment.level.color)
                                    .font(.title2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(report.assessment.level.title).font(.subheadline.weight(.semibold))
                                    Text("\(report.kind.rawValue) · \(report.date.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if report.assessment.criticalCount > 0 {
                                    badge(report.assessment.criticalCount, .red)
                                }
                                if report.assessment.warningCount > 0 {
                                    badge(report.assessment.warningCount, .orange)
                                }
                            }
                        }
                    }
                    .navigationDestination(for: ScanReport.self) { report in
                        ScrollView { FindingsList(report: report).padding() }
                            .navigationTitle(report.date.formatted(date: .abbreviated, time: .shortened))
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }
            }
            .navigationTitle("History")
            .toolbar {
                if !history.reports.isEmpty {
                    Button("Clear", role: .destructive) { confirmClear = true }
                }
            }
            .confirmationDialog("Delete all scan history?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Delete History", role: .destructive) { history.clear() }
            }
        }
    }

    private func badge(_ n: Int, _ color: Color) -> some View {
        Text("\(n)")
            .font(.caption.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color, in: Capsule())
    }
}
