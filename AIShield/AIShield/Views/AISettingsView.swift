import SwiftUI

/// Choose the investigator's AI. Apple Intelligence is the private default; cloud providers
/// ("Ultra Protection") need the customer's own key and explicit consent.
struct AISettingsView: View {
    @EnvironmentObject private var ai: AISettings
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @State private var editing: AIProviderKind?
    @State private var showingUltra = false

    var body: some View {
        Form {
            if ai.ultraLapsed {
                Section {
                    Label("Your Ultra subscription has ended, so investigations are using free Apple Intelligence. Resubscribe to switch back automatically.",
                          systemImage: "exclamationmark.circle")
                        .font(.footnote)
                    Button("Resubscribe") { showingUltra = true }
                }
            }
            Section {
                ForEach(AIProviderKind.allCases) { provider in
                    Button {
                        if provider.isOnDevice || ai.isReady(provider) {
                            ai.active = provider
                        } else if subscriptions.tier < provider.requiredTier {
                            showingUltra = true
                        } else {
                            editing = provider
                        }
                    } label: {
                        ProviderRow(provider: provider, isActive: ai.active == provider, isReady: ai.isReady(provider),
                                    tier: subscriptions.tier)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        if provider.requiresKey && ai.hasKey(provider) {
                            Button("Remove", role: .destructive) { ai.remove(provider) }
                        }
                        if provider.requiresKey {
                            Button("Edit") { editing = provider }.tint(.blue)
                        }
                    }
                    .contextMenu {
                        if provider.requiresKey {
                            Button("Set Up…", systemImage: "key") { editing = provider }
                            if ai.hasKey(provider) {
                                Button("Remove Key", systemImage: "trash", role: .destructive) { ai.remove(provider) }
                            }
                        }
                    }
                }
            } header: {
                Text("Investigator")
            } footer: {
                Text("Apple Intelligence is free and keeps everything on your iPhone. With an Ultra subscription, add your own Claude, ChatGPT, Gemini, Grok or Apex AI key for Ultra Protection: larger models and, with Claude, live web search for known scams. Max adds Claude Fable, which checks every claim twice. Swipe a provider to edit or remove it.")
            }

            if subscriptions.isMax {
                Section {
                    Picker(selection: $ai.maxCostCap) {
                        ForEach(AISettings.costCapChoices, id: \.self) { cap in
                            Text(cap, format: .currency(code: "USD").precision(.fractionLength(0))).tag(cap)
                        }
                    } label: {
                        Label("Spending cap per investigation", systemImage: "gauge.with.dots.needle.33percent")
                    }
                    Toggle(isOn: $ai.autoInvestigateAttacks) {
                        Label("Investigate detected attacks automatically", systemImage: "bolt.shield")
                    }
                } header: {
                    Text("Max")
                } footer: {
                    Text("Fable investigations usually cost $0.50–$4, billed by Anthropic to your account. When an investigation nears your cap, the AI stops checking and writes its report with what it has. Automatic attack investigations run only when a scan you start finds a critical problem.")
                }
            }

            Section {
                Toggle(isOn: $ai.autoInvestigate) {
                    Label("Investigate suspicious messages automatically", systemImage: "sparkle.magnifyingglass")
                }
            } footer: {
                Text("When a checked message looks suspicious, the AI starts digging right away. With a cloud provider this sends the message to that provider.")
            }

            let configured = ai.configuredProviders
            if !configured.isEmpty {
                KeyCheckSection(providers: configured).id(ai.revision)
            }

            Section("What's shared") {
                Text(ai.active.dataDisclosure)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AmbientBackground(tint: ai.active.tint))
        .navigationTitle("AI Investigator")
        .sheet(item: $editing) { ProviderSetupView(provider: $0) }
        .sheet(isPresented: $showingUltra) { UltraPaywallView() }
        .sensoryFeedback(.selection, trigger: ai.active)
    }
}

private struct ProviderRow: View {
    @EnvironmentObject private var ai: AISettings
    let provider: AIProviderKind
    let isActive: Bool
    let isReady: Bool
    let tier: PlanTier

    private var unlocked: Bool { tier >= provider.requiredTier }
    private var badge: (String, Color) {
        switch provider.requiredTier {
        case .free: ("FREE", .green)
        case .ultra: ("ULTRA", .orange)
        case .max: ("MAX", .purple)
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: provider.symbol)
                .font(.title3)
                .foregroundStyle(provider.tint)
                .frame(width: 36, height: 36)
                .glassSurface(cornerRadius: 10, tint: provider.tint.opacity(0.15))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(provider.displayName).font(.body.weight(.medium))
                    Text(badge.0)
                        .font(.caption2.weight(.heavy))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(badge.1.opacity(0.2), in: Capsule())
                }
                Text(statusLine).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if isActive && (provider.isOnDevice || isReady) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).font(.title3)
            } else if !isReady && provider.requiresKey {
                Text(unlocked ? "Set Up" : provider.requiredTier.name).font(.subheadline).foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive && (provider.isOnDevice || isReady) ? .isSelected : [])
    }

    private var statusLine: String {
        if provider.isOnDevice {
            let a = AppleIntelligence.availability
            return a == .available ? provider.tagline : a.explanation
        }
        if ai.hasKey(provider) {
            if !unlocked { return "Key saved · Requires \(provider.requiredTier.name) to use" }
            if !ai.hasConsent(provider) { return "Key saved · Review data sharing" }
            return isReady ? "Key saved on this iPhone" : "Key saved · Finish setup"
        }
        return unlocked ? "Add your API key" : provider.tagline
    }
}

