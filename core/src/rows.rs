//! A fill's direction line: the shapes one is laid in across a fill (an
//! arc, a peak, a wave) for its rows to follow, a line gone round with the
//! fill's angle, and a point of one dragged.

use crate::curve::{self, Knot};
use broidy_engine::geom::Point;
use std::f64::consts::PI;

/// A shape a fill's direction line can be laid in, so that its rows run
/// that way. Each is laid across the fill the way its rows run, from one
/// side to the other through its middle, bulging up the cloth; laid again
/// on a fill that has it, the other way.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum RowShape {
    /// An arc of a circle: rows in arcs.
    Arc,
    /// Two straight halves that meet in a point: rows in chevrons.
    Peak,
    /// Up once and down once: rows in an S.
    Wave,
}

/// How far down a peak's ends are from its point, of half its width.
const PEAK_FALL: f64 = 0.5;
/// How high a wave goes, of half its width.
const WAVE_HEIGHT: f64 = 0.25;
/// How much of a circle an arc is, degrees. Its ends lean a little under
/// 60° from the way the rows run: rows follow a line no steeper and stay
/// well apart.
const ARC_DEGREES: f64 = 119.0;
/// How near two lines' points and handles are, mm, for them to be one
/// line: what a line kept as `f32`s and laid again is within.
const SAME: f64 = 0.1;

/// The room a shape is laid in: the middle of a fill, the way its rows
/// run and the way up from them, and how far it is from the middle to
/// either side.
struct Room {
    middle: Point,
    along: Point,
    up: Point,
    half: f64,
}

impl Room {
    /// The room of what `ring` goes round, for rows at `angle` (radians);
    /// `over`, with up the other way. None, of nothing wide enough.
    fn of(ring: &[Point], angle: f64, over: bool) -> Option<Room> {
        let along = Point::from_angle(angle);
        let up = if over { along.perp() } else { -along.perp() };
        let reach = |way: Point| {
            let mut ends: Option<(f64, f64)> = None;
            for at in ring {
                let far = at.dot(way);
                ends = Some(ends.map_or((far, far), |(least, most)| (least.min(far), most.max(far))));
            }
            ends
        };
        let (side, height) = (reach(along)?, reach(up)?);
        let half = (side.1 - side.0) / 2.0;
        if !half.is_finite() || half < 0.1 {
            return None;
        }
        let middle = along * ((side.0 + side.1) / 2.0) + up * ((height.0 + height.1) / 2.0);
        Some(Room { middle, along, up, half })
    }

    /// The place `x` along and `y` up from the middle, and a step that
    /// far, each in half widths.
    fn step(&self, x: f64, y: f64) -> Point {
        (self.along * x + self.up * y) * self.half
    }

    fn place(&self, x: f64, y: f64) -> Point {
        self.middle + self.step(x, y)
    }
}

/// A line through `posts`: each a place and the handle the line leaves it
/// by (it comes in by the same, the other way). The ends have the one
/// handle, towards the line.
fn line_through(posts: &[(Point, Point)]) -> Vec<Knot> {
    let last = posts.len().saturating_sub(1);
    posts
        .iter()
        .enumerate()
        .map(|(i, &(p, handle))| Knot {
            p,
            h_in: if i == 0 { p } else { p - handle },
            h_out: if i == last { p } else { p + handle },
        })
        .collect()
}

impl RowShape {
    const ALL: [RowShape; 3] = [RowShape::Arc, RowShape::Peak, RowShape::Wave];

    /// The shape's line in `room`, from one side to the other through
    /// the middle.
    fn line(self, room: &Room) -> Vec<Knot> {
        match self {
            // Straight down to either side from a point at the middle.
            RowShape::Peak => [-1.0, 0.0, 1.0].map(|x: f64| Knot::corner(room.place(x, -PEAK_FALL * x.abs()))).to_vec(),
            // One turn of a sine: a point at each quarter of it, and
            // handles a third of a quarter long that leave each at the
            // sine's own slope there.
            RowShape::Wave => {
                let posts: Vec<(Point, Point)> = (0..=4)
                    .map(|quarter| {
                        let turn = quarter as f64 * PI / 2.0;
                        let x = quarter as f64 / 2.0 - 1.0;
                        let slope = WAVE_HEIGHT * PI * turn.cos();
                        (room.place(x, WAVE_HEIGHT * turn.sin()), room.step(1.0 / 6.0, slope / 6.0))
                    })
                    .collect();
                line_through(&posts)
            }
            // Part of a circle whose top is the middle: its two ends and
            // its top, each half of it one curve.
            RowShape::Arc => {
                let half_turn = ARC_DEGREES.to_radians() / 2.0;
                let radius = 1.0 / half_turn.sin();
                // (How long a handle is, for a curve to be so much of a
                // circle.)
                let handle = radius * 4.0 / 3.0 * (half_turn / 4.0).tan();
                let posts = [-half_turn, 0.0, half_turn].map(|turn: f64| {
                    let at = room.place(radius * turn.sin(), radius * (turn.cos() - 1.0));
                    (at, room.step(handle * turn.cos(), -handle * turn.sin()))
                });
                line_through(&posts)
            }
        }
    }
}

