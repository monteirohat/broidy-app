import SwiftUI
import BroidyCore

/// Having an AI agent connect: Claude Code, Codex or Antigravity, each a
/// program on a computer, told its own way where Broidy's server is. The
/// server is turned on here too, since nothing connects with it off.
/// (What each agent is told is the engine's to say: `mcpAgents`.)
struct AgentConnect: View {
    @Bindable var agents: AgentServer
    /// The agent whose steps are shown, by its key.
    @State private var shown: String?
    /// What was copied just now: said so on its button for a moment.
    @State private var copied: String?

    /// How wide the popup is.
    static let width: CGFloat = 600

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connect an AI Agent")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("agent-connect-title")
                    Text("An agent on your computer draws in your designs while you watch.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $agents.isOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("MCP Server")
                    state
                        .font(.footnote)
                        .accessibilityIdentifier("agent-connect-state")
                }
            }
            .accessibilityIdentifier("agent-connect-on")
            .boxed()
            if !agents.isOn {
                Text("Turn the server on for an agent to connect. Its computer has to be on the same network as this iPad.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if let address = agents.address {
                VStack(spacing: 0) {
                    let known = mcpAgents(address: address)
                    ForEach(Array(known.enumerated()), id: \.element.key) { index, agent in
                        if index > 0 {
                            Divider()
                        }
                        row(of: agent)
                    }
                }
                .boxed(padding: 0)
                connected
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("agent-connect-clients")
            } else {
                Text("This iPad isn't on a network. Join the Wi-Fi your computer is on.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(width: Self.width, alignment: .leading)
        .animation(.snappy(duration: 0.2), value: shown)
        .animation(.snappy(duration: 0.2), value: agents.isOn)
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

    /// Who has connected since the app was opened.
    @ViewBuilder private var connected: some View {
        if agents.clients.isEmpty {
            Text("No agent has connected since Broidy opened.")
        } else {
            Text("Connected: \(agents.clients.map(\.name).formatted(.list(type: .and)))")
        }
    }

    /// An agent: its name, whose it is, and a button that shows what to
    /// do on the computer for it to connect.
    private func row(of agent: McpAgent) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: agent.name)
                        .font(.body.weight(.semibold))
                    Text("\(agent.maker) · runs on your computer")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    shown = shown == agent.key ? nil : agent.key
                } label: {
                    Text(shown == agent.key ? "Hide" : "Connect")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .accessibilityIdentifier("agent-\(agent.key)")
            }
            if shown == agent.key {
                ForEach(Array(agent.steps.enumerated()), id: \.offset) { _, step in
                    self.step(step, of: agent)
                }
                Text("Then ask \(agent.name) for a design, or a change to one of yours.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Something to do on the computer: a command to run, or an entry to
    /// have in a file. As it's typed, with a button that copies it.
    private func step(_ step: McpStep, of agent: McpAgent) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let file = step.file {
                    Text("Add this to \(file) on your computer:")
                } else {
                    Text("Run this in a terminal on your computer:")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 10) {
                Text(verbatim: step.text)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("agent-\(agent.key)-step")
                Button {
                    UIPasteboard.general.string = step.text
                    copied = agent.key
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        if copied == agent.key {
                            copied = nil
                        }
                    }
                } label: {
                    Text(copied == agent.key ? "Copied" : "Copy")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .accessibilityIdentifier("agent-\(agent.key)-copy")
            }
            .padding(10)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            if step.file != nil {
                Text("If the file has servers already, put this one in beside them.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private extension View {
    /// In a box of its own, as a row of a list is.
    func boxed(padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}
