import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var history: HistoryStore
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground(tint: history.reports.first?.assessment.level.color ?? .accentColor)
                if history.reports.isEmpty {
                    ContentUnavailableView("No Scans Yet", systemImage: "clock.arrow.circlepath",
                                           description: Text("Scans you run, and automatic ones when your network changes, appear here."))
                } else {
                    list
                }
            }
            .navigationTitle("History")
            .navigationDestination(for: ScanReport.self) { ReportDetailView(report: $0) }
            .navigationDestination(for: Finding.self) { FindingDetailView(finding: $0) }
            .toolbar {
                if !history.reports.isEmpty {
                    Button("Clear", role: .destructive) { confirmClear = true }
                }
            }
            .confirmationDialog("Delete all scan history?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Delete History", role: .destructive) {
                    withAnimation { history.clear() }
                }
            }
        }
    }

    private var list: some View {
        List {
            ForEach(groupedByDay, id: \.day) { group in
                Section {
                    ForEach(group.reports) { report in
                        NavigationLink(value: report) { HistoryRow(report: report) }
                            .listRowBackground(Rectangle().fill(.ultraThinMaterial))
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { group.reports[$0].id }
                        let global = IndexSet(history.reports.indices.filter { ids.contains(history.reports[$0].id) })
                        withAnimation { history.delete(at: global) }
                    }
                } header: {
                    Text(group.day.formatted(.dateTime.weekday(.wide).month().day()))
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var groupedByDay: [(day: Date, reports: [ScanReport])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: history.reports) { calendar.startOfDay(for: $0.date) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0] ?? []) }
    }
}

private struct HistoryRow: View {
    var report: ScanReport

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: report.assessment.level.symbol)
                .font(.title2)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(report.assessment.level.color)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(report.assessment.level.title).font(.subheadline.weight(.semibold))
                Text("\(report.kind.rawValue) · \(report.date.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if report.assessment.criticalCount > 0 { badge(report.assessment.criticalCount, .red) }
            if report.assessment.warningCount > 0 { badge(report.assessment.warningCount, .orange) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(report.assessment.criticalCount) critical, \(report.assessment.warningCount) warnings")
    }

    private func badge(_ n: Int, _ color: Color) -> some View {
        Text("\(n)")
            .font(.caption.bold().monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.gradient, in: Capsule())
            .accessibilityHidden(true)
    }
}

private struct ReportDetailView: View {
    var report: ScanReport

    var body: some View {
        ZStack {
            AmbientBackground(tint: report.assessment.level.color)
            ScrollView {
                VStack(spacing: Metrics.spacing) {
                    HStack(spacing: 16) {
                        ScoreRing(value: report.assessment.protectionScore, color: report.assessment.level.color,
                                  symbol: report.assessment.level.symbol, size: 72, accessibilityName: "Protection score")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(report.assessment.level.title).font(.title3.bold())
                                .foregroundStyle(report.assessment.level.color)
                            Text("\(report.kind.rawValue) · \(report.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(18)
                    .glassSurface(tint: report.assessment.level.color.opacity(0.12))

                    ScanSummaryCard(report: report)
                    SummaryChips(report: report)
                    FindingsList(report: report)
                }
                .padding()
            }
        }
        .navigationTitle("Scan Report")
        .navigationBarTitleDisplayMode(.inline)
    }
}