/// Whether two lines are the same one.
fn same(a: &[Knot], b: &[Knot]) -> bool {
    let near = |p: Point, q: Point| p.distance(q) <= SAME;
    a.len() == b.len() && a.iter().zip(b).all(|(a, b)| near(a.p, b.p) && near(a.h_in, b.h_in) && near(a.h_out, b.h_out))
}

/// The line of `shape` across what `ring` goes round, for rows at `angle`
/// (radians); `over`, the other way up.
fn row_line(ring: &[Point], angle: f64, shape: RowShape, over: bool) -> Option<Vec<Knot>> {
    Room::of(ring, angle, over).map(|room| shape.line(&room))
}

/// The line of `shape` to lay on a fill that `has` a line or none: the
/// other way up, where it has this one already.
pub(crate) fn laid(ring: &[Point], angle: f64, shape: RowShape, has: Option<&[Knot]>) -> Option<Vec<Knot>> {
    let line = row_line(ring, angle, shape, false)?;
    match has {
        Some(has) if same(has, &line) => row_line(ring, angle, shape, true),
        _ => Some(line),
    }
}

/// Which shape `line` is as it's laid across `ring` for rows at `angle`
/// (radians), and whether the other way up. None: a line bent by hand.
pub(crate) fn shape_of(ring: &[Point], angle: f64, line: &[Knot]) -> Option<(RowShape, bool)> {
    for shape in RowShape::ALL {
        for over in [false, true] {
            if row_line(ring, angle, shape, over).is_some_and(|laid| same(line, &laid)) {
                return Some((shape, over));
            }
        }
    }
    None
}

/// A direction line gone round with the fill's angle, set from `from` to
/// `to` (degrees). Rows half a turn on are the same rows, so the line
/// goes the shorter way round: a quarter turn at the most. One of the
/// shapes is laid again across the fill, the way up it was; any other
/// line is turned about the middle of its ends.
pub(crate) fn turned(ring: &[Point], line: &[Knot], from: f64, to: f64) -> Option<Vec<Knot>> {
    let asked = to - from;
    let halves = if asked.abs() <= 90.0 { 0.0 } else { (asked / 180.0).round() };
    let by = (asked - 180.0 * halves).to_radians();
    if let Some((shape, over)) = shape_of(ring, from.to_radians(), line) {
        // (Laid for rows half a turn on, a shape is the other way up.)
        let other = halves.rem_euclid(2.0) == 1.0;
        return row_line(ring, to.to_radians(), shape, over != other);
    }
    let about = line.first()?.p.midpoint(line.last()?.p);
    let round = |at: Point| about + (at - about).rotated(by);
    Some(line.iter().map(|knot| Knot { p: round(knot.p), h_in: round(knot.h_in), h_out: round(knot.h_out) }).collect())
}

/// Whether a knot has a handle either way.
fn curved(knot: &Knot) -> bool {
    knot.has_in() || knot.has_out()
}

/// Whether the line goes straight on through its point `k`: no handle at
/// it, none towards it from the points either side, and the three in one
/// line, one after the other.
fn straight_through(line: &[Knot], k: usize) -> bool {
    if k == 0 || k + 1 >= line.len() {
        return false;
    }
    let (before, here, after) = (&line[k - 1], &line[k], &line[k + 1]);
    if curved(here) || before.has_out() || after.has_in() {
        return false;
    }
    let (to, on) = (here.p - before.p, after.p - here.p);
    to.dot(on) > 0.0 && to.cross(on).abs() <= 1e-3 * to.length() * on.length()
}

/// A direction line with its point `k` dragged to `to`. A point between
/// the ends that the line goes smoothly or straight through bends the
/// line: it curves through the point where it is now (a line of three
/// points is the curve through the three). A corner, and an end, move as
/// they are, their handles with them.
pub(crate) fn dragged(mut line: Vec<Knot>, k: usize, to: Point) -> Vec<Knot> {
    if k >= line.len() {
        return line;
    }
    let last = line.len() - 1;
    let bends = k > 0 && k < last && (curve::is_smooth(&line, false, k) || straight_through(&line, k));
    if !bends {
        let by = to - line[k].p;
        let knot = &mut line[k];
        (knot.p, knot.h_in, knot.h_out) = (to, knot.h_in + by, knot.h_out + by);
        return line;
    }
    if line.len() == 3 {
        // (An end with no handle stays a corner.)
        let end = |knot: &Knot| (knot.p, !curved(knot));
        return curve::through(&[end(&line[0]), (to, false), end(&line[2])], false);
    }
    if !curved(&line[k]) {
        line = curve::smoothed(line, false, k);
    }
    line = curve::moved(line, false, k, to);
    // An end beside it that curves comes in off the new curve.
    for beside in [k - 1, k + 1] {
        if (beside == 0 || beside == last) && curved(&line[beside]) {
            line = curve::smoothed(line, false, beside);
        }
    }
    line
}
