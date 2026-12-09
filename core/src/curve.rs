//! A path as it crosses the bridge, and the tools that reshape one: its
//! points, each with the two handles the curve comes into it and leaves
//! it by (at the point itself, where there's none). The engine draws the
//! curves; what's here is a path's points to and from the engine's own
//! kind of path, and the curvature tool's way with a single point.

use broidy_engine::geom::{Anchor, Place, Point, Segment, Subpath, pt};

/// A handle this near its point is none, mm.
const NONE: f64 = 1e-6;

/// A point of a path: where it is, and its handles in and out.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Knot {
    pub p: Point,
    pub h_in: Point,
    pub h_out: Point,
}

impl Knot {
    /// A point with no handles.
    pub fn corner(p: Point) -> Knot {
        Knot { p, h_in: p, h_out: p }
    }

    pub fn has_in(&self) -> bool {
        self.h_in.distance(self.p) > NONE
    }

    pub fn has_out(&self) -> bool {
        self.h_out.distance(self.p) > NONE
    }
}

/// A number of the bridge's: four bytes of an `f32`.
pub(crate) fn number(bytes: &[u8]) -> f64 {
    f32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]) as f64
}

/// A place as it crosses the bridge: an `f32` pair, x mm then y mm.
pub(crate) fn place(bytes: &[u8]) -> Point {
    pt(number(&bytes[0..4]), number(&bytes[4..8]))
}

/// And out again.
pub(crate) fn put(out: &mut Vec<u8>, at: Point) {
    out.extend_from_slice(&(at.x as f32).to_le_bytes());
    out.extend_from_slice(&(at.y as f32).to_le_bytes());
}

/// Places as they cross the bridge: `f32` pairs, x mm then y mm.
pub(crate) fn places_in(points: &[u8]) -> Vec<Point> {
    points.chunks_exact(8).map(place).collect()
}

/// And back.
pub(crate) fn places_out(points: &[Point]) -> Vec<u8> {
    let mut out = Vec::with_capacity(points.len() * 8);
    for &at in points {
        put(&mut out, at);
    }
    out
}

/// A path's points as they cross the bridge: `f32`s, six a point (x, y,
/// the handle in, the handle out, mm).
pub(crate) fn knots_in(points: &[u8]) -> Vec<Knot> {
    points
        .chunks_exact(24)
        .map(|point| Knot {
            p: place(&point[0..8]),
            h_in: place(&point[8..16]),
            h_out: place(&point[16..24]),
        })
        .collect()
}

/// And back.
pub(crate) fn knots_out(knots: &[Knot]) -> Vec<u8> {
    let mut out = Vec::with_capacity(knots.len() * 24);
    for knot in knots {
        for at in [knot.p, knot.h_in, knot.h_out] {
            put(&mut out, at);
        }
    }
    out
}

/// The path through `knots` as the engine has one; `closed`, back to its
/// first. None, of no points.
pub(crate) fn subpath_of(knots: &[Knot], closed: bool) -> Option<Subpath> {
    let (first, rest) = knots.split_first()?;
    let stretch = |a: &Knot, b: &Knot| {
        if a.has_out() || b.has_in() {
            Segment::Cubic(a.h_out, b.h_in, b.p)
        } else {
            Segment::Line(b.p)
        }
    };
    let mut segments: Vec<Segment> = knots.iter().zip(rest).map(|(a, b)| stretch(a, b)).collect();
    if closed
        && let Some(last) = rest.last()
        && (last.has_out() || first.has_in())
    {
        // (A straight way back is the engine's to draw: only a curve
        // back is said.)
        segments.push(Segment::Cubic(last.h_out, first.h_in, first.p));
    }
    Some(Subpath { start: first.p, segments, closed })
}

/// The path at `points`, as the bridge has it, as the engine's.
pub(crate) fn path_in(points: &[u8], closed: bool) -> Option<Subpath> {
    subpath_of(&knots_in(points), closed)
}

/// The engine's path as its points.
pub(crate) fn knots_of(line: &Subpath) -> Vec<Knot> {
    let mut knots = vec![Knot::corner(line.start)];
    let mut at = line.start;
    for segment in &line.segments {
        let (c1, c2, end) = match *segment {
            Segment::Line(p) => (at, p, p),
            Segment::Quad(c, p) => (at.lerp(c, 2.0 / 3.0), p.lerp(c, 2.0 / 3.0), p),
            Segment::Cubic(c1, c2, p) => (c1, c2, p),
        };
        if let Some(last) = knots.last_mut() {
            last.h_out = c1;
        }
        knots.push(Knot { p: end, h_in: c2, h_out: end });
        at = end;
    }
    // A curve back to the start ends at the first point: its handle in.
    if line.closed
        && knots.len() > 2
        && let Some(last) = knots.last().copied()
        && last.p.distance(line.start) < 1e-9
    {
        knots.pop();
        knots[0].h_in = last.h_in;
    }
    knots
}

/// The engine's path as it crosses the bridge.
pub(crate) fn path_out(line: &Subpath) -> Vec<u8> {
    knots_out(&knots_of(line))
}

