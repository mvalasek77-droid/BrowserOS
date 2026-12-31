import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var watcher: NetworkWatcher
    @EnvironmentObject private var router: AppRouter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 168
    @EnvironmentObject private var ai: AISettings
    @EnvironmentObject private var history: HistoryStore
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @State private var investigating: ScanReport?
    @AppStorage("tip.guideDismissed") private var guideTipDismissed = false
    @StateObject private var investigator = Investigator()

    private var level: ThreatLevel? { engine.latest?.assessment.level }
    private var tint: Color { engine.isScanning ? .accentColor : (level?.color ?? .accentColor) }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground(tint: tint)
                ScrollView {
                    VStack(spacing: Metrics.spacing + 4) {
                        hero
                        if let report = engine.latest, !engine.isScanning {
                            // Ask when a VPN could explain what we saw, and again once a
                            // remembered answer has expired (`VPNTrust.needsReconfirm`).
                            if VPNContext.shouldAsk(report)
                                || (VPNTrust.needsReconfirm && VPNContext.tunnelDetected(report.findings)) {
                                VPNQuestionCard(report: report)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                            ScanSummaryCard(report: report)
                                .id(report.id)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            SummaryChips(report: report)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            if report.assessment.level != .secure {
                                investigateCard(report)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        if !guideTipDismissed {
                            guideTip.transition(.opacity.combined(with: .scale(scale: 0.95)))
                        }
                        messageCard
                        if let report = engine.latest {
                            FindingsList(report: report)
                                .opacity(engine.isScanning ? 0.45 : 1)
                                .allowsHitTesting(!engine.isScanning)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 32)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: engine.isScanning)
                }
                .scrollIndicators(.hidden)
                .refreshable { await userScan() }
            }
            .navigationTitle("AI Threat Scan")
            .navigationDestination(for: Finding.self) { FindingDetailView(finding: $0) }
            .sheet(item: $investigating) { report in
                ScanInvestigationSheet(report: report)
                    .environmentObject(investigator)
                    .presentationDetents([.medium, .large])
                    .presentationBackground(.ultraThinMaterial)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: engine.isScanning) { _, new in new }
        .sensoryFeedback(trigger: engine.latest?.id) { _, _ in
            switch engine.latest?.assessment.level {
            case .underAttack: return .error
            case .elevated: return .warning
            case .secure: return .success
            case nil: return nil
            }
        }
        .onChange(of: engine.latest?.id) { _, _ in
            guard let level = engine.latest?.assessment.level else { return }
            AccessibilityNotification.Announcement("Scan complete. \(level.title).").post()
        }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 14) {
            ScoreRing(value: engine.isScanning ? Int(engine.progress * 100) : (engine.latest?.assessment.protectionScore ?? 0),
                      color: tint,
                      symbol: engine.isScanning ? "waveform.path.ecg" : (level?.symbol ?? "shield"),
                      size: ringSize,
                      isActive: engine.isScanning,
                      accessibilityName: engine.isScanning ? "Scan progress" : "Protection score")
                .padding(.top, 8)

            VStack(spacing: 6) {
                Text(engine.isScanning ? "Scanning…" : (level?.title ?? "Not scanned yet"))
                    .font(.title2.bold())
                    .foregroundStyle(engine.isScanning ? Color.primary : tint)
                    .contentTransition(.opacity)
                Text(engine.isScanning
                     ? (engine.currentStep.isEmpty ? "Checking network and device" : "Checked \(engine.currentStep.lowercased())")
                     : (level?.summary ?? "Run a scan to check this iPhone and the network it's on."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
                    .frame(minHeight: 40, alignment: .top)
            }

            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    chip(watcher.interfaceDescription, symbol: "antenna.radiowaves.left.and.right")
                    if let date = engine.latest?.date {
                        TimelineView(.periodic(from: .now, by: 30)) { _ in
                            chip(date.formatted(.relative(presentation: .named)), symbol: "clock")
                        }
                    }
                }
            }

            Button {
                Task { await userScan() }
            } label: {
                Label(engine.isScanning ? "Scanning" : "Scan Now",
                      systemImage: engine.isScanning ? "hourglass" : "dot.radiowaves.left.and.right")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .contentTransition(.symbolEffect(.replace))
            }
            .primaryGlassButton(tint: tint)
            .controlSize(.large)
            .disabled(engine.isScanning)
            .accessibilityHint("Checks HTTPS, DNS, proxies, injected content and device integrity")
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .glassSurface(tint: tint.opacity(0.12))
    }

    private func chip(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassCapsule()
    }

    private var guideTip: some View {
        HStack(spacing: 14) {
            NavigationLink {
                GuideView()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "book.pages.fill")
                        .font(.title2)
                        .foregroundStyle(.blue)
                        .frame(width: 44, height: 44)
                        .glassSurface(cornerRadius: 14, tint: .blue.opacity(0.2))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("New to AI Threat Scan?").font(.subheadline.weight(.semibold))
                        Text("Take the tour: scores, scam checks, the AI investigator and Ultra")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            Button {
                withAnimation(.smooth) { guideTipDismissed = true }
            } label: {
                Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("Dismiss tour suggestion")
        }
        .padding(14)
        .glassSurface(cornerRadius: Metrics.rowRadius, tint: .blue.opacity(0.08))
    }

    /// A scan the user started. On Max, a critical result opens an investigation straight away,
    /// so the most rigorous model is already confirming the attack while the user reads the summary.
    /// Background scans never do this: they can't spend the customer's money unattended.
    private func userScan() async {
        await engine.runFullScan()
        guard let report = engine.latest, report.assessment.level == .underAttack,
              subscriptions.isMax, ai.autoInvestigateAttacks,
              ai.active.isMaxRigor, ai.isReady(ai.active),
              investigating == nil else { return }
        investigator.reset()
        investigating = report
        investigator.start(.scan(report), settings: ai, history: history)
    }

    private func investigateCard(_ report: ScanReport) -> some View {
        Button {
            investigator.reset()
            investigating = report
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(ai.active.tint)
                    .frame(width: 44, height: 44)
                    .glassSurface(cornerRadius: 14, tint: ai.active.tint.opacity(0.2))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Is this a real attack?").font(.subheadline.weight(.semibold))
                    Text("\(ai.active.displayName) will re-check, compare history and explain")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .glassSurface(cornerRadius: Metrics.rowRadius, tint: report.assessment.level.color.opacity(0.10), interactive: true)
        .accessibilityHint("Opens an AI investigation of this scan")
    }

    private var messageCard: some View {
        Button {
            router.tab = .message
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "text.bubble.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.purple)
                    .frame(width: 44, height: 44)
                    .glassSurface(cornerRadius: 14, tint: .purple.opacity(0.2))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Got a suspicious message?").font(.subheadline.weight(.semibold))
                    Text("Check it for AI-written phishing and voice-clone scams")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .glassSurface(cornerRadius: Metrics.rowRadius, interactive: true)
    }
}

// MARK: - Summary chips

struct SummaryChips: View {
    var report: ScanReport

    var body: some View {
        let passed = report.findings.filter { $0.severity == .pass }.count
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                tile(report.assessment.criticalCount, "Critical", .critical)
                tile(report.assessment.warningCount, "Warnings", .warning)
                tile(passed, "Passed", .pass)
            }
        }
    }

    private func tile(_ n: Int, _ label: String, _ severity: Severity) -> some View {
        VStack(spacing: 4) {
            Text("\(n)")
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(n > 0 || severity == .pass ? severity.color : .secondary)
                .contentTransition(.numericText(value: Double(n)))
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .glassSurface(cornerRadius: Metrics.rowRadius, tint: n > 0 && severity != .pass ? severity.color.opacity(0.15) : nil)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Findings

struct FindingsList: View {
    var report: ScanReport

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            ForEach([FindingCategory.network, .device], id: \.self) { category in
                let items = report.findings(in: category)
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: category.rawValue, symbol: category.symbol,
                                      trailing: issueSummary(items))
                        VStack(spacing: 0) {
                            ForEach(items) { finding in
                                NavigationLink(value: finding) {
                                    FindingRow(finding: finding)
                                }
                                .buttonStyle(PressableStyle())
                                if finding.id != items.last?.id {
                                    Divider().padding(.leading, 56)
                                }
                            }
                        }
                        .glassSurface(cornerRadius: Metrics.rowRadius)
                    }
                }
            }
        }
    }

    private func issueSummary(_ items: [Finding]) -> String {
        let issues = items.filter { $0.severity >= .warning }.count
        return issues == 0 ? "All clear" : "\(issues) issue\(issues == 1 ? "" : "s")"
    }
}