/// Tests every saved key at once, one line per provider.
private struct KeyCheckSection: View {
    @EnvironmentObject private var ai: AISettings
    @State private var results: [AIProviderKind: KeyTester.Result] = [:]
    @State private var running = false

    let providers: [AIProviderKind]

    var body: some View {
        Section {
            Button {
                Task { await checkAll() }
            } label: {
                HStack {
                    Label("Check All Keys", systemImage: "checkmark.seal")
                    Spacer()
                    if running { ProgressView() }
                }
            }
            .disabled(running)
            .accessibilityIdentifier("ai.checkAllKeys")
            ForEach(providers) { provider in
                if let result = results[provider] {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: result.outcome.isSuccess ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(result.outcome.isSuccess ? .green : .red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(provider.displayName).font(.subheadline.weight(.medium))
                            Text(result.message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } footer: {
            Text("Sends a short test prompt to each provider you set up. No scan or message data is included. Your providers may charge for these tests.")
        }
    }

    private func checkAll() async {
        running = true
        results = [:]
        await withTaskGroup(of: (AIProviderKind, KeyTester.Result).self) { group in
            for p in providers {
                guard ai.hasConsent(p), let key = ai.apiKey(p), !key.isEmpty else { continue }
                let model = ai.model(p), base = ai.baseURL(p)
                group.addTask { (p, await KeyTester.test(p, key: key, model: model, baseURL: base)) }
            }
            for await (p, r) in group { results[p] = r }
        }
        running = false
    }
}

/// Key, model and consent for one cloud provider.
struct ProviderSetupView: View {
    let provider: AIProviderKind
    @EnvironmentObject private var ai: AISettings
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Environment(\.dismiss) private var dismiss

    @State private var key = ""
    @State private var model = ""
    @State private var baseURL = ""
    @State private var consent = false
    @State private var loaded = false
    @State private var testState: TestState = .idle
    @State private var error: String?
    @State private var askingConsent = false

    enum TestState: Equatable { case idle, testing, ok(String), failed(String) }

    private var draft: ProviderDraft { ProviderDraft(key: key, model: model, baseURL: baseURL) }
    private var issue: ProviderDraft.Issue? { draft.issue(for: provider, hasKey: ai.hasKey(provider)) }
    /// Save is tappable whenever a test isn't running; tapping it says what's missing instead of
    /// a greyed-out button that gives no reason (testers took it for "Save doesn't work").
    private var canTapSave: Bool { testState != .testing }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if ai.hasKey(provider) {
                        Label("Key saved on this iPhone", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .accessibilityIdentifier("provider.saved")
                    }
                    SecureField(ai.hasKey(provider) ? "Leave blank to keep saved key" : "API key", text: $key)
                        .accessibilityIdentifier("provider.key")
                        .privacySensitive()
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !key.isEmpty && !consent {
                        Label("To save, agree to the terms in Your Data below.", systemImage: "hand.point.down")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("provider.agreeHint")
                    }
                    if let help = provider.keyHelpURL {
                        Link("Get a \(provider.companyName) API key", destination: help).font(.subheadline)
                    }
                } header: {
                    Text("API Key")
                } footer: {
                    Text("Stored only in this iPhone's Keychain. Usage is billed to your \(provider.companyName) account.")
                }

                Section {
                    if provider.requiresBaseURL {
                        TextField("https://api.example.com/v1", text: $baseURL)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    TextField("Model ID", text: $model)
                        .accessibilityIdentifier("provider.model")
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text(provider.requiresBaseURL ? "Endpoint" : "Model")
                } footer: {
                    Text(provider.requiresBaseURL
                         ? "Apex AI connects through an OpenAI-compatible Chat Completions endpoint with tool calling. Enter the base URL and model from your Apex AI account."
                         : "Default: \(provider.defaultModel). Change it when \(provider.companyName) releases a newer model.")
                }

                Section {
                    Text(provider.dataDisclosure).font(.footnote)
                    Toggle("I understand and agree to share this with \(provider.companyName)", isOn: $consent)
                        .accessibilityIdentifier("provider.consent")
                } header: {
                    Text("Your Data")
                }

                Section {
                    Button {
                        Task { await test() }
                    } label: {
                        HStack {
                            Label("Test Key", systemImage: "checkmark.seal")
                            Spacer()
                            switch testState {
                            case .idle: EmptyView()
                            case .testing: ProgressView()
                            case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                            }
                        }
                    }
                    .disabled(issue != nil || testState == .testing)
                    .accessibilityIdentifier("provider.testKey")
                    switch testState {
                    case .ok(let message): Text(message).font(.caption).foregroundStyle(.green)
                    case .failed(let message): Text(message).font(.caption).foregroundStyle(.red)
                    default: EmptyView()
                    }
                } footer: {
                    Text("Test Key sends only “\(KeyTest.prompt)” to \(provider.companyName). Your provider may charge for the test. Tap Save to keep the key.")
                }

                Section {
                    Button("Save") { save() }
                        .disabled(!canTapSave)
                        .accessibilityIdentifier("provider.save")
                } footer: {
                    if let issue {
                        Text(issue.rawValue)
                    } else if !consent {
                        Text("To save, agree to the terms in Your Data above.")
                    } else if subscriptions.tier < provider.requiredTier {
                        Text("You can save this key now. Using \(provider.displayName) requires \(provider.requiredTier.name).")
                    }
                }

                Section {
                    ForEach(Array(provider.keySteps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(index + 1)").font(.caption.weight(.bold)).foregroundStyle(.white)
                                .frame(width: 20, height: 20).background(Circle().fill(provider.tint))
                            Text(.init(step)).font(.subheadline)
                        }
                    }
                    Text("Never paste your key into chats, emails or other apps. AI Threat Scan keeps it in the iPhone's Keychain and sends it only to \(provider.companyName).")
                        .font(.caption).foregroundStyle(.secondary)
                } header: {
                    Text("How to get your key")
                }

                Section {
                    Text(provider.feeSummary).font(.subheadline)
                    Text(AIProviderKind.tokenExplainer).font(.caption).foregroundStyle(.secondary)
                    if let pricing = provider.pricingURL {
                        Link("\(provider.companyName) pricing", destination: pricing).font(.subheadline)
                    }
                } header: {
                    Text("What it costs")
                } footer: {
                    Text("The AI Threat Scan subscription doesn't include AI usage: \(provider.companyName) bills it to your account. Set a spending limit in their console so you're always in control.")
                }

                if ai.hasKey(provider) {
                    Section {
                        Button("Remove \(provider.displayName)", role: .destructive) {
                            ai.remove(provider)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(provider.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!canTapSave)
                        .accessibilityIdentifier("provider.toolbarSave")
                }
            }
            // An alert, not a confirmationDialog: on iOS 26 the dialog became a popover on the
            // navigation bar's Save and could stall half-open, so Save looked like it did nothing.
            .alert("Agree to the terms below to save your key", isPresented: $askingConsent) {
                Button("Agree and Save") {
                    consent = true
                    save()
                }
                .accessibilityIdentifier("provider.agreeAndSave")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(provider.dataDisclosure)\n\nTapping Agree and Save turns on \"I understand and agree to share this with \(provider.companyName)\".")
            }
            .sensoryFeedback(trigger: testState) { _, new in
                switch new {
                case .ok: return .success
                case .failed: return .error
                default: return nil
                }
            }
        }
        // On the outer view so it can't clash with the consent alert on the form.
        .alert("Couldn't Save", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
        .interactiveDismissDisabled(!key.isEmpty)
        .onChange(of: key) { _, _ in resetTestResult() }
        .onChange(of: model) { _, _ in resetTestResult() }
        .onChange(of: baseURL) { _, _ in resetTestResult() }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            model = ai.model(provider)
            baseURL = ai.baseURL(provider)
            consent = ai.hasConsent(provider)
        }
    }

    private func resetTestResult() {
        if testState != .testing { testState = .idle }
    }

    private func save() {
        guard canTapSave else { return }
        if let issue {
            error = issue.rawValue
            return
        }
        // Consent stays explicit (App Review 5.1.2(i)): the dialog shows the disclosure and
        // only "Agree and Save" turns it on.
        guard consent else {
            askingConsent = true
            return
        }
        do {
            try ai.configure(provider, key: key, model: model, baseURL: baseURL, consent: consent)
            if subscriptions.tier >= provider.requiredTier { ai.active = provider }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// A one-line request with the key as typed (or saved). Saves nothing.
    private func test() async {
        let input = draft
        let value = input.key.isEmpty ? ai.apiKey(provider) : input.key
        guard let value, !value.isEmpty, issue == nil else { return }
        testState = .testing
        let result = await KeyTester.test(provider, key: value, model: input.model, baseURL: input.baseURL)
        guard draft.key == input.key, draft.model == input.model, draft.baseURL == input.baseURL else {
            testState = .idle
            return
        }
        testState = result.outcome.isSuccess ? .ok(result.message) : .failed(result.message)
    }
}
