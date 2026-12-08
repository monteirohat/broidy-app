//! The line a fill's rows follow, laid for it or bent by hand: an arc, a
//! peak or a wave from side to side of the fill, the line turned as the
//! fill's angle is, a point of it dragged.
//!
//! Adapted from ZigZag (`src/document/paths.rs`, `src/studio/path_edit.rs`;
//! Apache-2.0, see THIRD-PARTY-NOTICES.md): what its Stitch panel's row
//! icons and its Fill Angle tool do to an object of one of its documents,
//! here for an outline on its own. So this file stays under the Apache
//! License 2.0 (LICENSE-APACHE), not the MIT License the rest is under.

use zigzag::bezier::{self, Anchor, SubPath};
use zigzag::geom::{P, Polyline, cross};
use zigzag::stitch::fill::{BEND_STEEPEST, parallel_rows};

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

impl RowShape {
    const ALL: [RowShape; 3] = [RowShape::Arc, RowShape::Peak, RowShape::Wave];
}

/// How far a peak's halves lean from the way across (rise over run: about
/// 27°).
const PEAK_LEAN: f64 = 0.5;
/// How high a wave rises and falls, of half the way across.
const WAVE_RISE: f64 = 0.25;

/// The way across `rings` at `angle` (radians), the way rows at that angle
/// run (`u`), and square to it up the cloth (`up`; `flip`: down); half the
/// way across (`w`), and the middle.
#[derive(Clone, Copy)]
struct Across {
    u: P,
    up: P,
    w: f64,
    mid: P,
}

fn across(rings: &[Polyline], angle: f64, flip: bool) -> Option<Across> {
    let u = P::new(angle.cos(), angle.sin());
    let up = if flip { u.perp() } else { -u.perp() };
    let span = |d: P| {
        rings
            .iter()
            .flatten()
            .map(|q| q.dot(d))
            .fold((f64::MAX, f64::MIN), |(lo, hi), v| (lo.min(v), hi.max(v)))
    };
    let ((x0, x1), (y0, y1)) = (span(u), span(up));
    let w = (x1 - x0) / 2.0;
    if !(w.is_finite() && w >= 1.0) {
        return None;
    }
    let mid = u * ((x0 + x1) / 2.0) + up * ((y0 + y1) / 2.0);
    Some(Across { u, up, w, mid })
}

/// The line of `shape` across `rings`: its middle point in the middle of
/// them.
pub fn row_line(rings: &[Polyline], angle: f64, shape: RowShape, flip: bool) -> Option<SubPath> {
    let a = across(rings, angle, flip)?;
    match shape {
        RowShape::Arc => arc_line(rings, &a),
        RowShape::Peak => Some(peak_line(&a)),
        RowShape::Wave => Some(wave_line(&a)),
    }
}

/// A point `x` along the way across and `y` up from the middle.
fn at(a: &Across, x: f64, y: f64) -> P {
    a.mid + a.u * x + a.up * y
}

/// Two straight halves, the middle point a corner at the top.
fn peak_line(a: &Across) -> SubPath {
    let fall = PEAK_LEAN * a.w;
    SubPath {
        anchors: vec![
            Anchor::corner(at(a, -a.w, -fall)),
            Anchor::corner(a.mid),
            Anchor::corner(at(a, a.w, -fall)),
        ],
        closed: false,
    }
}

/// One whole sine wave, up first: its ends, crest, middle and trough, each
/// quarter one curve (the usual cubic for a quarter of a sine).
fn wave_line(a: &Across) -> SubPath {
    let (w, h) = (a.w, WAVE_RISE * a.w);
    let lead = (0.5112 / std::f64::consts::PI * w, 0.5112 * h);
    let level = (0.5 - 1.0581 / std::f64::consts::PI) * w;
    let pt = |x: f64, y: f64| at(a, x, y);
    let anchor = |x: f64, y: f64, h_in: (f64, f64), h_out: (f64, f64)| Anchor {
        p: pt(x, y),
        h_in: pt(x + h_in.0, y + h_in.1),
        h_out: pt(x + h_out.0, y + h_out.1),
    };
    SubPath {
        anchors: vec![
            anchor(-w, 0.0, (0.0, 0.0), lead),
            anchor(-w / 2.0, h, (-level, 0.0), (level, 0.0)),
            anchor(0.0, 0.0, (-lead.0, lead.1), (lead.0, -lead.1)),
            anchor(w / 2.0, -h, (-level, 0.0), (level, 0.0)),
            anchor(w, 0.0, (-lead.0, -lead.1), (0.0, 0.0)),
        ],
        closed: false,
    }
}