struct FindingRow: View {
    var finding: Finding

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: finding.severity.symbol)
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(finding.severity.color)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(finding.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text(finding.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(finding.severity.label): \(finding.title)")
        .accessibilityValue(finding.detail)
        .accessibilityHint("Shows details and what to do")
    }
}

/// Subtle scale-and-dim on press, the way system glass controls respond.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

// MARK: - Detail

struct FindingDetailView: View {
    var finding: Finding

    var body: some View {
        ZStack {
            AmbientBackground(tint: finding.severity.color)
            ScrollView {
                VStack(spacing: Metrics.spacing) {
                    header
                    if let rec = finding.recommendation {
                        block("What to do", symbol: "checklist", text: rec)
                    }
                    if let ai = finding.aiContext {
                        block("Why it matters for AI-driven attacks", symbol: "brain", text: ai)
                    }
                    if finding.id == DNSWatch.findingID + ".changed" {
                        DNSChangeConfirmation()
                    }
                    if finding.id.hasPrefix(CertificateHeuristics.checkID + ".unexpected.") {
                        CertificateChangeConfirmation(host: String(finding.id.dropFirst((CertificateHeuristics.checkID + ".unexpected.").count)))
                    }
                    if finding.id.hasPrefix("network.dns") || finding.id.hasPrefix(DNSWatch.findingID) {
                        NavigationLink {
                            DNSDeepDiveView()
                        } label: {
                            Label("Deep dive into your DNS", systemImage: "magnifyingglass").frame(maxWidth: .infinity)
                        }
                        .primaryGlassButton()
                        .controlSize(.large)
                    }
                    block("Check", symbol: finding.category.symbol, text: "\(finding.category.rawValue) · \(finding.id)")
                }
                .padding()
            }
        }
        .navigationTitle(finding.severity.label)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            HStack(spacing: 14) {
                Image(systemName: finding.severity.symbol)
                    .font(.system(size: 34, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(finding.severity.color)
                    .symbolEffect(.bounce, options: .nonRepeating, value: finding.id)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(finding.severity.label.uppercased())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(finding.severity.color)
                    Text(finding.title).font(.title3.bold())
                }
            }
            Text(finding.detail).font(.body)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(tint: finding.severity.color.opacity(0.12))
    }

    private func block(_ title: String, symbol: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).font(.body).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.rowRadius)
    }
}

