//! Sashiko: an area sewn over with one of the patterns of Japanese
//! hand-stitching, in a running stitch.
//!
//! A pattern is lines that meet at points (the corners of its triangles,
//! where its circles cross): what of them lies inside the area is sewn as
//! one line of thread wherever the lines hang together, going back over
//! as little of itself as it can. The stitches are laid out along each
//! line of the pattern the same way wherever it is, so the pattern is as
//! even sewn as drawn: where lines only cross, the thread goes over the
//! crossing in the middle of a stitch and the needle doesn't go down
//! there; where the pattern turns, it does.

use crate::UNITS;
use std::collections::{BinaryHeap, HashMap};
use zigzag::geom::{FillRule, P, Polyline};

/// The patterns.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub enum SashikoPattern {
    /// Hemp leaf: six-pointed stars of triangles, each with lines from
    /// its middle to its corners.
    Asanoha,
    /// Scales: triangles.
    Uroko,
    /// Tortoise shell: hexagons.
    Kikko,
    /// Well curb: pairs of lines across and down.
    Igeta,
    /// Linked manji: a key fret, on the slant.
    Sayagata,
    /// Blue ocean waves: arcs, each on the tops of the two under it.
    Seigaiha,
    /// Fishing net: waves that touch.
    Amime,
    /// Seven treasures: circles, each over a quarter of the next.
    Shippo,
    /// Arrow feathers: lines with slants between them, one way and the
    /// other by turns.
    Yabane,
    /// Rising steam: waves that swell apart and draw together.
    Tatewaku,
}

/// How large a pattern is and how long its stitches are until it's said,
/// mm, and how large and long they can be.
pub(crate) const SCALE_MM: f64 = 8.0;
pub(crate) const LENGTH_MM: f64 = 2.5;
const SCALES: (f64, f64) = (3.0, 40.0);
const LENGTHS: (f64, f64) = (1.0, 6.0);
/// A piece the edge of the area leaves of a line of the pattern is kept
/// when it's this long, mm; and lines that hang together and are apart
/// from the rest (a bit of the pattern in a corner of the area), when
/// there's as much of them as this many times the pattern's size: less
/// isn't worth cutting the thread for.
const LEAST_PIECE: f64 = 1.0;
const LEAST_PART: f64 = 1.0;
/// Two points this near are the same point of the pattern, mm.
const SAME: f64 = 0.02;
/// The thread goes straight on through a point where it turns less than
/// this (degrees): the needle needn't go down there.
const STRAIGHT: f64 = 20.0;

type Pt = (f64, f64);

fn apart(a: Pt, b: Pt) -> f64 {
    ((a.0 - b.0).powi(2) + (a.1 - b.1).powi(2)).sqrt()
}

fn towards(a: Pt, b: Pt, t: f64) -> Pt {
    (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t)
}

fn long(line: &[Pt]) -> f64 {
    line.windows(2).map(|w| apart(w[0], w[1])).sum()
}

/// The way from `a` to `b`, a step long.
fn way(a: Pt, b: Pt) -> Pt {
    let d = apart(a, b).max(1e-12);
    ((b.0 - a.0) / d, (b.1 - a.1) / d)
}

