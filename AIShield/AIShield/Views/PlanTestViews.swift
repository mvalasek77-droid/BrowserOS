import SwiftUI
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Ultra: checks a password against the Have I Been Pwned breach corpus with k-anonymity.
struct PasswordBreachView: View {
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @State private var password = ""
    @State private var checking = false
    @State private var result: (title: String, detail: String, safe: Bool)?
    @State private var failed = false

    var body: some View {
        ZStack {
            AmbientBackground(tint: result.map { $0.safe ? Color.green : Color.red } ?? Color.orange)
            ScrollView {
                VStack(spacing: Metrics.spacing) {
                    if subscriptions.isUltra { checker } else { PlanLockedView(test: TierTests.named(TierTests.passwordCheck)) }
                }
                .padding()
            }
        }
        .navigationTitle("Password Breach Check")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var checker: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Find out whether a password has leaked in a data breach.")
            Text("Your password never leaves this iPhone. AI Threat Scan turns it into a one-way fingerprint and sends only the first 5 of its 40 characters to Have I Been Pwned, which replies with every leaked fingerprint starting that way. The match happens here. Nothing is saved.")
                .font(.footnote).foregroundStyle(.secondary)
            SecureField("Password to check", text: $password)
                .textContentType(.password)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(12)
                .glassSurface(cornerRadius: 12)
                .onChange(of: password) { result = nil; failed = false }
            Button {
                Task { await check() }
            } label: {
                Group {
                    if checking { ProgressView() } else { Label("Check", systemImage: "key.viewfinder") }
                }
                .frame(maxWidth: .infinity)
            }
            .primaryGlassButton()
            .controlSize(.large)
            .disabled(password.isEmpty || checking)

            if let result {
                VStack(alignment: .leading, spacing: 6) {
                    Label(result.title, systemImage: result.safe ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(result.safe ? .green : .red)
                    Text(result.detail).font(.subheadline)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: 14, tint: (result.safe ? Color.green : .red).opacity(0.12))
            }
            if failed {
                Text("Couldn't reach the breach database. Check your connection and try again.")
                    .font(.footnote).foregroundStyle(.red)
            }
        }
        .padding(20)
        .glassSurface()
    }

    private func check() async {
        checking = true
        defer { checking = false }
        guard let digest = Self.sha1Hex(password), let parts = PwnedPasswords.split(sha1Hex: digest),
              let url = PwnedPasswords.rangeURL(prefix: parts.prefix) else { failed = true; return }
        var request = URLRequest(url: url)
        request.setValue("true", forHTTPHeaderField: "Add-Padding") // hides the response size too
        let session = Probe.makeSession(timeout: 10)
        defer { session.finishTasksAndInvalidate() }
        guard let reply = try? await session.data(for: request),
              (reply.1 as? HTTPURLResponse)?.statusCode == 200,
              let body = String(data: reply.0, encoding: .utf8) else { failed = true; return }
        withAnimation { result = PwnedPasswords.verdict(count: PwnedPasswords.count(suffix: parts.suffix, in: body)) }
    }

    static func sha1Hex(_ text: String) -> String? {
        #if canImport(CryptoKit)
        return Insecure.SHA1.hash(data: Data(text.utf8)).map { String(format: "%02X", $0) }.joined()
        #else
        return nil
        #endif
    }
}

/// Max: the user's own sites, verified in every scan.
struct WatchedSitesView: View {
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @State private var hosts = WatchedSitesStore.hosts
    @State private var entry = ""
    @State private var error: String?

    var body: some View {
        Group {
            if subscriptions.isMax {
                Form {
                    Section {
                        HStack {
                            TextField("mybank.com", text: $entry)
                                .keyboardType(.URL)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .onSubmit(add)
                            Button("Add", action: add).disabled(entry.isEmpty)
                        }
                        if let error { Text(error).font(.caption).foregroundStyle(.red) }
                    } header: {
                        Text("Add a site")
                    } footer: {
                        Text("Add the sites you sign in to most: your bank, work email, crypto exchange. Up to \(TierTests.maxWatchedSites). Every scan checks each one's certificate is genuine and its address matches encrypted DNS. Nothing about these sites leaves your iPhone except the checks themselves.")
                    }
                    Section("Watching (\(hosts.count) of \(TierTests.maxWatchedSites))") {
                        if hosts.isEmpty {
                            Text("No sites yet.").foregroundStyle(.secondary)
                        }
                        ForEach(hosts, id: \.self) { Label($0, systemImage: "binoculars") }
                            .onDelete { offsets in
                                hosts.remove(atOffsets: offsets)
                                WatchedSitesStore.hosts = hosts
                            }
                    }
                }
            } else {
                ZStack {
                    AmbientBackground(tint: .purple)
                    ScrollView { PlanLockedView(test: TierTests.named(TierTests.watchedSites)).padding() }
                }
            }
        }
        .navigationTitle("Watched Sites")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        let outcome = WatchedSites.adding(entry, to: hosts)
        error = outcome.error
        guard outcome.error == nil else { return }
        hosts = outcome.list
        WatchedSitesStore.hosts = hosts
        entry = ""
    }
}

/// Max: one tap runs everything.
struct FullAuditView: View {
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @EnvironmentObject private var engine: ScanEngine
    @Environment(\.dismiss) private var dismiss
    @State private var finished = false

    var body: some View {
        ZStack {
            AmbientBackground(tint: .purple)
            ScrollView {
                VStack(spacing: Metrics.spacing) {
                    if subscriptions.isMax { audit } else { PlanLockedView(test: TierTests.named(TierTests.fullAudit)) }
                }
                .padding()
            }
        }
        .navigationTitle("Full Audit")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var audit: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Runs everything at once:").font(.headline)
            ForEach(TierTests.included(in: .max).filter { $0.name != TierTests.fullAudit && $0.name != "Scam message checker" && $0.name != TierTests.passwordCheck }) { test in
                Label(test.name, systemImage: test.symbol).font(.subheadline)
            }
            Text("Takes about 30 seconds. Anything serious is re-tested automatically before it's reported. iOS may ask to let AI Threat Scan connect to your local network so it can ask your router which DNS software it runs; saying no is fine.")
                .font(.footnote).foregroundStyle(.secondary)
            if engine.isScanning {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: engine.progress)
                    Text(engine.currentStep).font(.caption).foregroundStyle(.secondary)
                }
            } else if finished {
                Label("Audit complete. Results are on the Scan tab.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Button("Done") { dismiss() }.secondaryGlassButton()
            } else {
                Button {
                    Task {
                        await engine.runFullAudit()
                        finished = true
                    }
                } label: {
                    Label("Run full audit", systemImage: "checklist.checked").frame(maxWidth: .infinity)
                }
                .primaryGlassButton(tint: .purple)
                .controlSize(.large)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface()
    }
}
