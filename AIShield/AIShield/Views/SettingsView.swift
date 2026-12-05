import SwiftUI

struct SettingsView: View {
    @AppStorage(AppSettings.alertsEnabled) private var alertsEnabled = true
    @AppStorage(AppSettings.monitorNetworkChanges) private var monitorNetworkChanges = true
    @AppStorage(AppSettings.backgroundScans) private var backgroundScans = true

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    var body: some View {
        NavigationStack {
            Form {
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
                } header: {
                    Text("Monitoring")
                } footer: {
                    Text("iOS decides how often background checks run, usually every few hours.")
                }

                Section("What AI Shield checks") {
                    explainer("HTTPS interception", "lock.trianglebadge.exclamationmark",
                              "Connects to Google, Apple, Microsoft and GitHub and verifies their certificates come from the real authorities, not a proxy decrypting your traffic.")
                    explainer("DNS hijacking", "point.3.connected.trianglepath.dotted",
                              "Compares your network's DNS answers with fixed known addresses and with encrypted DNS, and checks that made-up domains aren't answered.")
                    explainer("Traffic redirection", "arrow.triangle.branch",
                              "Looks for proxies, proxy scripts and VPN tunnels set on the device.")
                    explainer("Content injection", "chevron.left.forwardslash.chevron.right",
                              "Fetches a page with fixed content to see if the network rewrites it.")
                    explainer("Device compromise", "iphone.gen3.radiowaves.left.and.right",
                              "Jailbreak artifacts, injected hooking libraries (Frida, Substrate), passcode and iOS version.")
                    explainer("Scam messages", "text.bubble",
                              "On-device scoring of pasted messages and links for AI-written phishing, voice-clone and deepfake scam scripts.")
                }

                Section("Limits") {
                    Text("iOS doesn't let apps inspect other apps, read call audio, list installed profiles or capture traffic. AI Shield detects the observable traces an attack leaves on the network and device; a clean result is reassurance, not a guarantee. Nothing you scan is sent anywhere.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button("Show Introduction Again") { hasCompletedOnboarding = false }
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AmbientBackground(tint: .accentColor))
            .navigationTitle("Settings")
            .sensoryFeedback(.selection, trigger: [alertsEnabled, monitorNetworkChanges, backgroundScans])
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