/// The lines of a pattern `s` mm large that may reach the box from `lo`
/// to `hi`, each from one point of the pattern to the next (where lines
/// meet, cross or turn). The pattern is laid out from (0, 0).
fn drawn(pattern: SashikoPattern, s: f64, lo: Pt, hi: Pt) -> Vec<Vec<Pt>> {
    use SashikoPattern::*;
    use std::f64::consts::{FRAC_1_SQRT_2, PI, TAU};
    let mut lines: Vec<Vec<Pt>> = Vec::new();
    // (Kept, what may reach the box.)
    let mut keep = |line: Vec<Pt>| {
        let (mut least, mut most) = (line[0], line[0]);
        for q in &line {
            least = (least.0.min(q.0), least.1.min(q.1));
            most = (most.0.max(q.0), most.1.max(q.1));
        }
        if most.0 >= lo.0 && least.0 <= hi.0 && most.1 >= lo.1 && least.1 <= hi.1 {
            lines.push(line);
        }
    };
    // The whole numbers from the one at or under `from / step` to the one
    // at or over `to / step`, and one more each side.
    let span = |from: f64, to: f64, step: f64| ((from / step).floor() as i64 - 1)..=((to / step).ceil() as i64 + 1);
    // The points i (a, 0) + j (b, h) about the box.
    let lattice = |a: f64, b: f64, h: f64| -> Vec<Pt> {
        let mut points = Vec::new();
        for j in span(lo.1, hi.1, h) {
            let across = j as f64 * b;
            for i in span(lo.0 - across, hi.0 - across, a) {
                points.push((i as f64 * a + across, j as f64 * h));
            }
        }
        points
    };
    // Part of a circle about `c`, from one angle to another.
    let arc = |c: Pt, r: f64, from: f64, to: f64, steps: usize| -> Vec<Pt> {
        (0..=steps)
            .map(|k| from + (to - from) * k as f64 / steps as f64)
            .map(|t| (c.0 + r * t.cos(), c.1 + r * t.sin()))
            .collect()
    };
    match pattern {
        Asanoha | Uroko => {
            // Triangles `s` a side, level at the bottom.
            let h = s * 3f64.sqrt() / 2.0;
            for p in lattice(s, s / 2.0, h) {
                let (q, r, far) = ((p.0 + s, p.1), (p.0 + s / 2.0, p.1 + h), (p.0 + 1.5 * s, p.1 + h));
                keep(vec![p, q]);
                keep(vec![p, r]);
                keep(vec![q, r]);
                if pattern == Asanoha {
                    // From the middle of each to its corners.
                    let up = ((p.0 + q.0 + r.0) / 3.0, (p.1 + q.1 + r.1) / 3.0);
                    let down = ((q.0 + r.0 + far.0) / 3.0, (q.1 + r.1 + far.1) / 3.0);
                    for corner in [p, q, r] {
                        keep(vec![up, corner]);
                    }
                    for corner in [q, r, far] {
                        keep(vec![down, corner]);
                    }
                }
            }
        }
        Kikko => {
            // Hexagons `s` across, a point up: of each, the three sides
            // to its right (the others are its neighbours').
            let side = s / 3f64.sqrt();
            for c in lattice(s, s / 2.0, 1.5 * side) {
                let (top, bottom) = ((c.0, c.1 - side), (c.0, c.1 + side));
                let (upper, lower) = ((c.0 + s / 2.0, c.1 - side / 2.0), (c.0 + s / 2.0, c.1 + side / 2.0));
                keep(vec![top, upper]);
                keep(vec![upper, lower]);
                keep(vec![lower, bottom]);
            }
        }
        Igeta => {
            // Two lines close together every `s`, across and down.
            let places = |from: f64, to: f64| -> Vec<f64> {
                span(from, to, s).flat_map(|k| [k as f64 * s - 0.15 * s, k as f64 * s + 0.15 * s]).collect()
            };
            let (xs, ys) = (places(lo.0, hi.0), places(lo.1, hi.1));
            for &y in &ys {
                for x in xs.windows(2) {
                    keep(vec![(x[0], y), (x[1], y)]);
                }
            }
            for &x in &xs {
                for y in ys.windows(2) {
                    keep(vec![(x, y[0]), (x, y[1])]);
                }
            }
        }
        Sayagata => {
            // Manji, left- and right-handed by turns, each joined to the
            // four about it by a line that steps aside on its way: an
            // arm, a hook, the way across, a hook, an arm. Laid out
            // square, and then turned an eighth of a turn.
            let u = 0.3 * s;
            let turned = |q: Pt| ((q.0 - q.1) * FRAC_1_SQRT_2, (q.0 + q.1) * FRAC_1_SQRT_2);
            let back = |q: Pt| ((q.0 + q.1) * FRAC_1_SQRT_2, (q.1 - q.0) * FRAC_1_SQRT_2);
            let corners = [back(lo), back((hi.0, lo.1)), back(hi), back((lo.0, hi.1))];
            let least = corners.iter().fold((f64::MAX, f64::MAX), |m, q| (m.0.min(q.0), m.1.min(q.1)));
            let most = corners.iter().fold((f64::MIN, f64::MIN), |m, q| (m.0.max(q.0), m.1.max(q.1)));
            for j in span(least.1, most.1, 4.0 * u) {
                for i in span(least.0, most.0, 4.0 * u) {
                    let (x, y) = (i as f64 * 4.0 * u, j as f64 * 4.0 * u);
                    let hand = if (i + j).rem_euclid(2) == 0 { 1.0 } else { -1.0 };
                    let across = [(0.0, 0.0), (u, 0.0), (u, -hand * u), (3.0 * u, -hand * u), (3.0 * u, 0.0), (4.0 * u, 0.0)];
                    let down = [(0.0, 0.0), (0.0, u), (hand * u, u), (hand * u, 3.0 * u), (0.0, 3.0 * u), (0.0, 4.0 * u)];
                    for path in [across, down] {
                        for step in path.windows(2) {
                            keep(vec![turned((x + step[0].0, y + step[0].1)), turned((x + step[1].0, y + step[1].1))]);
                        }
                    }
                }
            }
        }
        Seigaiha => {
            // Half circles `s` across, each row half a one along from
            // the last and resting on its tops: of each, a quarter up to
            // its top and a quarter down from it.
            let r = s / 2.0;
            for j in span(lo.1, hi.1 + r, r) {
                let along = if j.rem_euclid(2) == 1 { r } else { 0.0 };
                for i in span(lo.0 - along, hi.0 - along, s) {
                    let c = (i as f64 * s + along, j as f64 * r);
                    keep(arc(c, r, PI, 1.5 * PI, 8));
                    keep(arc(c, r, 1.5 * PI, TAU, 8));
                }
            }
        }
        Amime => {
            // Waves `s` long, each the other way up from the last and
            // touching it: from one touch to the next.
            let (h, half) = (s / 3.0, s / 2.0);
            for j in span(lo.1, hi.1, h) {
                let up = if j.rem_euclid(2) == 0 { 1.0 } else { -1.0 };
                for m in span(lo.0, hi.0, half) {
                    let from = s / 4.0 + m as f64 * half;
                    keep((0..=8)
                        .map(|k| from + half * k as f64 / 8.0)
                        .map(|x| (x, j as f64 * h + up * h / 2.0 * (TAU * x / s).sin()))
                        .collect());
                }
            }
        }
        Shippo => {
            // Circles every `s`, each through the middles of the four
            // squares about it: a quarter at a time, between those.
            let r = s * FRAC_1_SQRT_2;
            for j in span(lo.1, hi.1, s) {
                for i in span(lo.0, hi.0, s) {
                    let c = (i as f64 * s, j as f64 * s);
                    for quarter in 0..4 {
                        let from = PI / 4.0 + quarter as f64 * PI / 2.0;
                        keep(arc(c, r, from, from + PI / 2.0, 10));
                    }
                }
            }
        }
        Yabane => {
            // Lines down every half `s`, and between them slants, down
            // to the right of one and up to the right of the next.
            let (w, step) = (s / 2.0, s / 2.0);
            for i in span(lo.0, hi.0, w) {
                let x = i as f64 * w;
                let odd = i.rem_euclid(2) == 1;
                let (here, there) = if odd { (step, 0.0) } else { (0.0, step) };
                for k in span(lo.1 - step, hi.1, step) {
                    let y = k as f64 * step;
                    keep(vec![(x, y + here), (x, y + here + step)]);
                    keep(vec![(x, y + here), (x + w, y + there)]);
                }
            }
        }
        Tatewaku => {
            // Waves down, each the other way round from the last: they
            // swell apart and draw together, and don't touch.
            let (w, swell, half) = (s / 2.0, 0.19 * s, 0.75 * s);
            for i in span(lo.0 - swell, hi.0 + swell, w) {
                let side = if i.rem_euclid(2) == 0 { 1.0 } else { -1.0 };
                for m in span(lo.1, hi.1, half) {
                    let from = m as f64 * half;
                    keep((0..=8)
                        .map(|k| from + half * k as f64 / 8.0)
                        .map(|y| (i as f64 * w + side * swell * (PI * y / half).sin(), y))
                        .collect());
                }
            }
        }
    }
    lines
}

