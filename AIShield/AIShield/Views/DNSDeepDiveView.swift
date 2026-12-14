import SwiftUI

/// Runs the DNS deep dive and explains, in plain language, who answers this phone's
/// lookups, whether other DNS services can be reached, and whether the answers are honest.
struct DNSDeepDiveView: View {
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @State private var report: DNSDeepDiveReport?
    @State private var running = false
    @State private var step = ""
    @State private var forgetConfirm = false

    var body: some View {
        ZStack {
            AmbientBackground(tint: tint)
            ScrollView {
                VStack(spacing: Metrics.spacing) {
                    if !subscriptions.isUltra {
                        PlanLockedView(test: TierTests.named(TierTests.dnsDeepDive))
                        Text("Free scans still run the DNS hijacking test and DNS watch every time.")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else if let report {
                        verdictCard(report)
                        if !report.actions.isEmpty { actionsCard(report.actions) }
                        ForEach(report.sections) { section($0) }
                        Button {
                            Task { await run() }
                        } label: {
                            Label("Run again", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                        }
                        .secondaryGlassButton()
                        .controlSize(.large)
                        .disabled(running)
                        Text("Results describe the network you're on right now. Switch between Wi-Fi and cellular, or turn a VPN on or off, and run again to compare.")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else {
                        intro
                    }
                    Text("**DNS watch** runs a lighter version of this in every scan and warns you if a network's DNS changes.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Forget remembered networks", role: .destructive) { forgetConfirm = true }
                        .font(.footnote)
                        .confirmationDialog("Forget every network's DNS history?", isPresented: $forgetConfirm, titleVisibility: .visible) {
                            Button("Forget networks", role: .destructive) { DNSProfileStore.reset() }
                        } message: {
                            Text("AI Threat Scan will learn each network again from your next scan.")
                        }
                }
                .padding()
            }
        }
        .navigationTitle("DNS Deep Dive")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var tint: Color {
        switch report?.verdict {
        case .tampering: return .red
        case .meddling: return .orange
        case .honest, .handledLocally: return .green
        default: return .blue
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("What is DNS?", systemImage: "signpost.right.and.left").font(.headline)
            Text("Every time an app opens a website, your iPhone first asks a DNS server for the site's address, like looking up a number in a phone book. Whoever answers can send you anywhere.")
                .foregroundStyle(.secondary)
            Text("The deep dive finds out who answers your lookups, whether apps can reach other DNS services, and checks the answers against sites that must prove who they are. It takes about 10 seconds and opens no web pages. iOS may ask to let AI Threat Scan connect to your local network: that lets it ask your router which DNS software it runs. Saying no is fine.")
                .foregroundStyle(.secondary)
            if running {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(step.isEmpty ? "Starting…" : step + "…").font(.callout)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            } else {
                Button {
                    Task { await run() }
                } label: {
                    Label("Start deep dive", systemImage: "magnifyingglass").frame(maxWidth: .infinity)
                }
                .primaryGlassButton()
                .controlSize(.large)
                .padding(.top, 6)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface()
    }

    private func verdictCard(_ r: DNSDeepDiveReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: symbol(r.verdict))
                    .font(.system(size: 34, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(r.headline).font(.title3.bold())
            }
            Text(r.explanation)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(tint: tint.opacity(0.12))
        .accessibilityElement(children: .combine)
    }

    private func actionsCard(_ actions: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("What you can do", systemImage: "checklist").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(actions, id: \.self) { action in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•")
                    Text(action).foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.rowRadius)
    }

    private func section(_ s: DNSDeepDiveReport.Section) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(s.title, systemImage: s.symbol).font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(s.rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: rowSymbol(row.status))
                        .foregroundStyle(rowColor(row.status))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.label).font(.subheadline.weight(.semibold))
                        Text(row.value).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.rowRadius)
    }

    private func symbol(_ v: DNSDeepDiveReport.Verdict) -> String {
        switch v {
        case .honest: return "checkmark.shield.fill"
        case .handledLocally: return "house.and.flag.fill"
        case .meddling: return "exclamationmark.triangle.fill"
        case .tampering: return "xmark.shield.fill"
        case .offline: return "wifi.slash"
        }
    }

    private func rowSymbol(_ s: DNSDeepDiveReport.Status) -> String {
        switch s {
        case .good: return "checkmark.circle.fill"
        case .bad: return "xmark.octagon.fill"
        case .neutral: return "info.circle"
        case .unknown: return "questionmark.circle"
        }
    }

    private func rowColor(_ s: DNSDeepDiveReport.Status) -> Color {
        switch s {
        case .good: return .green
        case .bad: return .red
        case .neutral: return .blue
        case .unknown: return .secondary
        }
    }

    private func run() async {
        running = true
        step = ""
        report = nil
        let result = await DNSDeepDiveRunner.run(askLocalServer: true) { text in
            Task { @MainActor in step = text }
        }
        withAnimation { report = result }
        running = false
    }
}
