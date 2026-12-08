import SwiftUI

/// What the thread's button opens beside it: the threads chosen lately
/// (once there are any), a line, and the threads of a chart, to browse or
/// to search: the app's own few colors (and the person's, with the way to
/// add one), or a maker's chart, chosen from the list over them.
struct ThreadPicker: View {
    @Binding var thread: ThreadColor
    @Bindable var settings: AppSettings
    /// Asked for a color of one's own: told once this has gone.
    let onNew: () -> Void
    @Environment(\.dismiss) private var dismiss
    /// The threads chosen lately, as they were when this opened: choosing
    /// one doesn't shuffle them on the way out.
    @State private var recent: [ThreadColor]
    @State private var search = ""
    @State private var wantsNew = false

    private static let cell: CGFloat = 72
    private static let spacing: CGFloat = 8
    /// How much of a chart shows at once: the rest scrolls.
    private static let tall: CGFloat = 392

    /// How wide a chart is shown: four threads across, and the hair of
    /// room round them.
    private static let across: CGFloat = 4 * cell + 3 * spacing + 4
    /// How large a recent thread's dot is, with the ring round the one in
    /// use.
    private static let recentDot: CGFloat = 36

    /// How far apart so many recent threads are, for them all to fit
    /// across the chart.
    private static func recentSpacing(_ count: Int) -> CGFloat {
        guard count > 1 else { return spacing }
        return min(spacing, (across - CGFloat(count) * recentDot) / CGFloat(count - 1))
    }

    init(thread: Binding<ThreadColor>, settings: AppSettings, onNew: @escaping () -> Void) {
        _thread = thread
        self.settings = settings
        self.onNew = onNew
        _recent = State(initialValue: settings.recentThreads)
    }

    /// The app's own colors are browsed; a maker's chart is searched too.
    private var basic: Bool {
        settings.threadChart == ThreadCharts.basic
    }

    /// The threads to show: the chart's, or of them the ones whose number
    /// or name has what's searched for in it.
    private var threads: [ThreadColor] {
        guard !basic else { return settings.ownThreads + ThreadColor.palette }
        let all = ThreadCharts.threads(of: settings.threadChart)
        let sought = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !sought.isEmpty else { return all }
        return all.filter { $0.code.lowercased().contains(sought) || $0.name.lowercased().contains(sought) }
    }

    var body: some View {
        let threads = threads
        VStack(alignment: .leading, spacing: 10) {
            Text("Thread color")
                .font(.headline)
                .padding(.horizontal, 4)

            if !recent.isEmpty {
                Text("Recent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                // (As far apart as the threads under them, while there's room
                // for that across the chart; closer, with more of them: the
                // row is never wider than the chart.)
                HStack(spacing: Self.recentSpacing(recent.count)) {
                    ForEach(Array(recent.enumerated()), id: \.element.id) { index, option in
                        Button {
                            choose(option)
                        } label: {
                            dot(option, size: 30)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(option.title)
                        .accessibilityIdentifier("recent-thread-\(index)")
                        .accessibilityAddTraits(option == thread ? .isSelected : [])
                    }
                }
                .frame(width: Self.across, alignment: .leading)
                Divider()
            }

            // The chart to browse.
            Menu {
                Picker("Thread chart", selection: $settings.threadChart) {
                    ForEach(ThreadCharts.all, id: \.name) { chart in
                        ThreadCharts.title(chart.name).tag(chart.name)
                    }
                }
            } label: {
                // (As wide as the popover whatever the chart's name: a menu
                // is slow to take the size of a longer one.)
                HStack(spacing: 6) {
                    ThreadCharts.title(settings.threadChart)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                    Spacer(minLength: 0)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .transaction { $0.animation = nil }
            .accessibilityIdentifier("thread-chart")

            if !basic {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search code or name", text: $search)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("thread-search")
                    if !search.isEmpty {
                        Button {
                            search = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear")
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 38)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cell), spacing: Self.spacing), count: 4), spacing: Self.spacing) {
                        if basic {
                            add
                        }
                        ForEach(threads) { option in
                            Group {
                                if basic {
                                    circle(option)
                                } else {
                                    swatch(option)
                                }
                            }
                            .id(option.id)
                        }
                    }
                    .padding(2)
                    if threads.isEmpty {
                        Text("No threads found")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 28)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: height(of: threads.count + (basic ? 1 : 0)))
                // The thread in use, where it's among them, in sight.
                .onAppear { scroll.scrollTo(thread.id, anchor: .center) }
                .onChange(of: settings.threadChart) {
                    search = ""
                    scroll.scrollTo(thread.id, anchor: .center)
                }
            }
        }
        .padding(16)
        .frame(width: Self.across + 32)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(.thickMaterial)
        .onDisappear {
            if wantsNew {
                onNew()
            }
        }
    }

