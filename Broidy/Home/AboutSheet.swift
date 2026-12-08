import SwiftUI
import BroidyCore

/// About Broidy: which version this is, of the app and of the engine it
/// sews with; where there's help; and whose work it's built on. (What
/// ZigZag has under Help, of which a tablet has a use for.)
struct AboutSheet: View {
    @Environment(\.dismiss) private var dismiss

    /// "1.0.0 (1)": the version, and which build of it.
    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// "iPadOS 18.2".
    static var system: String {
        "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        AppMark()
                            .frame(width: 72, height: 72)
                            .accessibilityHidden(true)
                        Text(verbatim: "Broidy")
                            .font(.title2.weight(.bold))
                        Text("Draw embroidery on an iPad.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                Section {
                    row("Version", Self.version, identifier: "about-version")
                    row("Engine", "ZigZag \(engineVersion())", identifier: "about-engine")
                    row("System", Self.system, identifier: "about-system")
                }
                Section {
                    link("Getting Started", "https://zigzag.diy/guides/getting-started/", identifier: "about-getting-started")
                    link("Tools Glossary", "https://zigzag.diy/guides/tools/", identifier: "about-tools")
                    link("Broidy on GitHub", "https://github.com/monteirohat/broidy-app", identifier: "about-app-github")
                    link("ZigZag on GitHub", "https://github.com/simpsoka/zigzag", identifier: "about-github")
                } header: {
                    Text("Help")
                } footer: {
                    Text("The guides are ZigZag's own, written for its desktop app: the tools and the kinds of stitch are the same here.")
                }
                Section("Acknowledgements") {
                    credit("ZigZag", "The stitch engine. Apache License 2.0.")
                    credit("Lettering fonts", "The ones ZigZag comes with. SIL Open Font License 1.1, Apache License 2.0 and the Hershey fonts' terms.")
                    credit("libembroidery", "The Isacord, Sulky and Robison-Anton thread charts. zlib License.")
                }
            }
            .navigationTitle("About Broidy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: String, identifier: String) -> some View {
        LabeledContent {
            Text(verbatim: value)
                .textSelection(.enabled)
        } label: {
            Text(title)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    /// Somewhere on the web, opened in the browser.
    @ViewBuilder private func link(_ title: LocalizedStringKey, _ address: String, identifier: String) -> some View {
        if let url = URL(string: address) {
            Link(destination: url) {
                HStack {
                    Text(title)
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier(identifier)
        }
    }

    private func credit(_ name: LocalizedStringKey, _ what: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name)
            Text(what)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
