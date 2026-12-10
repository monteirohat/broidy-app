import CoreGraphics
import Foundation
import BroidyCore

/// A color block of the sewing, as the machine counts them: what's sewn
/// in one thread before it stops for the next.
struct SequenceBlock: Equatable {
    /// Which of the machine's blocks it is, counted from 1: the first and
    /// the last (the same, but for an object that sews several threads:
    /// a tartan, an appliqué's steps).
    var first: Int
    var last: Int
    /// Its thread (the first, of several).
    var thread: ThreadColor
    /// The machine stops before it though the thread's the same as the
    /// block before's: a step of an appliqué.
    var stop = false
    /// How many stitches it is, and how many objects.
    var stitches = 0
    var objects = 0

    /// "3", or "3–4".
    var number: String {
        first == last ? "\(first)" : "\(first)–\(last)"
    }
}

/// An object in the order it's sewn, and the color block it begins, if it
/// begins one.
struct SequenceStep: Identifiable, Equatable {
    var object: StitchObject
    /// Where it comes in the sewing, counted from 1.
    var number: Int
    /// The block it's the first object of (as it is once all its objects
    /// are counted).
    var block: SequenceBlock?
    var id: StitchObject.ID { object.id }
}

extension DesignModel {
    /// How many stitches a minute the time to sew is reckoned at.
    static let stitchesAMinute = 400.0

    /// The design in the order it's sewn (the order of its layers), a
    /// color block at a time: objects one after another in the same
    /// thread are one block; an object that sews several threads is a
    /// block to itself, numbered for all of them. What's hidden isn't
    /// sewn: it's listed where it falls, in no block of its own.
    var sequence: [SequenceStep] {
        var steps: [SequenceStep] = []
        /// The step the block being counted began at, and its thread;
        /// none once an object of several threads has closed it.
        var open: (step: Int, thread: UInt32)?
        var blocks = 0
        /// The object sewn before said the machine stops after it.
        var stopped = false
        for (index, object) in objects.enumerated() {
            var step = SequenceStep(object: object, number: index + 1)
            defer { steps.append(step) }
            guard !object.hidden, object.stitches.count >= 2 else { continue }
            // The threads it's sewn in, one after another, and whether the
            // machine stops before each.
            var runs: [(thread: UInt32, stop: Bool)] = []
            for piece in object.pieces where piece.count > 0 {
                let thread = piece.color ?? object.thread.rgb
                if let last = runs.last, last.thread == thread, !piece.stop {
                    continue
                }
                runs.append((thread, piece.stop))
            }
            if runs.isEmpty {
                runs = [(object.thread.rgb, false)]
            }
            if stopped {
                runs[0].stop = true
            }
            stopped = object.after == .stop
            if runs.count == 1, let at = open, at.thread == runs[0].thread, !runs[0].stop {
                // More of the block that's open.
                steps[at.step].block?.stitches += object.stitches.count
                steps[at.step].block?.objects += 1
                continue
            }
            let thread = runs[0].thread == object.thread.rgb ? object.thread : ThreadColor(rgb: runs[0].thread)
            step.block = SequenceBlock(
                first: blocks + 1, last: blocks + runs.count, thread: thread,
                stop: runs[0].stop && open?.thread == runs[0].thread,
                stitches: object.stitches.count, objects: 1
            )
            blocks += runs.count
            open = runs.count == 1 ? (steps.count, runs[0].thread) : nil
        }
        return steps
    }

    /// How many color blocks the machine sews.
    var colorBlocks: Int {
        sequence.compactMap(\.block).map(\.last).max() ?? 0
    }

    /// About how long it takes to sew, minutes.
    var minutesToSew: Int {
        let sewn = objects.filter { !$0.hidden }.reduce(0) { $0 + $1.stitches.count }
        return Int((Double(sewn) / Self.stitchesAMinute).rounded(.up))
    }

    // MARK: The player

    /// The threads the design is sewn in, one after another, and how many
    /// stitches each is: what the player's bar is divided into. (What's
    /// hidden isn't sewn.)
    var playerBlocks: [(thread: ThreadColor, stitches: Int)] {
        var blocks: [(thread: ThreadColor, stitches: Int)] = []
        var stopped = false
        for object in objects where !object.hidden {
            var counted = 0
            var pieces = object.pieces.map { (count: $0.count, color: $0.color, stop: $0.stop) }
            if pieces.isEmpty {
                pieces = [(object.stitches.count, nil, false)]
            }
            // (The machine stops before it, where the object before says so.)
            if stopped, !pieces.isEmpty {
                pieces[0].stop = true
            }
            stopped = object.after == .stop && object.stitches.count >= 2
            for piece in pieces {
                let count = min(piece.count, object.stitches.count - counted)
                guard count > 0 else { continue }
                counted += count
                let thread = piece.color.map { ThreadColor(rgb: $0) } ?? object.thread
                if let last = blocks.indices.last, blocks[last].thread.rgb == thread.rgb, !piece.stop {
                    blocks[last].stitches += count
                } else {
                    blocks.append((thread, count))
                }
            }
            // (Stitches no piece owns are the object's own thread's.)
            if counted < object.stitches.count {
                blocks.append((object.thread, object.stitches.count - counted))
            }
        }
        return blocks
    }