/// An area, to tell what's inside it and where a line crosses its edge:
/// its sides, and which of them reach each of the rows it's cut into.
struct Area {
    sides: Vec<(Pt, Pt)>,
    rows: Vec<Vec<u32>>,
    top: f64,
    row: f64,
    even_odd: bool,
    /// Which sides the search going on has come on already.
    met: Vec<u32>,
    search: u32,
}

impl Area {
    fn new(rings: &[Vec<Pt>], even_odd: bool) -> Area {
        let mut sides = Vec::new();
        for ring in rings.iter().filter(|ring| ring.len() >= 3) {
            for k in 0..ring.len() {
                let (a, b) = (ring[k], ring[(k + 1) % ring.len()]);
                if apart(a, b) > 1e-9 {
                    sides.push((a, b));
                }
            }
        }
        let top = sides.iter().map(|s| s.0.1.min(s.1.1)).fold(f64::MAX, f64::min);
        let bottom = sides.iter().map(|s| s.0.1.max(s.1.1)).fold(f64::MIN, f64::max);
        let count = (((bottom - top).max(0.0) / 1.0).ceil() as usize).clamp(1, 4000);
        let row = ((bottom - top) / count as f64).max(1e-6);
        let mut rows = vec![Vec::new(); count];
        for (k, side) in sides.iter().enumerate() {
            let (from, to) = (side.0.1.min(side.1.1), side.0.1.max(side.1.1));
            let (first, last) = (((from - top) / row).floor() as usize, ((to - top) / row).floor() as usize);
            for r in first.min(count - 1)..=last.min(count - 1) {
                rows[r].push(k as u32);
            }
        }
        let met = vec![0; sides.len()];
        Area { sides, rows, top, row, even_odd, met, search: 0 }
    }

    fn row_of(&self, y: f64) -> Option<usize> {
        let r = ((y - self.top) / self.row).floor();
        (r >= 0.0 && (r as usize) < self.rows.len()).then_some(r as usize)
    }

    fn inside(&self, p: Pt) -> bool {
        let Some(r) = self.row_of(p.1) else {
            return false;
        };
        let mut round = 0i32;
        for &k in &self.rows[r] {
            let (a, b) = self.sides[k as usize];
            if (a.1 <= p.1) != (b.1 <= p.1) {
                let x = a.0 + (p.1 - a.1) / (b.1 - a.1) * (b.0 - a.0);
                if x > p.0 {
                    round += if b.1 > a.1 { 1 } else { -1 };
                }
            }
        }
        if self.even_odd { round % 2 != 0 } else { round != 0 }
    }

    /// How far along the way from `a` to `b` (0 to 1) it crosses the
    /// edge, in order.
    fn crossings(&mut self, a: Pt, b: Pt) -> Vec<f64> {
        let mut at = Vec::new();
        let (from, to) = (a.1.min(b.1), a.1.max(b.1));
        let count = self.rows.len() as f64;
        let first = ((from - self.top) / self.row).floor();
        let last = ((to - self.top) / self.row).floor();
        if last < 0.0 || first >= count {
            return at;
        }
        self.search += 1;
        let d = (b.0 - a.0, b.1 - a.1);
        for r in first.max(0.0) as usize..=(last.min(count - 1.0) as usize) {
            for &k in &self.rows[r] {
                if self.met[k as usize] == self.search {
                    continue;
                }
                self.met[k as usize] = self.search;
                let (p, q) = self.sides[k as usize];
                let e = (q.0 - p.0, q.1 - p.1);
                let cross = d.0 * e.1 - d.1 * e.0;
                if cross.abs() < 1e-12 {
                    continue;
                }
                let t = ((p.0 - a.0) * e.1 - (p.1 - a.1) * e.0) / cross;
                let u = ((p.0 - a.0) * d.1 - (p.1 - a.1) * d.0) / cross;
                if t > 1e-9 && t < 1.0 - 1e-9 && (0.0..=1.0).contains(&u) {
                    at.push(t);
                }
            }
        }
        at.sort_by(f64::total_cmp);
        at
    }

    /// What of a line is inside: its pieces, and of each whether it
    /// begins where the line does and ends where it does (not at the
    /// edge).
    fn within(&mut self, line: &[Pt]) -> Vec<(Vec<Pt>, bool, bool)> {
        let mut out = Vec::new();
        let mut piece: Vec<Pt> = Vec::new();
        let mut whole = false;
        for (k, w) in line.windows(2).enumerate() {
            let (a, b) = (w[0], w[1]);
            let mut from = 0.0;
            for to in self.crossings(a, b).into_iter().chain([1.0]) {
                if to - from < 1e-9 {
                    continue;
                }
                if self.inside(towards(a, b, (from + to) / 2.0)) {
                    if piece.is_empty() {
                        piece.push(towards(a, b, from));
                        whole = k == 0 && from == 0.0;
                    }
                    piece.push(towards(a, b, to));
                } else if !piece.is_empty() {
                    out.push((std::mem::take(&mut piece), whole, false));
                }
                from = to;
            }
        }
        if !piece.is_empty() {
            out.push((piece, whole, true));
        }
        out
    }
}