/// An arc of a circle, its middle point in the middle and its ends down
/// from there. It bends as far as a fill's rows follow it as it's laid,
/// up to half a circle, in whole degrees.
fn arc_line(rings: &[Polyline], a: &Across) -> Option<SubPath> {
    let Across { u, up, w, mid } = *a;
    // The arc that goes so far round (degrees).
    let arc = |sweep: f64| -> SubPath {
        let half = sweep.to_radians() / 2.0;
        let r = w / half.sin();
        let c = mid - up * r;
        let at = |t: f64| c + (u * t.sin() + up * t.cos()) * r;
        let way = |t: f64| u * t.cos() - up * t.sin();
        // (Each half of it one curve: 4/3 tan(a quarter of its angle) of
        // the radius.)
        let k = r * 4.0 / 3.0 * (half / 4.0).tan();
        let (a, b) = (at(-half), at(half));
        SubPath {
            anchors: vec![
                Anchor { p: a, h_in: a, h_out: a + way(-half) * k },
                Anchor { p: mid, h_in: mid - u * k, h_out: mid + u * k },
                Anchor { p: b, h_in: b - way(half) * k, h_out: b },
            ],
            closed: false,
        }
    };
    // Rows each a circle about its centre; or each the arc moved across
    // the shape, leaning at its ends no more than such rows may.
    let fits = |sweep: f64| {
        (sweep / 2.0).to_radians().tan() <= BEND_STEEPEST
            || zigzag::svg::flatten_bez(&vec![arc(sweep)])
                .pop()
                .is_some_and(|(line, _)| parallel_rows(rings, &line))
    };
    let mut sweep = 180.0;
    if !fits(sweep) {
        let (mut lo, mut hi) = (0.0, 180.0);
        for _ in 0..12 {
            let at = (lo + hi) / 2.0;
            if fits(at) {
                lo = at;
            } else {
                hi = at;
            }
        }
        sweep = lo.floor();
        while sweep >= 1.0 && !fits(sweep) {
            sweep -= 1.0;
        }
    }
    (sweep >= 1.0).then(|| arc(sweep))
}

/// Whether two lines are the same, point for point and handle for handle,
/// to within what's kept of one and a little.
fn same_line(a: &SubPath, b: &SubPath) -> bool {
    const NEAR: f64 = 1.0;
    a.anchors.len() == b.anchors.len()
        && a.anchors.iter().zip(&b.anchors).all(|(x, y)| {
            x.p.dist(y.p) <= NEAR && x.h_in.dist(y.h_in) <= NEAR && x.h_out.dist(y.h_out) <= NEAR
        })
}

/// `shape` laid across `rings`, whose rows run at `angle` (radians); the
/// other way, where `has` is that line already.
pub fn laid(rings: &[Polyline], angle: f64, shape: RowShape, has: Option<&SubPath>) -> Option<SubPath> {
    let over = row_line(rings, angle, shape, false)?;
    if has.is_some_and(|h| same_line(h, &over)) {
        return Some(row_line(rings, angle, shape, true).unwrap_or(over));
    }
    Some(over)
}