    /// What happens between one piece of thread and the next, as the
    /// design is sewn, and after how many stitches: the thread is cut (a
    /// trim), the machine stops, or the needle's carried on; whether it's
    /// another thread from there on; and the way the needle goes
    /// meanwhile, without sewing (a jump). (What's hidden isn't sewn.)
    ///
    /// After an object it's what the object says in the sequence, whatever
    /// thread comes next: a cut is a cut, and a stop a stop, before
    /// another thread as before more of the same.
    var playerEvents: [PlayerEvent] {
        var events: [PlayerEvent] = []
        var sewn = 0
        var last: (thread: UInt32, at: CGPoint)?
        /// What the object before said of the thread after it.
        var after: AfterSewn?
        for object in objects where !object.hidden {
            var from = 0
            var pieces = object.pieces.map { (count: $0.count, color: $0.color, stop: $0.stop) }
            if pieces.isEmpty {
                pieces = [(object.stitches.count, nil, false)]
            }
            var first = true
            for piece in pieces {
                let count = min(piece.count, object.stitches.count - from)
                guard count > 0 else { continue }
                let thread = piece.color ?? object.thread.rgb
                if let last {
                    // Between objects, what the first of them says; between
                    // the pieces of one, a cut (or a stop it has of its own).
                    let came = first ? after : nil
                    let another = last.thread != thread
                    let kind: PlayerEvent.Kind = if came == .stop {
                        .stop
                    } else if came == .trim {
                        .trim
                    } else if another {
                        // (Carried on or sewn on to another thread, which
                        // can't be; or a thread of the object's own.)
                        .color
                    } else if piece.stop {
                        .stop
                    } else if came == .jump {
                        .jump
                    } else if came == .run {
                        .run
                    } else {
                        .trim
                    }
                    events.append(PlayerEvent(at: sewn, kind: kind, newThread: another, from: last.at, to: object.stitches[from]))
                }
                first = false
                from += count
                sewn += count
                last = (thread, object.stitches[from - 1])
            }
            sewn += object.stitches.count - from
            if !first {
                after = object.after
            }
        }
        return events
    }

    /// The ways sewn from one object to the next (see `AfterSewn.run`),
    /// to show on the cloth and to count: each the needle points of it,
    /// both ends among them, its thread, and how many stitches are sewn
    /// before it.
    var links: [StitchLink] {
        playerEvents.filter { $0.kind == .run }.compactMap { event in
            guard let thread = thread(sewnAt: event.at) else { return nil }
            return StitchLink(at: event.at, stitches: Stitcher.runToNext(from: event.from, to: event.to), thread: thread)
        }
    }

    /// The thread of the stitch sewn `at` stitches into the design (the
    /// first of an object, where one begins there).
    private func thread(sewnAt at: Int) -> ThreadColor? {
        var before = 0
        for object in objects where !object.hidden {
            if at < before + object.stitches.count {
                var counted = 0
                for piece in object.pieces {
                    counted += piece.count
                    if at - before < counted {
                        return piece.color.map { ThreadColor(rgb: $0) } ?? object.thread
                    }
                }
                return object.thread
            }
            before += object.stitches.count
        }
        return nil
    }

    /// Shows a kind of thing on the player, or doesn't any more.
    func togglePlayerShow(_ show: PlayerShow) {
        if playerShows.contains(show) {
            playerShows.remove(show)
        } else {
            playerShows.insert(show)
        }
    }

    /// The jumps to show on the cloth, while the player is open and shows
    /// them: each from where the thread was to where it's sewn next, and
    /// after how many stitches.
    var playedJumps: [PlayerEvent] {
        // (Not where it's sewn from one to the next: that's stitches.)
        player != nil && playerShows.contains(.jumps) ? playerEvents.filter { $0.kind != .run } : []
    }

    /// The jumps to show on the cloth: the player's, while it's open;
    /// and with it shut, all of them where they're `always` shown.
    func shownJumps(always: Bool) -> [PlayerEvent] {
        if player != nil {
            return playedJumps
        }
        return always ? playerEvents.filter { $0.kind != .run } : []
    }

    /// How many stitches there are to play.
    var playerTotal: Int {
        objects.filter { !$0.hidden }.reduce(0) { $0 + $1.stitches.count }
    }