/// A path's straight pieces, close enough to its curves to sew along.
pub(crate) fn flat(line: &Subpath) -> Vec<Point> {
    line.flatten(broidy_engine::geom::FLATTEN_TOLERANCE)
}

/// The handles of a point the curve goes smoothly through, between the
/// points either side of it: as the engine draws a line through three.
/// None, where they give it no way to go (on top of each other).
fn smooth(before: Point, here: Point, after: Point) -> Option<(Point, Point)> {
    if before.distance(after) < NONE {
        return None;
    }
    let through = |at: Point| Anchor { at, corner: false };
    let line = Subpath::through(&[through(before), through(here), through(after)], false)?;
    let knot = *knots_of(&line).get(1)?;
    (knot.has_in() || knot.has_out()).then_some((knot.h_in, knot.h_out))
}

/// A path's points, the tool's way of going from one to the next.
struct Round<'a> {
    knots: &'a [Knot],
    closed: bool,
}

impl Round<'_> {
    /// The point before `i`, and the one after: none, past an end of an
    /// open path.
    fn before(&self, i: usize) -> Option<usize> {
        let n = self.knots.len();
        if i > 0 {
            Some(i - 1)
        } else {
            (self.closed && n > 2).then(|| n - 1)
        }
    }

    fn after(&self, i: usize) -> Option<usize> {
        let n = self.knots.len();
        if i + 1 < n {
            Some(i + 1)
        } else {
            (self.closed && n > 2).then_some(0)
        }
    }

    /// The curvature tool takes point `i` for a smooth one: its handles
    /// in one line; or, of an end of an open path, a handle at all.
    fn smooth(&self, i: usize) -> bool {
        let Some(knot) = self.knots.get(i) else {
            return false;
        };
        match (self.before(i), self.after(i)) {
            (Some(_), Some(_)) => {
                let (a, b) = (knot.p - knot.h_in, knot.h_out - knot.p);
                knot.has_in() && knot.has_out() && a.cross(b).abs() <= 1e-3 * a.length() * b.length() && a.dot(b) > 0.0
            }
            (None, Some(_)) => knot.has_out(),
            (Some(_), None) => knot.has_in(),
            (None, None) => false,
        }
    }
}

/// The curvature tool's curve through `points` (each with whether it's a
/// corner): smoothly through each that isn't one; back to the first,
/// `closed`.
pub(crate) fn through(points: &[(Point, bool)], closed: bool) -> Vec<Knot> {
    let anchors: Vec<Anchor> = points.iter().map(|&(at, corner)| Anchor { at, corner }).collect();
    match Subpath::through(&anchors, closed) {
        Some(line) => knots_of(&line),
        None => points.iter().map(|&(at, _)| Knot::corner(at)).collect(),
    }
}

/// An open path gone on with, from its end to a new end at `to`. The end
/// it had curves smoothly through its neighbours (`smoothly`), or keeps
/// the curve it came in by and goes on along it.
pub(crate) fn extended(mut knots: Vec<Knot>, to: Point, smoothly: bool) -> Vec<Knot> {
    let Some(n) = knots.len().checked_sub(1) else {
        return vec![Knot::corner(to)];
    };
    let end = knots[n];
    if smoothly {
        if n > 0
            && let Some((h_in, h_out)) = smooth(knots[n - 1].p, end.p, to)
        {
            (knots[n].h_in, knots[n].h_out) = (h_in, h_out);
            // (The point before, where it has no handle of its own,
            // heads for this one's: as a line drawn through them all.)
            if !knots[n - 1].has_out() {
                knots[n - 1].h_out = knots[n - 1].p.midpoint(h_in);
            }
        }
    } else {
        // On along its handle; or along the curve, where it has none.
        let from = if end.has_in() {
            Some(end.h_in)
        } else {
            n.checked_sub(1).map(|k| if knots[k].has_out() { knots[k].h_out } else { knots[k].p })
        };
        if let Some(from) = from
            && end.p.distance(from) > NONE
        {
            knots[n].h_out = end.p + (end.p - from).normalized() * (end.p.distance(to) / 3.0);
        }
    }
    // The new end comes in off the curve, and has nothing beyond it.
    let h_in = if knots[n].has_out() { to.midpoint(knots[n].h_out) } else { to };
    knots.push(Knot { p: to, h_in, h_out: to });
    knots
}