/// Lets the user accept a site's new certificate authority (the site switched authorities, or a
/// work or school device inspects traffic). Only that site with that exact root is excused.
struct CertificateChangeConfirmation: View {
    let host: String
    @EnvironmentObject private var engine: ScanEngine
    @Environment(\.dismiss) private var dismiss
    @State private var confirmed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Is this change expected?", systemImage: "person.fill.questionmark").font(.headline)
            Text("For example: \(host) announced a new certificate authority, or this iPhone is managed by your work or school. If so, AI Threat Scan will accept this authority for \(host) only. If the certificate for \(host) ever changes to a different authority, you'll be warned again. If you're not sure, leave this warning in place.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button {
                guard CertificateAuthorityStore.acceptLastSeen(for: host) else { return }
                confirmed = true
                Task {
                    await engine.runNetworkScan()
                    dismiss()
                }
            } label: {
                Label(confirmed ? "Re-checking…" : "This change is expected", systemImage: confirmed ? "hourglass" : "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .secondaryGlassButton()
            .disabled(confirmed || CertificateAuthorityStore.lastSeenRoot(for: host) == nil)
            .accessibilityIdentifier("certificate.expected")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.rowRadius)
    }
}

/// Lets the user adopt a DNS change they made themselves (new router settings, a DNS app).
struct DNSChangeConfirmation: View {
    @EnvironmentObject private var engine: ScanEngine
    @Environment(\.dismiss) private var dismiss
    @State private var confirmed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Did you make this change?", systemImage: "person.fill.questionmark").font(.headline)
            Text("For example: you changed your router's DNS, your provider upgraded your router, or you turned on iCloud Private Relay or a DNS app. If so, AI Threat Scan will treat the new setup as normal. If not, leave this warning in place: it will stay until you confirm.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button {
                DNSProfileStore.acceptPendingChanges()
                confirmed = true
                Task {
                    await engine.runNetworkScan()
                    dismiss()
                }
            } label: {
                Label(confirmed ? "Re-checking…" : "I made this change", systemImage: confirmed ? "hourglass" : "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .secondaryGlassButton()
            .disabled(confirmed)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.rowRadius)
    }
}