/// The lines of a pattern as they hang together: the points they meet
/// at, and each line from one of them to another.
#[derive(Default)]
struct Net {
    at: Vec<Pt>,
    near: HashMap<(i64, i64), Vec<u32>>,
    lines: Vec<Vec<Pt>>,
    ends: Vec<(u32, u32)>,
}

impl Net {
    fn point(&mut self, p: Pt) -> u32 {
        let cell = ((p.0 / (2.0 * SAME)).floor() as i64, (p.1 / (2.0 * SAME)).floor() as i64);
        for dx in -1..=1 {
            for dy in -1..=1 {
                if let Some(there) = self.near.get(&(cell.0 + dx, cell.1 + dy)) {
                    if let Some(&same) = there.iter().find(|&&n| apart(self.at[n as usize], p) < SAME) {
                        return same;
                    }
                }
            }
        }
        self.at.push(p);
        let index = (self.at.len() - 1) as u32;
        self.near.entry(cell).or_default().push(index);
        index
    }

    fn add(&mut self, line: Vec<Pt>) {
        let (a, b) = (self.point(line[0]), self.point(line[line.len() - 1]));
        if a != b {
            self.lines.push(line);
            self.ends.push((a, b));
        }
    }

    /// Which way line `l` leaves its end at point `n`.
    fn leaving(&self, l: u32, n: u32) -> Pt {
        let line = &self.lines[l as usize];
        if self.ends[l as usize].0 == n {
            way(line[0], line[1])
        } else {
            way(line[line.len() - 1], line[line.len() - 2])
        }
    }

    fn other(&self, l: u32, n: u32) -> u32 {
        let (a, b) = self.ends[l as usize];
        if a == n { b } else { a }
    }
}

/// A point to come to next, nearest first.
struct Next(f64, u32);