/// A path with its point `i` moved to `to` as the curvature tool drags
/// one: only the two stretches at it change. A smooth point curves
/// through its neighbours again; the handles towards it, and a corner's
/// own, keep the way they point, as long for the stretch as they were.
pub(crate) fn moved(mut knots: Vec<Knot>, closed: bool, i: usize, to: Point) -> Vec<Knot> {
    if i >= knots.len() {
        return knots;
    }
    let (was, smoothly, before, after) = {
        let round = Round { knots: &knots, closed };
        (knots[i], round.smooth(i), round.before(i), round.after(i))
    };
    // A handle that keeps its way, as long for its stretch as it was.
    let scaled = |at: Point, handle: Point, old: f64, new: f64| {
        if old > NONE { at + (handle - at) * (new / old) } else { handle }
    };
    knots[i] = Knot { p: to, h_in: to + (was.h_in - was.p), h_out: to + (was.h_out - was.p) };
    for (j, towards_in) in [(before, false), (after, true)] {
        let Some(j) = j else { continue };
        let near = knots[j];
        let (old, new) = (near.p.distance(was.p), near.p.distance(to));
        // The neighbour's handle on the stretch between them.
        if towards_in {
            knots[j].h_in = scaled(near.p, near.h_in, old, new);
        } else {
            knots[j].h_out = scaled(near.p, near.h_out, old, new);
        }
        if !smoothly {
            // A corner's own, the same.
            if towards_in {
                knots[i].h_out = scaled(to, knots[i].h_out, old, new);
            } else {
                knots[i].h_in = scaled(to, knots[i].h_in, old, new);
            }
        }
    }
    if smoothly {
        match (before, after) {
            (Some(b), Some(a)) => {
                if let Some((h_in, h_out)) = smooth(knots[b].p, to, knots[a].p) {
                    (knots[i].h_in, knots[i].h_out) = (h_in, h_out);
                }
            }
            // An end: in off the curve its neighbour leaves by.
            (None, Some(a)) => knots[i].h_out = if knots[a].has_in() { to.midpoint(knots[a].h_in) } else { to },
            (Some(b), None) => knots[i].h_in = if knots[b].has_out() { to.midpoint(knots[b].h_out) } else { to },
            (None, None) => {}
        }
    }
    knots
}

/// A path with a smooth point more, on the stretch after its point
/// `after`, `along` of the way: the path keeps its shape. On a straight
/// stretch the new point's handles lie along it, so a drag bends the
/// line evenly.
pub(crate) fn inserted(knots: Vec<Knot>, closed: bool, after: usize, along: f64) -> Vec<Knot> {
    let Some(line) = subpath_of(&knots, closed) else {
        return knots;
    };
    let at = Place { segment: after, t: along.clamp(0.0, 1.0) };
    let more = knots_of(&line.inserted(at));
    if more.len() != knots.len() + 1 {
        return knots;
    }
    let mut more = more;
    let new = after + 1;
    if let Some(&knot) = more.get(new)
        && !knot.has_in()
        && !knot.has_out()
    {
        let (a, b) = (more[after].p, more[(new + 1) % more.len()].p);
        if !more[after].has_out() && a.distance(b) > NONE {
            more[new].h_in = knot.p.lerp(a, 1.0 / 3.0);
            more[new].h_out = knot.p.lerp(b, 1.0 / 3.0);
        }
    }
    more
}

/// A path with its point `i` turned between a smooth point and a corner,
/// as the curvature tool has them.
pub(crate) fn turned(mut knots: Vec<Knot>, closed: bool, i: usize) -> Vec<Knot> {
    if i >= knots.len() {
        return knots;
    }
    if is_smooth(&knots, closed, i) {
        knots[i] = Knot::corner(knots[i].p);
        return knots;
    }
    smoothed(knots, closed, i)
}

/// Whether the curvature tool takes point `i` of a path for a smooth
/// one: its handles in one line; or, of an end of an open path, a handle
/// at all.
pub(crate) fn is_smooth(knots: &[Knot], closed: bool, i: usize) -> bool {
    Round { knots, closed }.smooth(i)
}

/// A path with its point `i` a smooth one, as the curvature tool has
/// them: curving through its neighbours; an end, in off the curve its
/// neighbour leaves by.
pub(crate) fn smoothed(mut knots: Vec<Knot>, closed: bool, i: usize) -> Vec<Knot> {
    if i >= knots.len() {
        return knots;
    }
    let (before, after) = {
        let round = Round { knots: &knots, closed };
        (round.before(i), round.after(i))
    };
    let at = knots[i].p;
    match (before, after) {
        (Some(b), Some(a)) => {
            if let Some((h_in, h_out)) = smooth(knots[b].p, at, knots[a].p) {
                (knots[i].h_in, knots[i].h_out) = (h_in, h_out);
            }
        }
        (None, Some(a)) if knots[a].has_in() => knots[i].h_out = at.midpoint(knots[a].h_in),
        (Some(b), None) if knots[b].has_out() => knots[i].h_in = at.midpoint(knots[b].h_out),
        _ => {}
    }
    knots
}

/// A path with the stretch after its point `after` bent, so that the
/// place `along` it (0 to 1) moves by `by`: the handles at its two ends
/// are what move.
pub(crate) fn bent(knots: Vec<Knot>, closed: bool, after: usize, along: f64, by: Point) -> Vec<Knot> {
    let Some(line) = subpath_of(&knots, closed) else {
        return knots;
    };
    let at = Place { segment: after, t: along.clamp(0.0, 1.0) };
    match line.point_at(at) {
        Some(was) => {
            let bent = knots_of(&line.bent(at, was + by));
            if bent.len() == knots.len() { bent } else { knots }
        }
        None => knots,
    }
}