/// Which of the shapes `line` is, as [`laid`] across `rings` at `angle`,
/// if any; and whether it's the other way.
pub fn shape_of(rings: &[Polyline], angle: f64, line: &SubPath) -> Option<(RowShape, bool)> {
    RowShape::ALL.into_iter().find_map(|shape| {
        // (Only a line with as many points can be it.)
        let points = match shape {
            RowShape::Wave => 5,
            _ => 3,
        };
        if line.anchors.len() != points {
            return None;
        }
        [false, true]
            .into_iter()
            .find_map(|flip| row_line(rings, angle, shape, flip).filter(|l| same_line(line, l)).map(|_| (shape, flip)))
    })
}

/// `line` gone round with its fill's angle, set from `from` to `to`
/// (degrees): an arc, peak or wave laid again across the fill at the new
/// angle, the same way up; any other line turned about the middle of its
/// ends.
pub fn turned(rings: &[Polyline], line: &SubPath, from: f64, to: f64) -> Option<SubPath> {
    // (Rows have no way along them: a turn past upright is the shorter one
    // the other way, the line turned over.)
    let raw = to - from;
    let by = if raw.abs() <= 90.0 {
        raw
    } else {
        let by = raw.rem_euclid(180.0);
        if by > 90.0 { by - 180.0 } else { by }
    };
    let over = (raw - by).abs() > 1e-6;
    if let Some((shape, flip)) = shape_of(rings, from.to_radians(), line) {
        return row_line(rings, to.to_radians(), shape, flip != over);
    }
    let (a, b) = (line.anchors.first()?, line.anchors.last()?);
    let c = (a.p + b.p) * 0.5;
    let (sin, cos) = by.to_radians().sin_cos();
    let turn = |q: P| {
        let d = q - c;
        c + P::new(d.x * cos - d.y * sin, d.x * sin + d.y * cos)
    };
    Some(SubPath {
        anchors: line
            .anchors
            .iter()
            .map(|a| Anchor { p: turn(a.p), h_in: turn(a.h_in), h_out: turn(a.h_out) })
            .collect(),
        closed: false,
    })
}

/// Whether point `k` is in a straight stretch of the line: no handles on
/// it or towards it, and its neighbours either side of it in one line.
fn in_a_straight(sp: &SubPath, k: usize) -> bool {
    let (Some(a), Some(m), Some(b)) = (k.checked_sub(1).and_then(|j| sp.anchors.get(j)), sp.anchors.get(k), sp.anchors.get(k + 1))
    else {
        return false;
    };
    let (u, v) = (m.p - a.p, b.p - m.p);
    !m.has_handles() && a.h_out == a.p && b.h_in == b.p && u.dot(v) > 0.0 && cross(u, v).abs() <= 1e-3 * u.len() * v.len()
}

/// Point `k` of the line dragged to `to`. A smooth point between its ends
/// (or one in a straight stretch) bends the line through it, as the
/// curvature tool drags a point; a corner, like a peak's point, and an end
/// just move.
pub fn dragged(line: &mut SubPath, k: usize, to: P) {
    let Some(last) = line.anchors.len().checked_sub(1) else {
        return;
    };
    if k > last {
        return;
    }
    let between = k > 0 && k < last;
    if between && (bezier::curvature_is_smooth(line, k) || in_a_straight(line, k)) {
        if last == 2 {
            // (Three points: the arc of the circle through them, an end
            // that was a corner one still.)
            let ends = [line.anchors[0].has_handles(), line.anchors[2].has_handles()];
            *line = bezier::curvature_spline(
                &[(line.anchors[0].p, !ends[0]), (to, false), (line.anchors[2].p, !ends[1])],
                false,
            );
        } else {
            if !line.anchors[k].has_handles() {
                bezier::curvature_smooth(line, k);
            }
            bezier::curvature_move(line, k, to);
            for end in [k - 1, k + 1] {
                if (end == 0 || end == last) && line.anchors[end].has_handles() {
                    bezier::curvature_smooth(line, end);
                }
            }
        }
    } else {
        let a = &mut line.anchors[k];
        let delta = to - a.p;
        a.p = a.p + delta;
        a.h_in = a.h_in + delta;
        a.h_out = a.h_out + delta;
    }
}
