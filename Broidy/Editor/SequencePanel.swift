import SwiftUI
import BroidyCore

/// Down the right side, as the layers are: the order the design is sewn
/// in, a color block at a time (as ZigZag's Sequence has it). A bar for
/// each block, with its number at the machine, its thread and how many
/// stitches it is; under it, the objects it sews. An object dragged is
/// sewn elsewhere in the order.
struct SequencePanel: View {
    let model: DesignModel
    let onClose: () -> Void

    var body: some View {
        let steps = model.sequence
        VStack(spacing: 0) {
            HStack {
                Text("Sequence")
                    .font(.title3.weight(.bold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .background(.quaternary, in: Circle())
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close")
            }
            .padding(.leading, 18)
            .padding(.trailing, 6)
            .padding(.vertical, 4)

            Divider()

            if steps.isEmpty {
                Text("Nothing drawn yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(28)
                Spacer(minLength: 0)
            } else {
                summary
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                // Scrolling once they don't fit.
                List {
                    ForEach(steps) { step in
                        VStack(spacing: 0) {
                            if let block = step.block {
                                bar(block)
                            }
                            HStack(spacing: 0) {
                                LayerRow(number: step.number, object: step.object, picked: false)
                                    .accessibilityIdentifier("sequence-\(step.number)")
                                // What the thread does once it's sewn: said of
                                // every object but the last.
                                if step.number < steps.count {
                                    AfterButton(after: step.object.after, number: step.number) {
                                        model.setAfter($0, for: step.object.id)
                                    }
                                }
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
                        .listRowBackground(Color.clear)
                    }
                    .onMove { from, to in model.resequence(from: from, to: to) }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .environment(\.defaultMinListRowHeight, 0)
                // (The handles to drag by are always there.)
                .environment(\.editMode, .constant(.active))
                .frame(maxHeight: .infinity)
            }
        }
        .frame(width: SidePanel.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sequence-panel")
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 4)
    }

    /// The whole of it, in a line: how many color blocks, how many
    /// stitches, and about how long at the machine.
    private var summary: some View {
        HStack(spacing: 6) {
            Text("\(model.colorBlocks) colors")
            Text(verbatim: "·")
            Text("\(model.stitchCount) stitches")
            Text(verbatim: "·")
            Text("~\(model.minutesToSew) min")
        }
        .font(.footnote)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sequence-summary")
    }

    /// A color block's bar: its number at the machine, its thread, and
    /// how many stitches it is.
    private func bar(_ block: SequenceBlock) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: block.number)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .frame(minWidth: 28, minHeight: 24)
                .background(.tint, in: Capsule())
            Circle()
                .fill(block.thread.color)
                .overlay(Circle().strokeBorder(.black.opacity(0.18), lineWidth: 1))
                .frame(width: 20, height: 20)
            // (A little smaller, a long name: "Azul-marinho".)
            block.thread.title
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if block.stop {
                Label("Stop", systemImage: "pause.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text("\(block.stitches) stitches")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sequence-block-\(block.number)")
    }
}

/// What the thread does once an object is sewn, to say: a button that
/// shows which it is, and offers the others (as ZigZag's Sequence does).
private struct AfterButton: View {
    let after: AfterSewn
    let number: Int
    let set: (AfterSewn) -> Void
    @State private var choosing = false

    private static let all: [AfterSewn] = [.trim, .jump, .run, .stop]

    var body: some View {
        Button {
            choosing = true
        } label: {
            AfterIcon(after: after)
                .foregroundStyle(after == .trim ? AnyShapeStyle(Color.plainIcon) : AnyShapeStyle(.tint))
                .frame(width: 34, height: 34)
                .background(.quaternary.opacity(0.7), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("After this object")
        .accessibilityValue(Text(Self.name(of: after)))
        .accessibilityIdentifier("after-\(number)")
        .popover(isPresented: $choosing, arrowEdge: .trailing) {
            VStack(spacing: 2) {
                ForEach(Self.all, id: \.self) { way in
                    Button {
                        set(way)
                        choosing = false
                    } label: {
                        HStack(spacing: 12) {
                            AfterIcon(after: way)
                                .frame(width: 24, height: 24)
                            Text(Self.name(of: way))
                            Spacer(minLength: 8)
                            Image(systemName: "checkmark")
                                .font(.footnote.weight(.semibold))
                                .opacity(way == after ? 1 : 0)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                        .foregroundStyle(way == after ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.plainIcon))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(way == after ? .isSelected : [])
                }
            }
            .padding(8)
            .frame(width: 250)
            .presentationCompactAdaptation(.popover)
        }
    }

    static func name(of after: AfterSewn) -> LocalizedStringKey {
        switch after {
        case .trim: "Trim After"
        case .jump: "Jump to Next"
        case .run: "Run to Next"
        case .stop: "Stop"
        }
    }
}

/// A picture of what the thread does after an object: scissors, for a
/// cut; an arc, carried over; a line of stitches, sewn on; a square, the
/// machine stopped.
private struct AfterIcon: View {
    let after: AfterSewn

    var body: some View {
        switch after {
        case .trim:
            Image(systemName: "scissors").font(.system(size: 15, weight: .medium))
        case .stop:
            Image(systemName: "stop.fill").font(.system(size: 13, weight: .medium))
        case .jump, .run:
            Way(sewn: after == .run)
                .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                .frame(width: 20, height: 14)
        }
    }

    /// From one place to another: over in an arc, or straight along in
    /// stitches.
    private nonisolated struct Way: Shape {
        let sewn: Bool

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let (from, to) = (CGPoint(x: rect.minX + 2, y: rect.maxY - 3), CGPoint(x: rect.maxX - 2, y: rect.maxY - 3))
            if sewn {
                // Three stitches, a dot at each needle point.
                let y = rect.midY
                let xs = [rect.minX + 2, rect.minX + rect.width / 3 + 0.7, rect.maxX - rect.width / 3 - 0.7, rect.maxX - 2]
                for (a, b) in zip(xs, xs.dropFirst()) {
                    path.move(to: CGPoint(x: a + 2.4, y: y))
                    path.addLine(to: CGPoint(x: b - 2.4, y: y))
                }
                for x in xs {
                    path.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8))
                }
            } else {
                path.move(to: from)
                path.addQuadCurve(to: to, control: CGPoint(x: rect.midX, y: rect.minY - 4))
                for end in [from, to] {
                    path.addEllipse(in: CGRect(x: end.x - 0.9, y: end.y - 0.9, width: 1.8, height: 1.8))
                }
            }
            return path
        }
    }
}
