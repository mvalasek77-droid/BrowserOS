import SwiftUI

struct SettingsView: View {
    let content: GuideContent

    @Environment(ProgressStore.self) private var progress
    @Environment(PurchaseManager.self) private var purchases
    @State private var showPaywall = false
    @State private var confirmReset = false
    @State private var legal: LegalDocument?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = progress
        NavigationStack {
            Form {
                Section {
                    if purchases.isUnlocked {
                        Label("Full Guide unlocked", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button {
                            showPaywall = true
                        } label: {
                            Label("Unlock the Full Guide · \(purchases.displayPrice)", systemImage: "lock.open.fill")
                        }
                    }
                    Button("Restore Purchase", systemImage: "arrow.clockwise") {
                        Task { await purchases.restore() }
                    }
                    if case .failed(let message) = purchases.state {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Purchase")
                }

                if purchases.isTestEnvironment && purchases.ownsFullGuide {
                    Section {
                        Toggle("See the store as a new customer", systemImage: "person.crop.circle.badge.questionmark",
                               isOn: Bindable(purchases).previewAsNewCustomer)
                    } header: {
                        Text("Testing")
                    } footer: {
                        Text("Test builds only. Locks the guide on this device so the store screen can be checked. Your purchase isn't changed; turn this off or tap Restore Purchase to unlock again.")
                    }
                }

                Section {
                    Toggle("Show story spoilers", systemImage: "eye", isOn: $store.showSpoilers)
                    Picker("Controller buttons", systemImage: "gamecontroller", selection: $store.platform) {
                        ForEach(ProgressStore.Platform.allCases) { Text($0.label).tag($0) }
                    }
                } header: {
                    Text("Reading")
                } footer: {
                    Text("Spoiler tips stay blurred until you reveal them or turn this on.")
                }

                Section("Confidence labels") {
                    ForEach(Confidence.allCases, id: \.self) { level in
                        VStack(alignment: .leading, spacing: 4) {
                            ConfidenceBadge(confidence: level)
                            Text(level.explanation).font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }

                Section {
                    NavigationLink {
                        SourcesList(content: content)
                    } label: {
                        Label("All sources (\(content.sources.count))", systemImage: "link")
                    }
                    Button("Terms of Use", systemImage: "doc.text") { legal = .terms }
                    Button("Privacy Policy", systemImage: "hand.raised") { legal = .privacy }
                    if let accepted = progress.acceptedLegalVersion {
                        LabeledContent("Terms accepted", value: accepted)
                    }
                    Link(destination: AppInfo.supportURL) {
                        Label("Support", systemImage: "questionmark.circle")
                    }
                } header: {
                    Text("About")
                } footer: {
                    Text("Unofficial fan guide. Not affiliated with, endorsed by, or sponsored by Rockstar Games or Take-Two Interactive. Grand Theft Auto and related names are trademarks of their respective owners.\n\nContent \(content.contentVersion) · App \(AppInfo.version)")
                }

                Section {
                    Button("Reset reading progress", systemImage: "arrow.counterclockwise", role: .destructive) {
                        confirmReset = true
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AmbientBackground())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .sheet(item: $legal) { LegalDocumentView(document: $0) }
            .confirmationDialog("Reset progress?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { progress.resetProgress() }
            } message: {
                Text("This clears read tips, saved bookmarks and checklist ticks on this device. Your purchase isn't affected.")
            }
        }
    }
}

private struct SourcesList: View {
    let content: GuideContent

    var body: some View {
        List {
            Section {
                ForEach(content.sources.values.sorted { $0.name < $1.name }, id: \.self) { source in
                    Link(destination: source.url) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.name).foregroundStyle(.primary)
                            Text(source.url.host() ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text("This guide summarises and links to public reporting. Visit the original articles for full context.")
            }
        }
        .navigationTitle("Sources")
    }
}
