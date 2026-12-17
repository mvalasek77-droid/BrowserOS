import SwiftUI
import UserNotifications

struct SettingsView: View {
    @AppStorage(AppSettings.alertsEnabled) private var alertsEnabled = true
    @AppStorage(AppSettings.monitorNetworkChanges) private var monitorNetworkChanges = true
    @AppStorage(AppSettings.backgroundScans) private var backgroundScans = true
    @AppStorage(AppSettings.vpnAnswer) private var vpnAnswer: String = ""

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    @EnvironmentObject private var ai: AISettings
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @EnvironmentObject private var engine: ScanEngine
    @State private var showingUltra = false
    /// Bumped whenever the VPN answer changes so the status row re-reads UserDefaults.
    @State private var statusRefresh = false

    private var vpnStatusText: String {
        _ = statusRefresh
        switch VPNAnswerFreshness.state(answer: VPNTrust.rememberedRaw, answeredAt: VPNTrust.answeredAt) {
        case .neverAnswered:
            return "Not asked yet"
        case .fresh(_, let age):
            let dayCount = max(0, Int(age / 86_400))
            if dayCount == 0 { return "Answered today" }
            let unit = dayCount == 1 ? "day" : "days"
            return "Answered \(dayCount) \(unit) ago"
        case .stale:
            return "Needs re-confirming"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        AISettingsView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: ai.active.symbol)
                                .foregroundStyle(ai.active.tint)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("AI Investigator")
                                Text(ai.active.isMaxRigor ? "Max · \(ai.active.displayName)" : ai.isUltraProtection ? "Ultra Protection · \(ai.active.displayName)" : "\(ai.active.displayName) · on-device")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    NavigationLink {
                        GuideView()
                    } label: {
                        Label("How AI Threat Scan Works", systemImage: "book.pages")
                    }
                    Link(destination: AppLinks.support) {
                        Label("Help & Support", systemImage: "questionmark.circle")
                    }
                    Link(destination: AppLinks.privacy) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }

                    if subscriptions.isUltra {
                        Link(destination: AppLinks.manageSubscriptions) {
                            LabeledContent {
                                Text(subscriptions.renewalDate.map { (subscriptions.willRenew ? "Renews " : "Ends ") + $0.formatted(date: .abbreviated, time: .omitted) } ?? "Active")
                            } label: {
                                Label("Manage \(subscriptions.tier.name) Subscription", systemImage: subscriptions.isMax ? "crown" : "sparkles")
                            }
                        }
                        if !subscriptions.isMax {
                            Button {
                                showingUltra = true
                            } label: {
                                Label("Upgrade to Max", systemImage: "crown")
                            }
                        }
                    } else {
                        Button {
                            showingUltra = true
                        } label: {
                            Label("Get Ultra or Max", systemImage: "sparkles")
                        }
                        Button("Restore Purchases") { Task { await subscriptions.restore() } }
                    }
                } footer: {
                    Text("Free: 9 attack tests on every scan, the message checker and Apple Intelligence investigations. Ultra (monthly): the full banking sweep, DNS Deep Dive and password breach check, plus Claude, ChatGPT, Gemini, Grok or Apex AI investigators (your provider bills AI usage, about $0.10–$1 per investigation with Claude). Max (monthly): watched sites, the full audit and Claude Fable investigating with obsessive rigor (usually $0.50–$4 per investigation).")
                }

                Section {
                    NavigationLink { TierTestsView() } label: {
                        Label("What Each Plan Tests", systemImage: "list.bullet.clipboard")
                    }
                    testLink(TierTests.dnsDeepDive) { DNSDeepDiveView() }
                    testLink(TierTests.passwordCheck) { PasswordBreachView() }
                    testLink(TierTests.watchedSites) { WatchedSitesView() }
                    testLink(TierTests.fullAudit) { FullAuditView() }
                } header: {
                    Text("Tests")
                } footer: {
                    Text("Every scan runs the free tests automatically. Ultra adds the full banking sweep, the DNS Deep Dive and the password breach check; Max adds watched sites and the full audit.")
                }

                Section {
                    Picker(selection: $vpnAnswer) {
                        Text("Not asked yet").tag("")
                        Text("It's mine").tag(VPNAnswer.mine.rawValue)
                        Text("I don't know it").tag(VPNAnswer.notMine.rawValue)
                    } label: {
                        Label("The VPN on this iPhone", systemImage: "network.badge.shield.half.filled")
                    }
                    .onChange(of: vpnAnswer) { _, newValue in
                        // Picking here is an answer: stamp it so the expiry clock starts.
                        if let answer = VPNAnswer(rawValue: newValue) {
                            VPNTrust.record(answer)
                        } else {
                            VPNTrust.reset()
                        }
                        statusRefresh.toggle()
                    }

                    LabeledContent("Answer") {
                        Text(vpnStatusText)
                            .foregroundStyle(VPNTrust.needsReconfirm ? .orange : .secondary)
                    }

                    Button("Ask me about the VPN again", systemImage: "arrow.counterclockwise") {
                        vpnAnswer = ""
                        VPNTrust.reset()
                        statusRefresh.toggle()
                        Task { await engine.resetVPNAnswer() }
                    }
                    .disabled(engine.isScanning)
                } header: {
                    Text("VPN")
                } footer: {
                    Text("VPNs like ExpressVPN, NordVPN and Mullvad send DNS through their own servers, which looks like interception. If the VPN is yours, those results are marked as expected while it's on. Answers expire after \(VPNAnswerFreshness.days) days so an old answer never hides what a new network is doing; the question then comes back. Forged certificates and redirected sites are always reported.")
                }

                Section {
                    Toggle(isOn: $monitorNetworkChanges) {
                        Label("Rescan when network changes", systemImage: "arrow.triangle.2.circlepath")
                    }
                    Toggle(isOn: $backgroundScans) {
                        Label("Background checks", systemImage: "moon.stars")
                    }
                        .onChange(of: backgroundScans) { _, _ in BackgroundScanner.schedule() }
                    Toggle(isOn: $alertsEnabled) {
                        Label("Alert me about new threats", systemImage: "bell.badge")
                    }
                    if alertsEnabled { AlertStatusRow() }
                } header: {
                    Text("Monitoring")
                } footer: {
                    Text("Rescans on network changes run while AI Threat Scan is open. Background checks run when iOS allows, usually every few hours, and stop if you swipe the app away. Alerts cover new warnings and possible attacks.")
                }

                Section("What AI Threat Scan checks") {
                    explainer("HTTPS interception", "lock.trianglebadge.exclamationmark",
                              "Checks certificates for Google, Apple, Microsoft, GitHub and six randomly chosen banking, email and payment sites: real authority, public transparency logs, legitimate lifetime, and no single authority signing everyone.")
                    explainer("Connection relay", "arrow.left.arrow.right.circle",
                              "Compares both ends of a secure test connection to catch a middleman that decrypts and relays traffic, even with a trusted certificate.")
                    explainer("DNS hijacking", "point.3.connected.trianglepath.dotted",
                              "Compares your network's DNS answers with fixed addresses and encrypted DNS, checks made-up domains aren't answered, and detects DNS requests being intercepted on the way.")
                    explainer("DNS watch", "eye",
                              "Remembers who handles DNS on each network you use and warns you if that changes, even when every answer still looks right. A change for the worse stays flagged until you confirm you made it.")
                    explainer("Traffic redirection", "arrow.triangle.branch",
                              "Looks for proxies, proxy scripts and VPN tunnels set on the device.")
                    explainer("Content injection", "chevron.left.forwardslash.chevron.right",
                              "Fetches fixed test pages from Apple and Google to see if the network rewrites them.")
                    explainer("Device compromise", "iphone.gen3.radiowaves.left.and.right",
                              "Rootful and rootless jailbreaks, broken sandbox, injected hooking libraries, SSH and Frida servers, a tampered copy of this app, passcode, iOS version and Lockdown Mode.")
                    explainer("Confirmation", "checkmark.seal",
                              "Critical network results are re-tested automatically; only problems that repeat are reported as critical.")
                    explainer("Scam messages", "text.bubble",
                              "On-device scoring of pasted messages and links for AI-written phishing, voice-clone and deepfake scam scripts.")
                }

                Section("Limits") {
                    Text("iOS doesn't let apps inspect other apps, read call audio, list installed profiles or capture traffic. AI Threat Scan detects the observable traces an attack leaves on the network and device; a clean result is reassurance, not a guarantee. Nothing you scan is sent anywhere unless you turn on a cloud AI provider, and then only the cases you investigate. AI verdicts can be wrong.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    NavigationLink { TermsSettingsView() } label: {
                        Label("Terms & Limitations", systemImage: "doc.text.magnifyingglass")
                    }
                }

                Section {
                    Button("Show Tutorial Again") { hasCompletedOnboarding = false }
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AmbientBackground(tint: .accentColor))
            .navigationTitle("Settings")
            .sheet(isPresented: $showingUltra) { UltraPaywallView() }
            .sensoryFeedback(.selection, trigger: [alertsEnabled, monitorNetworkChanges, backgroundScans])
        }
    }

    private func testLink<Destination: View>(_ name: String, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        let test = TierTests.named(name)
        return NavigationLink(destination: destination) {
            HStack {
                Label(test.name, systemImage: test.symbol)
                Spacer()
                if test.tier > subscriptions.tier {
                    Text(test.tier.name.uppercased())
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(test.tier == .max ? .purple : .orange)
                }
            }
        }
    }

    private func explainer(_ title: String, _ symbol: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold))
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// Whether alerts can actually reach the customer, with a way to fix it and a test alert.
/// The toggle above alone can't tell: iOS permission may never have been given, or was turned off.
private struct AlertStatusRow: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var status: UNAuthorizationStatus?
    @State private var testResult: String?

    var body: some View {
        Group {
            switch status {
            case .none:
                ProgressView()
            case .notDetermined?:
                Button("Turn On Alerts", systemImage: "bell") {
                    Task {
                        _ = await AlertService.shared.requestAuthorization()
                        await refresh()
                    }
                }
                .accessibilityIdentifier("alerts.turnOn")
            case .denied?:
                VStack(alignment: .leading, spacing: 6) {
                    Label("Alerts are blocked in iOS Settings", systemImage: "bell.slash")
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("alerts.blocked")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 6) {
                    Label("Alerts are on", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("alerts.on")
                    Button("Send Test Alert", systemImage: "bell.and.waves.left.and.right") {
                        Task {
                            testResult = await AlertService.shared.sendTestAlert()
                                ? "Sent. It should appear at the top of the screen."
                                : "iOS didn't accept the alert. Check Settings > Notifications > AI Threat Scan."
                        }
                    }
                    .accessibilityIdentifier("alerts.test")
                    if let testResult { Text(testResult).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .task { await refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refresh() } }
        }
    }

    private func refresh() async {
        status = await AlertService.shared.authorizationStatus()
    }
}
