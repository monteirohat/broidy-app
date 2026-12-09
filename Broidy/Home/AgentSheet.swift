import SwiftUI
import BroidyCore

/// The MCP server: whether it's on, where an agent reaches it and how to
/// have one connect, who has, what they've done, and the tools they're
/// offered.
struct AgentSheet: View {
    @Bindable var agents: AgentServer
    @Environment(\.dismiss) private var dismiss
    /// What was copied just now: said so on its button for a moment.
    @State private var copied: String?
    @State private var confirmingNewCode = false

    private var command: String {
        "claude mcp add --transport http broidy \(agents.address ?? "")"
    }

    private var entry: String {
        "{ \"mcpServers\": { \"broidy\": { \"type\": \"http\", \"url\": \"\(agents.address ?? "")\" } } }"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $agents.isOn) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("MCP Server")
                            state
                                .font(.footnote)
                                .accessibilityIdentifier("mcp-state")
                        }
                    }
                    .accessibilityIdentifier("mcp-on")
                } footer: {
                    Text("Lets an agent on a computer on this network draw in your designs, while Broidy is open. Every call is one undo step.")
                }
                if agents.isOn {
                    if let address = agents.address {
                        Section {
                            copyable(address, identifier: "mcp-address")
                            Button("New Code") { confirmingNewCode = true }
                                .accessibilityIdentifier("mcp-new-code")
                        } header: {
                            Text("Address")
                        } footer: {
                            Text("Streamable HTTP. Anyone on this network who has the address can change your designs: give it only to your own agent.")
                        }
                        Section("Connect") {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(verbatim: "Claude Code")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                copyable(command, identifier: "mcp-claude-code")
                            }
                            .padding(.vertical, 2)
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Other clients")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                copyable(entry, identifier: "mcp-entry")
                            }
                            .padding(.vertical, 2)
                        }
                    } else {
                        Section("Address") {
                            Text("This iPad isn't on a network. Join the Wi-Fi your computer is on.")
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("mcp-no-network")
                        }
                    }
                    Section("Clients") {
                        if agents.clients.isEmpty {
                            Text("No agent has connected since Broidy opened.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(agents.clients) { client in
                            LabeledContent {
                                Text(client.seen, style: .time)
                            } label: {
                                Text(verbatim: client.name)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("mcp-client")
                        }
                    }
                    Section {
                        if agents.calls.isEmpty {
                            Text("No tool calls yet.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(agents.calls) { call in
                            row(of: call)
                        }
                    } header: {
                        HStack {
                            Text("Activity")
                            Spacer()
                            Text("\(agents.callCount) calls · \(agents.requestCount) requests")
                                .accessibilityIdentifier("mcp-counts")
                        }
                    }
                }
                Section {
                    DisclosureGroup {
                        ForEach(agents.tools, id: \.name) { tool in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: tool.name)
                                    .font(.subheadline.monospaced())
                                Text(verbatim: tool.title)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } label: {
                        Text("Tools (\(agents.tools.count))")
                    }
                    .accessibilityIdentifier("mcp-tools")
                }
            }
            // A question, answered yes or no.
            .alert("Change the address's code?", isPresented: $confirmingNewCode) {
                Button("Yes", role: .destructive) { agents.renewCode() }
                Button("No", role: .cancel) {}
            } message: {
                Text("An agent that has this address stops reaching Broidy until it's given the new one.")
            }
            .navigationTitle("MCP Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private var state: some View {
        switch agents.state {
        case .off:
            Text("Stopped").foregroundStyle(.secondary)
        case .starting:
            Text("Starting…").foregroundStyle(.secondary)
        case .running:
            Text("Running").foregroundStyle(.green)
        case .failed(let why):
            Text("Couldn't start: \(why)").foregroundStyle(.red)
        }
    }

    /// Something to give an agent, as it's typed: and a button that
    /// copies it.
    private func copyable(_ text: String, identifier: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(verbatim: text)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(identifier)
            Button {
                UIPasteboard.general.string = text
                copied = identifier
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    if copied == identifier {
                        copied = nil
                    }
                }
            } label: {
                Text(copied == identifier ? "Copied" : "Copy")
                    .font(.footnote.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .accessibilityIdentifier(identifier + "-copy")
        }
    }

    /// A tool an agent called: when, which, about which design, and
    /// whether it failed.
    private func row(of call: AgentServer.Call) -> some View {
        HStack(spacing: 8) {
            Image(systemName: call.failed ? "xmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(call.failed ? .red : .green)
                .accessibilityLabel(call.failed ? "Failed" : "Done")
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: call.tool)
                    .font(.subheadline.monospaced())
                if let design = call.design {
                    Text(verbatim: design)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(call.at, style: .time)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mcp-call")
    }
}
