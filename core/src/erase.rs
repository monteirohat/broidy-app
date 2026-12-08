//! The eraser: what's left of an area, or of a line, once a band as wide
//! as the eraser has been rubbed along it. As ZigZag's Eraser has it: a
//! filled shape loses the area under the band (and may be left in pieces,
//! or with a hole in it), a line is cut where the band passes over it.

use crate::{UNITS, area_of, path_in, places_in, points_out};
use zigzag::boolean;
use zigzag::geom::{FillRule, P, Polyline};

/// One piece of an area: the line round it, and the lines round the
/// holes in it. Each `f32` pairs (x mm, y mm).
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct AreaPiece {
    pub outline: Vec<u8>,
    pub holes: Vec<Vec<u8>>,
}

/// What the eraser left of an area.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct AreaErased {
    /// It rubbed some of it out: otherwise it's as it was, and there are
    /// no pieces here.
    pub touched: bool,
    /// What's left, a piece at a time: none, rubbed out altogether.
    pub pieces: Vec<AreaPiece>,
}

/// What the eraser left of a line.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct LineErased {
    pub touched: bool,
    /// What's left, each a path's points ([`crate::fit_path`]), open.
    pub pieces: Vec<Vec<u8>>,
}

/// An area too small to keep, units²: a speck against the eraser's edge
/// would be sewn as a speck.
const SLIVER: f64 = 5.0;

fn bytes(ring: &[P]) -> Vec<u8> {
    let mut out = Vec::with_capacity(ring.len() * 8);
    for place in ring {
        out.extend_from_slice(&((place.x / UNITS) as f32).to_le_bytes());
        out.extend_from_slice(&((place.y / UNITS) as f32).to_le_bytes());
    }
    out
}

/// How much a part covers: what its outline goes round, less its holes.
fn covers(part: &[Polyline]) -> f64 {
    part.iter()
        .enumerate()
        .map(|(k, ring)| if k == 0 { boolean::ring_area(ring) } else { -boolean::ring_area(ring) })
        .sum::<f64>()
        .max(0.0)
}

/// A part of next to nothing: a speck, or a thread of a shape.
fn slight(part: &[Polyline]) -> bool {
    let around: f64 = part
        .iter()
        .map(|ring| (0..ring.len()).map(|k| ring[k].dist(ring[(k + 1) % ring.len()])).sum::<f64>())
        .sum();
    let area = covers(part);
    area < 100.0 || area < around
}

/// The area under an eraser `size` mm across rubbed along `line` (`f32`
/// pairs, mm; one place is a dab), units. Round, the eraser is a disc;
/// `square`, a square that stays upright on the cloth as it goes.
fn rubbed(line: &[u8], size: f32, square: bool) -> (Vec<P>, Vec<Polyline>) {
    let line = places_in(line);
    let across = (size as f64).max(0.2) * UNITS;
    let region = if square { swept_square(&line, across) } else { boolean::brush_area(&line, across) };
    (line, region)
}

/// What an upright square `across` wide covers, taken along `line`: at
/// each stretch of it, everything between the square at one end and the
/// square at the other.
fn swept_square(line: &[P], across: f64) -> Vec<Polyline> {
    let half = across / 2.0;
    let corners = |at: P| {
        [
            P::new(at.x - half, at.y - half),
            P::new(at.x + half, at.y - half),
            P::new(at.x + half, at.y + half),
            P::new(at.x - half, at.y + half),
        ]
    };
    // (No closer together than makes a difference: a hand's line has
    // hundreds of places.)
    let mut places: Vec<P> = Vec::new();
    for &at in line {
        if places.last().is_none_or(|last| last.dist(at) >= across / 20.0) || Some(&at) == line.last() {
            places.push(at);
        }
    }
    let stamps: Vec<(Vec<Polyline>, FillRule)> = match places.as_slice() {
        [] => Vec::new(),
        [dab] => vec![(vec![corners(*dab).to_vec()], FillRule::NonZero)],
        _ => places
            .windows(2)
            .map(|w| {
                let mut all = corners(w[0]).to_vec();
                all.extend(corners(w[1]));
                (vec![hull(all)], FillRule::NonZero)
            })
            .collect(),
    };
    if stamps.is_empty() { Vec::new() } else { boolean::union(&stamps) }
}