    /// How many of them the player has sewn: none, with the player shut.
    var played: Int? {
        player.map { min($0.at, playerTotal) }
    }

    /// Opens the player: it sews the design from the first stitch, at a
    /// speed that takes it about a quarter of a minute. Nothing's picked
    /// or drawn while it's open.
    func openPlayer() {
        guard player == nil else { return }
        select([])
        tool = .select
        // (It's stitches it sews: shapes have none to show.)
        if view == .shapes {
            view = .thread
        }
        let speed = min(max(Double(playerTotal) / 15, Player.speeds.lowerBound * 4), Player.speeds.upperBound)
        player = Player(at: 0, on: playerTotal > 0, speed: speed)
        playerClock = 0
    }

    func closePlayer() {
        player = nil
    }

    /// Plays, or pauses. At the end, it plays again from the start.
    func togglePlayer() {
        guard var now = player, playerTotal > 0 else { return }
        if !now.on, now.at >= playerTotal {
            now.at = 0
            playerClock = 0
        }
        now.on.toggle()
        player = now
    }

    /// Time went by, `seconds` of it: so many stitches more are sewn, at
    /// the speed set. At the last, it stops.
    func advancePlayer(by seconds: Double) {
        guard var now = player, now.on else { return }
        playerClock += now.speed * min(max(seconds, 0), 0.25)
        let whole = Int(playerClock)
        guard whole > 0 else { return }
        playerClock -= Double(whole)
        now.at = min(now.at + whole, playerTotal)
        if now.at >= playerTotal {
            now.on = false
        }
        player = now
    }

    /// Goes to stitch `at` of them all, and waits there.
    func scrubPlayer(to at: Int) {
        guard var now = player else { return }
        now.at = min(max(at, 0), playerTotal)
        now.on = false
        playerClock = 0
        player = now
    }

    /// Back to the first stitch, with nothing sewn yet; and waits there.
    func restartPlayer() {
        scrubPlayer(to: 0)
    }

    /// A stitch on, or (less than none) a stitch back; and waits there.
    func stepPlayer(by stitches: Int) {
        guard let now = player else { return }
        scrubPlayer(to: now.at + stitches)
    }

    /// On to where the next thread begins: the end, in the last.
    func skipPlayerToNextColor() {
        guard let now = player else { return }
        var begins = 0
        for block in playerBlocks {
            begins += block.stitches
            if begins > now.at {
                break
            }
        }
        scrubPlayer(to: begins)
    }

    /// Back to where the thread being sewn begins; from there, to where
    /// the one before it does.
    func skipPlayerToPreviousColor() {
        guard let now = player else { return }
        var (begins, before) = (0, 0)
        for block in playerBlocks {
            if begins + block.stitches >= now.at {
                break
            }
            before = begins
            begins += block.stitches
        }
        // (Right where a thread begins, or in the first: the one before.)
        scrubPlayer(to: begins < now.at ? begins : before)
    }

    func setPlayerSpeed(_ speed: Double) {
        player?.speed = min(max(speed, Player.speeds.lowerBound), Player.speeds.upperBound)
    }
}

/// Something that happens between two pieces of thread: after `at`
/// stitches, the needle goes `from` one place `to` another without sewing.
struct PlayerEvent: Equatable {
    enum Kind: Equatable {
        /// The thread is cut.
        case trim
        /// The machine stops: after an object that says so, or at a step
        /// of an appliqué.
        case stop
        /// Another thread is sewn from here, and that's all there is to
        /// say of it.
        case color
        /// The thread isn't cut: the needle's carried on, or it sews on,
        /// to the next object.
        case jump, run
    }

    var at: Int
    var kind: Kind
    /// Another thread is sewn from here (as it always is for `color`).
    var newThread: Bool
    var from: CGPoint
    var to: CGPoint
}

/// A way sewn from one object to the next: its needle points, both ends
/// among them, its thread, and how many stitches are sewn before it.
struct StitchLink: Equatable {
    var at: Int
    var stitches: [CGPoint]
    var thread: ThreadColor
}

/// What the player can show besides the stitches, each turned on or off.
enum PlayerShow: Hashable, CaseIterable {
    /// On the cloth: the way the needle goes between pieces of thread.
    case jumps
    /// On the bar: where the thread is cut, where the machine stops, and
    /// where another thread begins.
    case trims, stops, colors
}

/// The player, open: how many stitches of the design it has sewn, whether
/// it's sewing on, and how many stitches a second.
struct Player: Equatable {
    var at: Int
    var on: Bool
    var speed: Double

    /// How slow and how fast it can be set, stitches a second.
    static let speeds = 5.0...2000.0
}