    /// How tall the threads are shown: as tall as so many of them are, up
    /// to where they scroll. (A maker's chart, always as tall as that: it
    /// doesn't jump about as it's searched.)
    private func height(of count: Int) -> CGFloat {
        guard basic else { return Self.tall }
        let rows = CGFloat((count + 3) / 4)
        return min(rows * (44 + 3 + 17 + Self.spacing) - Self.spacing + 4, Self.tall)
    }

    private func choose(_ option: ThreadColor) {
        thread = option
        settings.used(option)
        dismiss()
    }

    /// A round dab of a thread's color, ringed when it's the one in use.
    private func dot(_ option: ThreadColor, size: CGFloat) -> some View {
        Circle()
            .fill(option.color)
            .overlay(Circle().strokeBorder(.primary.opacity(0.2), lineWidth: 1))
            .frame(width: size, height: size)
            .padding(3)
            .overlay(Circle().strokeBorder(.tint, lineWidth: option == thread ? 2.5 : 0))
            .contentShape(Circle())
    }

    private func name(_ text: Text, chosen: Bool) -> some View {
        text
            .font(.caption2.weight(chosen ? .bold : .regular))
            .foregroundStyle(chosen ? Color.primary : Color.secondary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: Self.cell, height: 17)
    }

    /// First among the app's own colors: the way to add one.
    private var add: some View {
        Button {
            wantsNew = true
            dismiss()
        } label: {
            VStack(spacing: 3) {
                Circle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                    .overlay(Image(systemName: "plus").font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary))
                    .frame(width: 38, height: 38)
                    .padding(3)
                name(Text("Add"), chosen: false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New color")
        .accessibilityIdentifier("thread-add")
    }

    /// One of the app's own colors, or of the person's: a round dab of it,
    /// and its name under it. Held down, one of the person's can be deleted.
    private func circle(_ option: ThreadColor) -> some View {
        let chosen = option == thread
        return Button {
            choose(option)
        } label: {
            VStack(spacing: 3) {
                dot(option, size: 38)
                name(option.caption, chosen: chosen)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityIdentifier("thread-\(option.name)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .contextMenu {
            if option.isOwn {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    settings.remove(option)
                }
            }
        }
    }

    /// A thread of a maker's chart: its color, and under it its number
    /// there (or its name).
    private func swatch(_ option: ThreadColor) -> some View {
        let chosen = option == thread
        return Button {
            choose(option)
        } label: {
            VStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(option.color)
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.primary.opacity(0.18), lineWidth: 1))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.tint, lineWidth: chosen ? 3 : 0))
                    .frame(width: Self.cell, height: 38)
                name(option.caption, chosen: chosen)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: option.known))
        .accessibilityIdentifier("thread-\(option.code.isEmpty ? option.name : option.code)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Asks for a color of the person's own: chosen with the system's color
/// picker, or typed as its hex code.
struct NewColorSheet: View {
    let onAdd: (ThreadColor) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var color = Color(red: 0.6, green: 0.6, blue: 0.6)
    @State private var hex = "999999"

    /// The color typed, if all six digits of it are there.
    private var typed: UInt32? {
        hex.count == 6 ? UInt32(hex, radix: 16) : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Circle()
                        .fill(color)
                        .overlay(Circle().strokeBorder(.primary.opacity(0.18), lineWidth: 1))
                        .frame(width: 120, height: 120)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .accessibilityHidden(true)
                        .listRowBackground(Color.clear)
                }
                Section {
                    ColorPicker("Color", selection: $color, supportsOpacity: false)
                    HStack {
                        Text("Hex")
                        Spacer()
                        Text(verbatim: "#")
                            .foregroundStyle(.secondary)
                        TextField(String("RRGGBB"), text: $hex)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .monospaced()
                            .frame(width: 96)
                            .accessibilityIdentifier("color-hex")
                    }
                } footer: {
                    Text("Choose a color, or type its hex code.")
                }
            }
            .navigationTitle("New color")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let typed else { return }
                        onAdd(ThreadColor(own: typed))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(typed == nil)
                }
            }
            .onChange(of: color) { _, chosen in
                let code = Self.hex(of: chosen)
                if code != hex {
                    hex = code
                }
            }
            .onChange(of: hex) { _, typed in
                // Hex digits and nothing else, six at most.
                let code = String(typed.uppercased().filter(\.isHexDigit).prefix(6))
                if code != typed {
                    hex = code
                } else if let rgb = self.typed, Self.hex(of: color) != code {
                    color = ThreadColor(own: rgb).color
                }
            }
        }
        .presentationSizing(.form)
    }

    /// A color's hex code: "C81E3A".
    private static func hex(of color: Color) -> String {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let part = { (c: CGFloat) in Int((min(max(c, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", part(red), part(green), part(blue))
    }
}
