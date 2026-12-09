//! The eraser: what's left of an area, or of a line, once a band as wide
//! as the eraser has been rubbed along it. A filled shape loses the area
//! under the band (and may be left in pieces, or with a hole in it), a
//! line is cut where the band passes over it.

use crate::curve::{flat, path_in, path_out, places_in, places_out};
use crate::{area_of, holes_in};
use broidy_engine::geom::{Area, FillRule, Point, Polygon, polyline};
use broidy_engine::model::Eraser;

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

/// An area too small to keep, mm²: a speck against the eraser's edge
/// would be sewn as a speck.
const SLIVER: f64 = 0.05;
/// How near what's left keeps to its shape, mm: as few points as say the
/// same shape (it's sewn from them).
const KEPT: f64 = 0.03;
/// The narrowest an eraser is, mm.
const NARROWEST: f64 = 0.2;

/// A part of next to nothing: a speck, or a thread of a shape.
fn slight(part: &Polygon) -> bool {
    let around: f64 = part.rings().map(|ring| polyline::length(&polyline::closed(ring))).sum();
    let area = part.area();
    area < 1.0 || area < around * 0.1
}

/// The eraser, `size` mm across: round, a disc; `square`, a square that
/// stays upright on the cloth as it goes.
fn eraser(size: f32, square: bool) -> Eraser {
    let size = (size as f64).max(NARROWEST);
    if square { Eraser::square(size) } else { Eraser::round(size) }
}

/// A ring thinned to the points it needs. None, left with less than a
/// shape.
fn thinned(ring: &[Point]) -> Option<Vec<u8>> {
    let mut kept = polyline::simplify(&polyline::closed(ring), KEPT);
    kept.pop();
    (kept.len() >= 3).then(|| places_out(&kept))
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
    let Some(ring) = area_of(&samples, exact) else {
        return untouched;
    };
    let holes = holes_in(&holes);
    let rule = if holes.is_empty() { FillRule::NonZero } else { FillRule::EvenOdd };
    let mut rings = vec![ring];
    rings.extend(holes);
    let rubbed = eraser(size, square).rubbed(&places_in(&line));
    if rubbed.is_empty() {
        return untouched;
    }
    let whole = Area::from_rings(&rings, rule);
    let left = whole.difference(&rubbed);
    if whole.area() - left.area() <= SLIVER {
        return untouched;
    }
    let pieces = left
        .polygons
        .iter()
        .filter(|part| part.area() > SLIVER && !slight(part))
        .filter_map(|part| {
            Some(AreaPiece {
                outline: thinned(&part.outer)?,
                holes: part.holes.iter().filter_map(|hole| thinned(hole)).collect(),
            })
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
    let untouched = LineErased { touched: false, pieces: Vec::new() };
    let Some(whole) = path_in(&path, closed) else {
        return untouched;
    };
    let eraser = eraser(size, square);
    let line: Vec<Point> = places_in(&line).into_iter().filter(|at| at.is_finite()).collect();
    // (Looked at closely enough along it not to miss where the eraser
    // crossed it.)
    let step = (eraser.size / 4.0).clamp(0.02, 0.25);
    match whole.without(|at| eraser.over(&line, at), step) {
        None => untouched,
        Some(left) => LineErased {
            touched: true,
            pieces: left
                .iter()
                .filter(|piece| !piece.segments.is_empty() && polyline::length(&flat(piece)) >= least as f64)
                .map(path_out)
                .collect(),
        },
    }
}
