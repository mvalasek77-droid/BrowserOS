import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var watcher: NetworkWatcher

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    scanButton
                    if let report = engine.latest {
                        FindingsList(report: report)
                    }
                }
                .padding()
            }
            .navigationTitle("AI Shield")
            .refreshable { await engine.runFullScan() }
        }
    }

    private var header: some View {
        let level = engine.latest?.assessment.level
        let color = level?.color ?? .gray
        return VStack(spacing: 12) {
            ScoreRing(value: engine.latest?.assessment.score ?? 0,
                      color: color,
                      symbol: level?.symbol ?? "shield")
            Text(level?.title ?? "Not scanned yet")
                .font(.title2.bold())
                .foregroundStyle(color)
            Text(level?.summary ?? "Run a scan to check this phone and the network it's on.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Label(watcher.interfaceDescription, systemImage: "antenna.radiowaves.left.and.right")
                if let date = engine.latest?.date {
                    Label(date.formatted(.relative(presentation: .named)), systemImage: "clock")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
    }

    private var scanButton: some View {
        Button {
            Task { await engine.runFullScan() }
        } label: {
            if engine.isScanning {
                VStack(spacing: 6) {
                    ProgressView(value: engine.progress)
                        .tint(.white)
                    Text(engine.currentStep.isEmpty ? "Scanning…" : "Checked \(engine.currentStep)")
                        .font(.caption)
                }
                .frame(maxWidth: .infinity)
            } else {
                Label("Scan now", systemImage: "waveform.path.ecg")
                    .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(engine.isScanning)
    }
}

struct FindingsList: View {
    var report: ScanReport

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach([FindingCategory.network, .device], id: \.self) { category in
                let items = report.findings(in: category)
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(category.rawValue, systemImage: category.symbol)
                            .font(.headline)
                        VStack(spacing: 0) {
                            ForEach(items) { finding in
                                NavigationLink(value: finding) {
                                    FindingRow(finding: finding)
                                }
                                .buttonStyle(.plain)
                                if finding.id != items.last?.id { Divider().padding(.leading, 44) }
                            }
                        }
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
        }
        .navigationDestination(for: Finding.self) { FindingDetailView(finding: $0) }
    }
}

struct FindingRow: View {
    var finding: Finding

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: finding.severity.symbol)
                .foregroundStyle(finding.severity.color)
                .font(.title3)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(finding.title).font(.subheadline.weight(.semibold))
                Text(finding.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(12)
        .contentShape(Rectangle())
    }
}

struct FindingDetailView: View {
    var finding: Finding

    var body: some View {
        List {
            Section {
                Label(finding.severity.label, systemImage: finding.severity.symbol)
                    .foregroundStyle(finding.severity.color)
                    .font(.headline)
                Text(finding.detail)
            }
            if let rec = finding.recommendation {
                Section("What to do") { Text(rec) }
            }
            if let ai = finding.aiContext {
                Section("Why it matters for AI-driven attacks") { Text(ai) }
            }
            Section("Check") {
                Text(finding.category.rawValue)
                Text(finding.id).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(finding.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
