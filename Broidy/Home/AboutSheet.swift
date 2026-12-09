import SwiftUI
import BroidyCore

/// About Broidy: which version this is, of the app and of the engine it
/// sews with; where its home is; and whose work it's built on.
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
                    row("Engine", "Broidy \(engineVersion())", identifier: "about-engine")
                    row("System", Self.system, identifier: "about-system")
                }
                Section {
                    link("Broidy on GitHub", "https://github.com/monteirohat/broidy-app", identifier: "about-app-github")
                } header: {
                    Text("Help")
                }
                Section("Acknowledgements") {
                    credit("pyembroidery", "How the machines' files are laid out, and the Brother and Janome thread charts. MIT License.")
                    credit("Respira", "The Brother threads' catalog numbers. Apache License 2.0.")
                    credit("libembroidery", "The Isacord, Sulky and Robison-Anton thread charts. zlib License.")
                    credit("Lettering fonts", "SIL Open Font License 1.1, Apache License 2.0 and the Hershey fonts' terms.")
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