impl PartialEq for Next {
    fn eq(&self, other: &Next) -> bool {
        self.0 == other.0
    }
}
impl Eq for Next {}
impl PartialOrd for Next {
    fn partial_cmp(&self, other: &Next) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Next {
    fn cmp(&self, other: &Next) -> std::cmp::Ordering {
        other.0.total_cmp(&self.0)
    }
}

/// Where the needle goes down along a line `l` of the net, between its
/// ends (which aren't among them), from its first end to its last: the
/// stitches about `length` long. At an end that's a point the needle
/// goes down in (`hard`), a whole stitch from it; at one the thread
/// only passes over, half a one, so the stitch over that point is as
/// long as the others.
fn stitched(line: &[Pt], hard: (bool, bool), length: f64) -> Vec<Pt> {
    let whole = long(line);
    let (first, last) = (if hard.0 { 0.0 } else { 0.5 }, if hard.1 { 0.0 } else { 0.5 });
    let least = if hard.0 && hard.1 { 1.0 } else { 0.0 };
    let mut count = (whole / length - first - last).round().max(least);
    // (A short line between points the thread only passes over would
    // be one long stitch from the line before it to the one after.)
    if whole / (count + first + last) > 1.4 * length {
        count += 1.0;
    }
    let step = whole / (count + first + last);
    let mut out = Vec::new();
    let (mut k, mut gone) = (0usize, 0.0);
    for i in 0..=count as usize {
        let along = (first + i as f64) * step;
        if along < 1e-6 || along > whole - 1e-6 {
            continue;
        }
        while k + 2 < line.len() && gone + apart(line[k], line[k + 1]) < along {
            gone += apart(line[k], line[k + 1]);
            k += 1;
        }
        let span = apart(line[k], line[k + 1]).max(1e-12);
        out.push(towards(line[k], line[k + 1], ((along - gone) / span).clamp(0.0, 1.0)));
    }
    out
}

/// The needle points of a pattern over an area, in the order they're
/// sewn: a line of them for each part of the pattern that hangs together
/// (the thread is cut between them). Engine units.
///
/// `rings`: the area's outline and the lines round its holes; `scale`:
/// how large the pattern is, mm; `length`: how long its stitches are, mm;
/// `angle`: how far it's turned, degrees, the way a clock's hands go;
/// `passes`: how many times each stitch is sewn (1, 3 or 5: a bean
/// stitch).
pub(crate) fn sewn(
    rings: &[Polyline],
    rule: FillRule,
    pattern: SashikoPattern,
    scale: f64,
    length: f64,
    angle: f64,
    passes: u32,
) -> Vec<Polyline> {
    let scale = if scale.is_finite() { scale.clamp(SCALES.0, SCALES.1) } else { SCALE_MM };
    let length = if length.is_finite() { length.clamp(LENGTHS.0, LENGTHS.1) } else { LENGTH_MM };
    let angle = if angle.is_finite() { angle.to_radians() } else { 0.0 };
    let passes = if passes >= 5 { 5 } else if passes >= 2 { 3 } else { 1 };
    let Some(outline) = rings.first().filter(|ring| ring.len() >= 3) else {
        return Vec::new();
    };
    // The pattern is laid out from the middle of the area (of what its
    // outline goes round: it stays where it is on the shape as that's
    // moved and turned), and turned about it.
    let middle = middle_of(outline);
    let (sin, cos) = angle.sin_cos();
    let into = |q: &P| -> Pt {
        let d = ((q.x - middle.0) / UNITS, (q.y - middle.1) / UNITS);
        (d.0 * cos + d.1 * sin, d.1 * cos - d.0 * sin)
    };
    let out = |q: Pt| -> P { P::new(middle.0 + (q.0 * cos - q.1 * sin) * UNITS, middle.1 + (q.0 * sin + q.1 * cos) * UNITS) };
    let rings: Vec<Vec<Pt>> = rings.iter().map(|ring| ring.iter().map(into).collect()).collect();
    let net = net_of(&rings, rule == FillRule::EvenOdd, pattern, scale);
    let from = rings[0][0];
    walked(&net, length, LEAST_PART * scale, from)
        .into_iter()
        .map(|holes| again(&holes, passes).into_iter().map(out).collect())
        .collect()
}

/// The middle of what a ring goes round, engine units (of its corners,
/// where it goes round nothing).
fn middle_of(ring: &[P]) -> Pt {
    let (mut area, mut x, mut y) = (0.0, 0.0, 0.0);
    for k in 0..ring.len() {
        let (a, b) = (ring[k], ring[(k + 1) % ring.len()]);
        let cross = a.x * b.y - b.x * a.y;
        area += cross;
        x += (a.x + b.x) * cross;
        y += (a.y + b.y) * cross;
    }
    if area.abs() < 1e-6 {
        let n = ring.len() as f64;
        return (ring.iter().map(|q| q.x).sum::<f64>() / n, ring.iter().map(|q| q.y).sum::<f64>() / n);
    }
    (x / (3.0 * area), y / (3.0 * area))
}

/// What of a pattern is inside an area (mm, the pattern laid out from
/// (0, 0)), as the lines that hang together.
fn net_of(rings: &[Vec<Pt>], even_odd: bool, pattern: SashikoPattern, scale: f64) -> Net {
    let mut net = Net::default();
    let points = rings.iter().flatten();
    let (lo, hi) = points.fold(((f64::MAX, f64::MAX), (f64::MIN, f64::MIN)), |(lo, hi), q| {
        ((lo.0.min(q.0), lo.1.min(q.1)), (hi.0.max(q.0), hi.1.max(q.1)))
    });
    // (Not of an area so large for the pattern that it's past sewing.)
    if !(hi.0 > lo.0 && hi.1 > lo.1) || (hi.0 - lo.0) * (hi.1 - lo.1) / (scale * scale) > 40_000.0 {
        return net;
    }
    let mut area = Area::new(rings, even_odd);
    for line in drawn(pattern, scale, lo, hi) {
        for (piece, begins, ends) in area.within(&line) {
            // (A stub the edge leaves is nothing to sew.)
            if (begins && ends) || long(&piece) >= LEAST_PIECE {
                net.add(piece);
            }
        }
    }
    net
}

/// A net sewn: for each part of it that hangs together, the needle
/// points along one line of thread that goes over all of it, back over
/// as little as it can. The parts in the order that's the least way from
/// one to the next, beginning near `from`.
fn walked(net: &Net, length: f64, least: f64, from: Pt) -> Vec<Vec<Pt>> {
    let count = net.at.len();
    let mut about: Vec<Vec<u32>> = vec![Vec::new(); count];
    for (l, &(a, b)) in net.ends.iter().enumerate() {
        about[a as usize].push(l as u32);
        about[b as usize].push(l as u32);
    }
    // The needle goes down in a point unless the lines there are all
    // straight on from one another, two by two (they only cross).
    let hard: Vec<bool> = (0..count as u32)
        .map(|n| {
            let ways: Vec<Pt> = about[n as usize].iter().map(|&l| net.leaving(l, n)).collect();
            let mut paired = vec![false; ways.len()];
            for i in 0..ways.len() {
                if paired[i] {
                    continue;
                }
                let across = (i + 1..ways.len()).find(|&j| !paired[j] && ways[i].0 * ways[j].0 + ways[i].1 * ways[j].1 < -0.98);
                match across {
                    Some(j) => (paired[i], paired[j]) = (true, true),
                    None => return true,
                }
            }
            false
        })
        .collect();
    let between: Vec<Vec<Pt>> = (0..net.lines.len())
        .map(|l| {
            let (a, b) = net.ends[l];
            stitched(&net.lines[l], (hard[a as usize], hard[b as usize]), length)
        })
        .collect();
    // The parts that hang together.
    let mut part = vec![u32::MAX; count];
    let mut parts: Vec<Vec<u32>> = Vec::new();
    for n in 0..count {
        if part[n] != u32::MAX || about[n].is_empty() {
            continue;
        }
        let which = parts.len() as u32;
        let mut members = vec![n as u32];
        part[n] = which;
        let mut next = 0;
        while next < members.len() {
            let m = members[next];
            next += 1;
            for &l in &about[m as usize] {
                let o = net.other(l, m);
                if part[o as usize] == u32::MAX {
                    part[o as usize] = which;
                    members.push(o);
                }
            }
        }
        parts.push(members);
    }
    let sizes: Vec<f64> = {
        let mut sizes = vec![0.0; parts.len()];
        for (l, &(a, _)) in net.ends.iter().enumerate() {
            sizes[part[a as usize] as usize] += long(&net.lines[l]);
        }
        sizes
    };
    let mut left: Vec<usize> = (0..parts.len()).filter(|&p| sizes[p] >= least).collect();
    let mut out = Vec::new();
    let mut here = from;
    // (Kept from one part to the next: how far each point is, the way
    // it's come to by, and which search found that.)
    let mut far = vec![0.0f64; count];
    let mut by = vec![u32::MAX; count];
    let mut found = vec![0u32; count];
    let mut search = 0u32;
    while !left.is_empty() {
        // The part with a point to begin at nearest here: one where an
        // odd number of lines meet, where it has any (a line of thread
        // has to begin or end at such a point, or go over a line twice).
        let odd = |n: u32| about[n as usize].len() % 2 == 1;
        let mut best: Option<(f64, usize, u32)> = None;
        for (slot, &p) in left.iter().enumerate() {
            let any_odd = parts[p].iter().any(|&n| odd(n));
            for &n in parts[p].iter().filter(|&&n| !any_odd || odd(n)) {
                let d = apart(here, net.at[n as usize]);
                if best.is_none_or(|(least, _, _)| d < least) {
                    best = Some((d, slot, n));
                }
            }
        }
        let Some((_, slot, start)) = best else {
            break;
        };
        let p = left.swap_remove(slot);
        // Each line once, and again where it has to be gone back over:
        // the points where an odd number meet are joined two by two,
        // each to the nearest along the lines, and the way between them
        // is gone over twice. (All but the one it begins at and one
        // more, where it ends.)
        let mut uses: Vec<Vec<u32>> = Vec::new();
        let mut used_at: HashMap<u32, usize> = HashMap::new();
        for &n in &parts[p] {
            used_at.insert(n, uses.len());
            uses.push(about[n as usize].clone());
        }
        let mut open: HashMap<u32, bool> = parts[p].iter().filter(|&&n| odd(n) && n != start).map(|&n| (n, true)).collect();
        let mut odds: Vec<u32> = open.keys().copied().collect();
        odds.sort_by(|&a, &b| {
            let (p, q) = (net.at[a as usize], net.at[b as usize]);
            p.1.total_cmp(&q.1).then(p.0.total_cmp(&q.0))
        });
        for &n in &odds {
            if !open[&n] {
                continue;
            }
            search += 1;
            let mut heap = BinaryHeap::new();
            (far[n as usize], by[n as usize], found[n as usize]) = (0.0, u32::MAX, search);
            heap.push(Next(0.0, n));
            let mut mate = None;
            while let Some(Next(d, m)) = heap.pop() {
                if d > far[m as usize] {
                    continue;
                }
                if m != n && open.get(&m) == Some(&true) {
                    mate = Some(m);
                    break;
                }
                for &l in &about[m as usize] {
                    let o = net.other(l, m);
                    let to = d + long(&net.lines[l as usize]);
                    if found[o as usize] != search || to < far[o as usize] {
                        (far[o as usize], by[o as usize], found[o as usize]) = (to, l, search);
                        heap.push(Next(to, o));
                    }
                }
            }
            // (The last of them has none left to be joined to: there
            // the thread ends.)
            let Some(mut m) = mate else {
                continue;
            };
            open.insert(n, false);
            open.insert(m, false);
            while m != n {
                let l = by[m as usize];
                let o = net.other(l, m);
                uses[used_at[&m]].push(l);
                uses[used_at[&o]].push(l);
                m = o;
            }
        }
        // One line of thread over all of that: on from each point by a
        // way not yet gone, the straightest there is; and where there's
        // none left, back to the last point that has one.
        let mut stack: Vec<(u32, Option<(u32, u32)>)> = vec![(start, None)];
        let mut trail: Vec<(u32, u32, u32)> = Vec::new();
        while let Some(&(v, via)) = stack.last() {
            let ways = &mut uses[used_at[&v]];
            if ways.is_empty() {
                stack.pop();
                if let Some((l, came)) = via {
                    trail.push((l, came, v));
                }
                continue;
            }
            let pick = match via {
                Some((l, _)) => {
                    let heading = net.leaving(l, v);
                    let straight = |c: u32| {
                        let w = net.leaving(c, v);
                        -(heading.0 * w.0 + heading.1 * w.1)
                    };
                    (0..ways.len()).max_by(|&i, &j| straight(ways[i]).total_cmp(&straight(ways[j]))).unwrap_or(0)
                }
                None => 0,
            };
            let l = ways.swap_remove(pick);
            let o = net.other(l, v);
            let back = &mut uses[used_at[&o]];
            if let Some(i) = back.iter().position(|&c| c == l) {
                back.swap_remove(i);
            }
            stack.push((o, Some((l, v))));
        }
        trail.reverse();
        // And the needle points along it.
        let mut holes = vec![net.at[start as usize]];
        let push = |holes: &mut Vec<Pt>, q: Pt| {
            if holes.last().is_none_or(|&last| apart(last, q) > 1e-6) {
                holes.push(q);
            }
        };
        for (k, &(l, came, to)) in trail.iter().enumerate() {
            let along = &between[l as usize];
            if net.ends[l as usize].0 == came {
                along.iter().for_each(|&q| push(&mut holes, q));
            } else {
                along.iter().rev().for_each(|&q| push(&mut holes, q));
            }
            // In the point it comes to, where the needle goes down
            // there anyway, or the thread turns, or ends.
            let turns = match trail.get(k + 1) {
                Some(&(next, _, _)) => {
                    let (heading, onward) = (net.leaving(l, to), net.leaving(next, to));
                    -(heading.0 * onward.0 + heading.1 * onward.1) < STRAIGHT.to_radians().cos()
                }
                None => true,
            };
            if hard[to as usize] || turns {
                push(&mut holes, net.at[to as usize]);
            }
        }
        if holes.len() >= 2 {
            here = holes[holes.len() - 1];
            out.push(holes);
        }
    }
    out
}

/// A line of needle points with each stitch sewn `passes` times (an odd
/// number): there, back and there again.
fn again(holes: &[Pt], passes: u32) -> Vec<Pt> {
    if passes <= 1 || holes.len() < 2 {
        return holes.to_vec();
    }
    let mut out = vec![holes[0]];
    for w in holes.windows(2) {
        for pass in 0..passes {
            out.push(if pass % 2 == 0 { w[1] } else { w[0] });
        }
    }
    out
}

/// A pattern `scale` mm large as it's drawn over a box `width` by
/// `height` mm, laid out from its middle: its lines, each `f32` pairs
/// (x mm, y mm) from the box's top left corner. For a picture of the
/// pattern to choose it by.
#[uniffi::export]
pub fn sashiko_preview(pattern: SashikoPattern, width: f32, height: f32, scale: f32) -> Vec<Vec<u8>> {
    let (w, h) = ((width as f64).clamp(1.0, 500.0), (height as f64).clamp(1.0, 500.0));
    let scale = (scale as f64).clamp(1.0, 200.0);
    let (lo, hi) = ((-w / 2.0, -h / 2.0), (w / 2.0, h / 2.0));
    let mut area = Area::new(&[vec![lo, (hi.0, lo.1), hi, (lo.0, hi.1)]], false);
    let mut out = Vec::new();
    for line in drawn(pattern, scale, lo, hi) {
        for (piece, _, _) in area.within(&line) {
            let mut bytes = Vec::with_capacity(piece.len() * 8);
            for q in piece {
                bytes.extend_from_slice(&((q.0 - lo.0) as f32).to_le_bytes());
                bytes.extend_from_slice(&((q.1 - lo.1) as f32).to_le_bytes());
            }
            out.push(bytes);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const ALL: [SashikoPattern; 10] = [
        SashikoPattern::Asanoha,
        SashikoPattern::Uroko,
        SashikoPattern::Kikko,
        SashikoPattern::Igeta,
        SashikoPattern::Sayagata,
        SashikoPattern::Seigaiha,
        SashikoPattern::Amime,
        SashikoPattern::Shippo,
        SashikoPattern::Yabane,
        SashikoPattern::Tatewaku,
    ];

    /// A box `w` by `h` mm about the middle, engine units.
    fn box_of(w: f64, h: f64) -> Polyline {
        [(-w / 2.0, -h / 2.0), (w / 2.0, -h / 2.0), (w / 2.0, h / 2.0), (-w / 2.0, h / 2.0)]
            .iter()
            .map(|&(x, y)| P::new(x * UNITS, y * UNITS))
            .collect()
    }

    /// How much line of a pattern there is inside a box, mm.
    fn drawn_in(pattern: SashikoPattern, w: f64, h: f64, scale: f64) -> f64 {
        let ring: Vec<Pt> = box_of(w, h).iter().map(|q| (q.x / UNITS, q.y / UNITS)).collect();
        let net = net_of(&[ring], false, pattern, scale);
        net.lines.iter().map(|line| long(line)).sum()
    }

    fn sewn_length(lines: &[Polyline]) -> f64 {
        lines.iter().map(|line| line.windows(2).map(|w| w[0].dist(w[1])).sum::<f64>()).sum::<f64>() / UNITS
    }

    #[test]
    fn every_pattern_is_sewn_over_all_of_itself_inside_the_area() {
        for pattern in ALL {
            let lines = sewn(&[box_of(60.0, 40.0)], FillRule::NonZero, pattern, 8.0, 2.5, 0.0, 1);
            assert!(!lines.is_empty(), "{pattern:?}: nothing sewn");
            // Inside the box, all of it.
            for q in lines.iter().flatten() {
                assert!(q.x.abs() <= 300.01 && q.y.abs() <= 200.01, "{pattern:?}: a stitch at {q:?}");
            }
            // Every line of the pattern gone over, and not much of it
            // more than once.
            let (drawn, sewn) = (drawn_in(pattern, 60.0, 40.0, 8.0), sewn_length(&lines));
            assert!(drawn > 200.0, "{pattern:?}: {drawn} mm of pattern");
            assert!(sewn > drawn * 0.97, "{pattern:?}: {sewn} mm sewn of {drawn}");
            assert!(sewn < drawn * 1.6, "{pattern:?}: {sewn} mm sewn of {drawn}");
            // In stitches about as long as they're set, none of them long.
            let stitches: Vec<f64> = lines.iter().flat_map(|line| line.windows(2).map(|w| w[0].dist(w[1]) / UNITS)).collect();
            let longest = stitches.iter().copied().fold(0.0, f64::max);
            let mean = stitches.iter().sum::<f64>() / stitches.len() as f64;
            assert!(longest < 4.3, "{pattern:?}: a stitch of {longest} mm");
            assert!((1.5..=3.2).contains(&mean), "{pattern:?}: stitches of {mean} mm");
        }
    }

    #[test]
    fn a_pattern_whose_lines_all_meet_is_one_line_of_thread() {
        // (All but the waves that don't touch: there, a line each.)
        for pattern in ALL {
            let lines = sewn(&[box_of(60.0, 40.0)], FillRule::NonZero, pattern, 8.0, 2.5, 0.0, 1);
            if pattern == SashikoPattern::Tatewaku {
                // A wave every 4 mm across 60.
                assert!((14..=16).contains(&lines.len()), "{} waves", lines.len());
            } else {
                assert_eq!(lines.len(), 1, "{pattern:?}");
            }
        }
    }

    #[test]
    fn shorter_stitches_are_more_and_a_larger_pattern_fewer() {
        let count = |scale: f64, length: f64, passes: u32| -> usize {
            sewn(&[box_of(60.0, 40.0)], FillRule::NonZero, SashikoPattern::Asanoha, scale, length, 0.0, passes)
                .iter()
                .map(|line| line.len())
                .sum()
        };
        // (One line of thread.)
        let usual = count(8.0, 2.5, 1);
        assert!(count(8.0, 1.5, 1) > usual * 5 / 4);
        assert!(count(16.0, 2.5, 1) < usual * 2 / 3);
        // A bean stitch: each stitch three times, or five.
        assert_eq!(count(8.0, 2.5, 3), 3 * (usual - 1) + 1);
        assert_eq!(count(8.0, 2.5, 5), 5 * (usual - 1) + 1);
    }

    #[test]
    fn where_lines_only_cross_the_needle_doesnt_go_down() {
        // Triangles: six lines through every corner, and the thread over
        // each corner three times. No needle point is there, but for
        // where the thread turns from one line into another.
        let lines = sewn(&[box_of(60.0, 40.0)], FillRule::NonZero, SashikoPattern::Uroko, 8.0, 2.5, 0.0, 1);
        let h = 8.0 * 3f64.sqrt() / 2.0;
        let (mut corners, mut sewn_in) = (0, 0);
        for j in -2i32..=2 {
            for i in -3i32..=3 {
                let corner = P::new((i as f64 * 8.0 + j as f64 * 4.0) * UNITS, j as f64 * h * UNITS);
                if corner.x.abs() > 250.0 {
                    continue;
                }
                corners += 1;
                sewn_in += lines.iter().flatten().filter(|q| q.dist(corner) < 0.5).count();
            }
        }
        assert!(corners >= 25);
        assert!(sewn_in < corners, "the needle goes down {sewn_in} times in {corners} corners");
    }

    #[test]
    fn nothing_is_sewn_in_a_hole_and_the_pattern_turns_with_its_angle() {
        let hole: Polyline = box_of(20.0, 20.0);
        let lines = sewn(&[box_of(60.0, 40.0), hole], FillRule::EvenOdd, SashikoPattern::Igeta, 8.0, 2.5, 0.0, 1);
        assert!(!lines.is_empty());
        for w in lines.iter().flat_map(|line| line.windows(2)) {
            let middle = (w[0] + w[1]) * 0.5;
            assert!(middle.x.abs() >= 99.9 || middle.y.abs() >= 99.9, "a stitch in the hole, at {middle:?}");
        }
        // Lines across and down, a quarter turn round, are the same
        // lines; an eighth, they're on the slant.
        let level = |angle: f64| -> usize {
            sewn(&[box_of(40.0, 40.0)], FillRule::NonZero, SashikoPattern::Igeta, 8.0, 2.5, angle, 1)
                .iter()
                .flat_map(|line| line.windows(2))
                .filter(|w| (w[0].y - w[1].y).abs() < 0.01 && w[0].dist(w[1]) > 1.0)
                .count()
        };
        assert!(level(0.0) > 50);
        assert!(level(90.0).abs_diff(level(0.0)) < 10, "{} and {}", level(90.0), level(0.0));
        assert_eq!(level(45.0), 0);
    }

    #[test]
    fn an_area_is_sewn_as_a_sashiko_and_bordered_as_one() {
        use crate::{StitchKind, StitchSettings};
        // A disc 40 mm across, drawn by hand.
        let pen: Vec<u8> = (0..=360)
            .map(|d| (d as f32).to_radians())
            .flat_map(|t| [20.0 * t.cos(), 20.0 * t.sin(), 1.0, 1.0])
            .flat_map(f32::to_le_bytes)
            .collect();
        let of = |pattern: Option<SashikoPattern>| StitchSettings { kind: StitchKind::Sashiko, sashiko: pattern, ..crate::unset() };
        // The hemp leaf, until another's said; in one piece of thread.
        let leaf = crate::stitch_stroke(pen.clone(), of(None), 0x1D2F5F, false);
        assert_eq!(leaf.points, crate::stitch_stroke(pen.clone(), of(Some(SashikoPattern::Asanoha)), 0x1D2F5F, false).points);
        assert_eq!(leaf.pieces.len(), 1);
        assert!(leaf.points.len() / 8 > 300, "{} stitches", leaf.points.len() / 8);
        // Triangles alone are fewer stitches than triangles with leaves.
        let scales = crate::stitch_stroke(pen.clone(), of(Some(SashikoPattern::Uroko)), 0x1D2F5F, false);
        assert!(scales.points.len() * 3 < leaf.points.len() * 2);
        // Larger, fewer still; and every stitch three times, three times as many.
        let large = StitchSettings { cell_mm: Some(16.0), ..of(Some(SashikoPattern::Uroko)) };
        assert!(crate::stitch_stroke(pen.clone(), large, 0x1D2F5F, false).points.len() * 3 < scales.points.len() * 2);
        let bean = StitchSettings { passes: Some(3), ..of(Some(SashikoPattern::Uroko)) };
        assert_eq!(crate::stitch_stroke(pen.clone(), bean, 0x1D2F5F, false).points.len() / 8, 3 * (scales.points.len() / 8 - 1) + 1);
        // A border goes round what it's sewn over, as round a fill.
        let round = crate::border_lines(pen.clone(), Vec::new(), None, of(None), false);
        assert_eq!(round.len(), 1);
        assert_eq!(round, crate::border_lines(pen, Vec::new(), None, StitchSettings { kind: StitchKind::Fill, ..crate::unset() }, false));
    }

    #[test]
    fn a_pattern_is_drawn_over_a_box_to_choose_it_by() {
        for pattern in ALL {
            let lines = sashiko_preview(pattern, 30.0, 24.0, 8.0);
            assert!(lines.len() >= 12, "{pattern:?}: {} lines", lines.len());
            for line in &lines {
                for pair in line.chunks_exact(8) {
                    let x = f32::from_le_bytes(pair[0..4].try_into().unwrap());
                    let y = f32::from_le_bytes(pair[4..8].try_into().unwrap());
                    assert!((-0.01..=30.01).contains(&x) && (-0.01..=24.01).contains(&y), "{pattern:?}: ({x}, {y})");
                }
            }
        }
    }
}