/// The least outline round `points` with no dent in it.
fn hull(mut points: Vec<P>) -> Polyline {
    points.sort_by(|a, b| a.x.total_cmp(&b.x).then(a.y.total_cmp(&b.y)));
    points.dedup_by(|a, b| a.dist(*b) < 1e-9);
    if points.len() < 3 {
        return points;
    }
    let turn = |o: P, a: P, b: P| (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
    let mut out: Vec<P> = Vec::with_capacity(points.len() + 1);
    for pass in 0..2 {
        let start = out.len();
        let order: Box<dyn Iterator<Item = &P>> = if pass == 0 { Box::new(points.iter()) } else { Box::new(points.iter().rev()) };
        for &p in order {
            while out.len() >= start + 2 && turn(out[out.len() - 2], out[out.len() - 1], p) <= 0.0 {
                out.pop();
            }
            out.push(p);
        }
        out.pop();
    }
    out
}

/// Whether a place is inside what rings go round (an odd number of them).
fn inside(rings: &[Polyline], q: P) -> bool {
    let mut odd = false;
    for ring in rings {
        let n = ring.len();
        for k in 0..n {
            let (a, b) = (ring[k], ring[(k + 1) % n]);
            if (a.y > q.y) != (b.y > q.y) && q.x < a.x + (q.y - a.y) / (b.y - a.y) * (b.x - a.x) {
                odd = !odd;
            }
        }
    }
    odd
}

/// (`square`: the eraser is an upright square, not a disc.)
///
/// Rubs an eraser `size` mm across along `line` over the area the stroke
/// `samples` goes round ([`crate::stitch_stroke`]), which has `holes` in
/// it already. What's under it is gone: what's left may be in pieces, and
/// have holes.
#[uniffi::export]
pub fn erase_area(samples: Vec<u8>, exact: bool, holes: Vec<Vec<u8>>, line: Vec<u8>, size: f32, square: bool) -> AreaErased {
    let untouched = AreaErased { touched: false, pieces: Vec::new() };
    let Some(mut area) = area_of(&samples, exact) else {
        return untouched;
    };
    let rule = if holes.is_empty() { FillRule::NonZero } else { FillRule::EvenOdd };
    area.extend(holes.iter().map(|hole| places_in(hole)).filter(|hole| hole.len() >= 3));
    let (_, region) = rubbed(&line, size, square);
    if region.is_empty() {
        return untouched;
    }
    let total = |rings: &[Polyline]| -> f64 { boolean::parts(rings, FillRule::EvenOdd).iter().map(|p| covers(p)).sum() };
    let whole = boolean::normalize(&area, rule);
    let left = boolean::difference(&area, rule, &region);
    if total(&whole) - total(&left) <= SLIVER {
        return untouched;
    }
    let pieces = boolean::parts(&left, FillRule::EvenOdd)
        .into_iter()
        .filter(|part| covers(part) > SLIVER && !slight(part))
        .filter_map(|part| {
            // (As few points as say the same shape: it's sewn from them.)
            let thinned = boolean::simplify_rings(&part, 0.3);
            let mut rings = thinned.into_iter();
            let outline = rings.next().filter(|ring| ring.len() >= 3)?;
            Some(AreaPiece { outline: bytes(&outline), holes: rings.map(|ring| bytes(&ring)).collect() })
        })
        .collect();
    AreaErased { touched: true, pieces }
}

/// Rubs the eraser along `line` over the path `path` (a path's points,
/// back to its first where `closed`): it's cut where the eraser passes
/// over it, and what's left of it is so many open lines. A piece shorter
/// than `least` mm isn't kept.
#[uniffi::export]
pub fn erase_line(path: Vec<u8>, closed: bool, line: Vec<u8>, size: f32, least: f32, square: bool) -> LineErased {
    let (line, region) = rubbed(&line, size, square);
    let reach = (size as f64).max(0.2) * UNITS / 2.0;
    let off = |q: P, a: P, b: P| {
        let ab = b - a;
        let l2 = ab.dot(ab);
        let t = if l2 > 0.0 { ((q - a).dot(ab) / l2).clamp(0.0, 1.0) } else { 0.0 };
        q.dist(a + ab * t)
    };
    let near = |q: P| {
        if square {
            return inside(&region, q);
        }
        match line.as_slice() {
            [] => false,
            [a] => a.dist(q) <= reach,
            _ => line.windows(2).any(|w| off(q, w[0], w[1]) <= reach),
        }
    };
    let whole = vec![path_in(&path, closed)];
    match zigzag::pathtools::erase_near(&whole, &near, least as f64 * UNITS) {
        None => LineErased { touched: false, pieces: Vec::new() },
        Some(left) => LineErased {
            touched: true,
            pieces: left.iter().filter(|piece| piece.anchors.len() >= 2).map(|piece| points_out(&piece.anchors)).collect(),
        },
    }
}
