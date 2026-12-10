import SwiftUI

/// Along the bottom while the player is open: the design sewn a stitch at
/// a time, to watch. A bar of the threads it's sewn in, one after another,
/// each as long as its stitches are many, with where the needle has got
/// to (dragged, it goes there). Under it: back to the start, back to the
/// thread before, a stitch back, play or pause, a stitch on, on to the
/// next thread; how far it's got; how fast it sews; a button that puts
/// away everything round the cloth, to watch it with nothing over it; and
/// a way out.
struct PlayerBar: View {
    let model: DesignModel
    /// Everything round the cloth is put away, until this is off again or
    /// the player is closed: the editor's to do.
    @Binding var panelsHidden: Bool

    var body: some View {
        let now = model.player ?? Player(at: 0, on: false, speed: 100)
        let (at, total) = (min(now.at, model.playerTotal), model.playerTotal)
        // What happens along the bar, of what's shown: a cut or a stop,
        // and (beside it, where it's both) another thread.
        let marks = model.playerEvents.flatMap { event -> [PlayerMark] in
            let ends: PlayerEvent.Kind? = switch event.kind {
            case .trim where model.playerShows.contains(.trims): .trim
            case .stop where model.playerShows.contains(.stops): .stop
            default: nil
            }
            let another = event.newThread && model.playerShows.contains(.colors)
            // (Two at one place, either side of it: what ends the thread,
            // then the next.)
            let aside: CGFloat = ends != nil && another ? 7 : 0
            return (ends.map { [PlayerMark(at: event.at, kind: $0, shift: -aside)] } ?? [])
                + (another ? [PlayerMark(at: event.at, kind: .color, shift: aside)] : [])
        }
        VStack(spacing: 8) {
            VStack(spacing: 2) {
                // Over the bar, where things happen along it.
                if !marks.isEmpty {
                    PlayerMarks(marks: marks, total: total)
                        .frame(height: 14)
                }
                PlayerTimeline(blocks: model.playerBlocks, at: at, total: total) { model.scrubPlayer(to: $0) }
                    .frame(height: 26)
            }
            // (Closer together, with a shorter slider, where there isn't
            // room for them as they are: the smallest iPad, upright.)
            ViewThatFits(in: .horizontal) {
                controls(now, at: at, total: total, spacing: 6, slider: 110)
                controls(now, at: at, total: total, spacing: 3, slider: 96)
            }
            // What else there is to see as it's sewn, each on or off.
            HStack(spacing: 8) {
                show(.jumps, "Jump stitches", symbol: "point.topleft.down.to.point.bottomright.curvepath")
                show(.trims, "Trims", symbol: "scissors")
                show(.stops, "Stops", symbol: "pause.circle")
                show(.colors, "Color changes", symbol: "paintpalette")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .floatingPanel(cornerRadius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player-bar")
        // Time goes by while it's playing.
        .task(id: now.on) {
            guard now.on else { return }
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled, model.player?.on == true {
                try? await Task.sleep(for: .milliseconds(16))
                let then = clock.now
                let gone = then - last
                last = then
                model.advancePlayer(by: Double(gone.components.seconds) + Double(gone.components.attoseconds) / 1e18)
            }
        }
    }

    /// The row of what the player does: its buttons `spacing` apart, and
    /// the slider of how fast it sews this wide.
    private func controls(_ now: Player, at: Int, total: Int, spacing: CGFloat, slider: CGFloat) -> some View {
        HStack(spacing: spacing) {
            // Round to the first stitch, to sew it all again.
            button("Back to start", symbol: "arrow.counterclockwise") { model.restartPlayer() }
                .accessibilityIdentifier("player-restart")
                .disabled(at <= 0)
            button("Previous color", symbol: "backward.end.fill") { model.skipPlayerToPreviousColor() }
                .disabled(at <= 0)
            button("Previous stitch", symbol: "minus") { model.stepPlayer(by: -1) }
                .disabled(at <= 0)
            button(now.on ? "Pause" : "Play", symbol: now.on ? "pause.fill" : "play.fill") { model.togglePlayer() }
                .accessibilityIdentifier("player-play")
                .disabled(total == 0)
            button("Next stitch", symbol: "plus") { model.stepPlayer(by: 1) }
                .disabled(at >= total)
            button("Next color", symbol: "forward.end.fill") { model.skipPlayerToNextColor() }
                .disabled(at >= total)
            Text(verbatim: "\(at) / \(total)")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .frame(minWidth: 92)
                .accessibilityLabel("Stitch")
                .accessibilityValue(Text(verbatim: "\(at) / \(total)"))
                .accessibilityIdentifier("player-stitch")
            Divider()
                .frame(height: 26)
            // Slower to the left, faster to the right: each step along
            // it as many times as fast as the last.
            Image(systemName: "tortoise.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Slider(
                value: Binding(get: { log2(now.speed) }, set: { model.setPlayerSpeed(pow(2, $0)) }),
                in: log2(Player.speeds.lowerBound)...log2(Player.speeds.upperBound)
            )
            .frame(width: slider)
            .accessibilityLabel("Speed")
            .accessibilityValue(Text("\(Int(now.speed.rounded())) stitches a second"))
            Image(systemName: "hare.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(verbatim: "\(Int(now.speed.rounded()))/s")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 50, alignment: .leading)
            Divider()
                .frame(height: 26)
            // Everything round the cloth put away, to watch it sewn with
            // nothing over it: on while it is, and back as it was once
            // this is off (or the player closed).
            BarButton(
                panelsHidden ? "Show panels" : "Hide panels", symbol: "arrow.up.left.and.arrow.down.right", isOn: panelsHidden
            ) {
                panelsHidden.toggle()
            }
            .accessibilityIdentifier("player-hide-panels")
            button("Close player", symbol: "xmark") { model.closePlayer() }
        }
    }

    private func button(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        BarButton(title, symbol: symbol, action: action)
    }

    /// Something the player can show, to turn on or off: named, and
    /// marked while it's on.
    private func show(_ what: PlayerShow, _ title: LocalizedStringKey, symbol: String) -> some View {
        let on = model.playerShows.contains(what)
        return Button {
            model.togglePlayerShow(what)
        } label: {
            Label(title, systemImage: symbol)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .foregroundStyle(on ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.plainIcon))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(on ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.07)), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Something to mark along the player's bar: what, and after how many
/// stitches.
private struct PlayerMark: Equatable {
    var at: Int
    var kind: PlayerEvent.Kind
    /// How far aside of its place it's drawn, for two at one place to be
    /// told apart: no way, alone.
    var shift: CGFloat = 0
}

/// Where things happen along the player's bar, each a small picture over
/// the place: scissors where the thread is cut, a pause where the machine
/// stops, a drop where another thread begins.
private struct PlayerMarks: View {
    let marks: [PlayerMark]
    let total: Int

    /// No more of them than can be told apart.
    private static let most = 240

    var body: some View {
        GeometryReader { room in
            ZStack(alignment: .topLeading) {
                ForEach(Array(marks.prefix(Self.most).enumerated()), id: \.offset) { _, mark in
                    Image(systemName: Self.symbol(of: mark.kind))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                        .offset(x: (total > 0 ? room.size.width * CGFloat(mark.at) / CGFloat(total) : 0) - 7 + mark.shift)
                        .accessibilityLabel(Self.name(of: mark.kind))
                        .accessibilityIdentifier(Self.identifier(of: mark.kind))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private static func symbol(of kind: PlayerEvent.Kind) -> String {
        switch kind {
        case .trim: "scissors"
        case .stop: "pause.fill"
        case .color: "drop.fill"
        case .jump, .run: "circle"
        }
    }

    private static func name(of kind: PlayerEvent.Kind) -> LocalizedStringKey {
        switch kind {
        case .trim: "Trim"
        case .stop: "Stop"
        case .color: "Color change"
        case .jump, .run: "Jump stitches"
        }
    }

    private static func identifier(of kind: PlayerEvent.Kind) -> String {
        switch kind {
        case .trim: "player-mark-trim"
        case .stop: "player-mark-stop"
        case .color: "player-mark-color"
        case .jump, .run: "player-mark-jump"
        }
    }
}

/// The threads a design is sewn in, side by side, each as long as its
/// stitches are many; faint past where the needle has got to, with a mark
/// there. A touch on it, or dragged along it, is where to go.
private struct PlayerTimeline: View {
    let blocks: [(thread: ThreadColor, stitches: Int)]
    let at: Int
    let total: Int
    let scrub: (Int) -> Void

    var body: some View {
        GeometryReader { room in
            let width = room.size.width
            let done = total > 0 ? width * CGFloat(at) / CGFloat(total) : 0
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        Rectangle()
                            .fill(block.thread.color)
                            .frame(width: total > 0 ? width * CGFloat(block.stitches) / CGFloat(total) : 0)
                            .overlay(alignment: .trailing) {
                                // (A line where one thread ends and the next begins.)
                                Rectangle().fill(.background).frame(width: 1.5)
                            }
                    }
                }
                .frame(height: 14)
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.18), lineWidth: 1))
                // What's yet to sew, faint.
                Rectangle()
                    .fill(.background.opacity(0.66))
                    .frame(width: max(width - done, 0), height: 14)
                    .frame(width: width, alignment: .trailing)
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                // The needle.
                Capsule()
                    .fill(.primary)
                    .frame(width: 4, height: 26)
                    .overlay(Capsule().strokeBorder(.background, lineWidth: 1))
                    .offset(x: min(max(done - 2, 0), max(width - 4, 0)))
            }
            .frame(height: room.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    guard total > 0, width > 0 else { return }
                    scrub(Int((CGFloat(total) * min(max(drag.location.x / width, 0), 1)).rounded()))
                }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Timeline")
        .accessibilityValue(Text(verbatim: "\(at) / \(total)"))
        .accessibilityIdentifier("player-timeline")
        .accessibilityAdjustableAction { way in
            scrub(way == .increment ? at + 1 : at - 1)
        }
    }
}
