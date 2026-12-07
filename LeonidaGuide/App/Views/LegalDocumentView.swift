import SwiftUI

enum LegalDocument: String, Identifiable, CaseIterable {
    case terms = "TermsOfUse"
    case privacy = "PrivacyPolicy"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .terms: "Terms of Use"
        case .privacy: "Privacy Policy"
        }
    }

    /// Hosted copy for App Store Connect. Must match the bundled text.
    var webURL: URL {
        switch self {
        case .terms: AppInfo.termsURL
        case .privacy: AppInfo.privacyURL
        }
    }

    func load(from bundle: Bundle = .main) -> String {
        guard let url = bundle.url(forResource: rawValue, withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "This document couldn't be loaded. You can read it at \(webURL.absoluteString)."
        }
        return text
    }
}

enum AppInfo {
    /// Bump when the Terms of Use or Privacy Policy change materially; users
    /// are asked to accept again on next launch. Matches the documents'
    /// effective date.
    static let legalVersion = "2026-12-07"

    // Hosted via GitHub Pages from /docs/leonida-guide. Update if you host elsewhere.
    static let termsURL = URL(string: "https://mvalasek77-droid.github.io/BrowserOS/leonida-guide/terms-of-use.html")!
    static let privacyURL = URL(string: "https://mvalasek77-droid.github.io/BrowserOS/leonida-guide/privacy-policy.html")!
    static let supportURL = URL(string: "https://mvalasek77-droid.github.io/BrowserOS/leonida-guide/")!

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

/// Renders the small Markdown subset used by the bundled legal documents:
/// `#`/`##` headings, `-` bullets and paragraphs with inline emphasis/links.
struct LegalDocumentView: View {
    let document: LegalDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(MarkdownBlock.parse(document.load()).enumerated()), id: \.offset) { _, block in
                        view(for: block)
                    }
                    Link("View online", destination: document.webURL)
                        .font(.footnote.weight(.semibold))
                        .padding(.top, 12)
                }
                .padding()
                .textSelection(.enabled)
            }
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let text):
            Text(text).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
        case .subheading(let text):
            Text(text).font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").accessibilityHidden(true)
                Text(MarkdownBlock.inline(text))
            }
            .font(.callout)
        case .paragraph(let text):
            Text(MarkdownBlock.inline(text)).font(.callout)
        }
    }
}

enum MarkdownBlock: Equatable {
    case heading(String)
    case subheading(String)
    case bullet(String)
    case paragraph(String)

    static func parse(_ source: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []

        func flush() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: " ")))
                paragraph.removeAll()
            }
        }

        for rawLine in source.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
            } else if line.hasPrefix("## ") {
                flush(); blocks.append(.subheading(String(line.dropFirst(3))))
            } else if line.hasPrefix("# ") {
                flush(); blocks.append(.heading(String(line.dropFirst(2))))
            } else if line.hasPrefix("- ") {
                flush(); blocks.append(.bullet(String(line.dropFirst(2))))
            } else {
                paragraph.append(line)
            }
        }
        flush()
        return blocks
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}
