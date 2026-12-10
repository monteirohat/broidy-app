//! The line a border goes along round something drawn, and the thread
//! it's sewn in: the engine's own border, round the outside of an
//! object's stitches (what it covers, and as far past that as they're
//! carried for the pull).

use crate::curve::{places_in, places_out};
use crate::{StitchSettings, color_of, drawn, holes_in, ladder_pairs, read_samples, thread_of};
use broidy_engine::geom::{Area, FLATTEN_TOLERANCE, FillRule, Path, Point, polyline};
use broidy_engine::model::{Color, Design, FabricPreset, Object, Stitch};

/// The least there is of an outline for a border to go round it, mm:
/// less, and its few stitches would only be a knot.
const LEAST_ROUND: f64 = 4.0;

/// A line round, back to its first point, as places cross the bridge.
fn round(ring: &[Point]) -> Vec<u8> {
    places_out(&polyline::closed(ring))
}

/// The cloth the app sews on: what a design starts on.
fn cloth() -> FabricPreset {
    Design::new("").fabric.preset()
}

/// How far past its outline what's sewn as `s` says is carried for the
/// pull, mm: a fill's rows, a satin's stitches. Nothing, of what's sewn
/// within its outline.
fn pull_of(s: &StitchSettings) -> f64 {
    let stitch = match s.kind {
        crate::StitchKind::Satin => Stitch::Satin(crate::satin_of(s, crate::SATIN_MM)),
        kind if kind.area() => crate::area_stitch(s, Color::BLACK),
        _ => return 0.0,
    };
    Object::new(Path::new(), stitch, Color::BLACK).pull(&cloth())
}

/// The lines of the border the engine sews round an object: round the
/// outside of each part of what its stitches cover, then round the
/// holes in that part.
fn rounds(object: &Object) -> Vec<Vec<u8>> {
    let Some(border) = object.border_past(object.pull(&cloth())) else {
        return Vec::new();
    };
    border.path.flatten(FLATTEN_TOLERANCE).iter().map(|line| round(&line.points)).collect()
}

/// The lines a border goes along round something drawn, as it's sewn
/// ([`crate::stitch_area`]'s `samples`, `holes`, `settings` and `exact`;
/// `column`, [`crate::stitch_column`]'s pairs, of a satin placed as one):
/// round what a fill covers and round each hole in it, round a satin's
/// column from edge to edge. Each `f32` pairs (x mm, y mm), back to its
/// first point: a [`crate::StitchKind::Border`]'s line, and the others it
/// has. None, of what's a line itself (a running stitch has no outline).
#[uniffi::export]
pub fn border_lines(samples: Vec<u8>, holes: Vec<Vec<u8>>, column: Option<Vec<u8>>, settings: StitchSettings, exact: bool) -> Vec<Vec<u8>> {
    if settings.kind == crate::StitchKind::Satin
        && let Some(pairs) = column.as_deref()
    {
        return crate::column(&ladder_pairs(pairs), &settings, Color::BLACK).map(|object| rounds(&object)).unwrap_or_default();
    }
    drawn(&read_samples(&samples), &settings, exact, &holes_in(&holes), Color::BLACK)
        .map(|object| rounds(&object))
        .unwrap_or_default()
}

/// [`border_lines`], of outlines as they are (each `f32` pairs, mm): the
/// letters of a text ([`crate::text_outline`]'s lines, and whether what's
/// between them is filled where a line from there crosses them an odd
/// number of times), a photo's frame. `sewn`: how what's inside them is
/// sewn, where its stitches are carried past them (a text's: the border
/// goes round the outside of them, as [`border_lines`]' does). None:
/// nothing's sewn past them (a photo's frame).
#[uniffi::export]
pub fn border_lines_round(outlines: Vec<Vec<u8>>, even_odd: bool, sewn: Option<StitchSettings>) -> Vec<Vec<u8>> {
    let rings: Vec<Vec<Point>> = outlines.iter().map(|ring| places_in(ring)).filter(|ring| ring.len() >= 3).collect();
    let covered = Area::from_rings(&rings, if even_odd { FillRule::EvenOdd } else { FillRule::NonZero });
    let past = sewn.as_ref().map_or(0.0, pull_of);
    let covered = if past > 0.0 { covered.offset_sharp(past) } else { covered };
    let mut out = Vec::new();
    for part in &covered.polygons {
        for ring in part.rings() {
            if ring.len() >= 3 && polyline::length(&polyline::closed(ring)) >= LEAST_ROUND {
                out.push(round(ring));
            }
        }
    }
    out
}

/// The thread a border is sewn in round something sewn in `rgb`
/// (0xRRGGBB): a dark tone of the same color, not black (round a caramel
/// bear, a dark brown).
#[uniffi::export]
pub fn border_thread(rgb: u32) -> u32 {
    thread_of(color_of(rgb).dark_tone())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::StitchKind;

    /// Places as they cross the bridge, and a pen's path through them.
    fn places(line: &[(f32, f32)]) -> Vec<u8> {
        line.iter().flat_map(|&(x, y)| [x, y]).flat_map(f32::to_le_bytes).collect()
    }

    fn pen(line: &[(f32, f32)]) -> Vec<u8> {
        line.iter().flat_map(|&(x, y)| [x, y, 1.0, 1.0]).flat_map(f32::to_le_bytes).collect()
    }

    fn read(bytes: &[u8]) -> Vec<(f32, f32)> {
        bytes
            .chunks_exact(8)
            .map(|c| (f32::from_le_bytes(c[0..4].try_into().unwrap()), f32::from_le_bytes(c[4..8].try_into().unwrap())))
            .collect()
    }

    /// How long a line is, mm.
    fn long(line: &[(f32, f32)]) -> f32 {
        line.windows(2).map(|w| (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1)).sum()
    }

    fn of(kind: StitchKind) -> StitchSettings {
        StitchSettings { kind, ..crate::unset() }
    }

    #[test]
    fn a_fill_is_bordered_round_its_edge_and_round_the_holes_in_it() {
        // A disc 40 mm across, with a hole 10 mm square in it.
        let disc: Vec<(f32, f32)> = (0..=360).map(|d| (d as f32).to_radians()).map(|t| (20.0 * t.cos(), 20.0 * t.sin())).collect();
        let hole = [(-5.0, -5.0), (5.0, -5.0), (5.0, 5.0), (-5.0, 5.0)];
        let whole = border_lines(pen(&disc), Vec::new(), None, of(StitchKind::Fill), true);
        assert_eq!(whole.len(), 1);
        // Round the outside of its stitches: as far past its edge as its
        // rows are carried for the pull (0.2 mm, left to the engine).
        let across = |line: &[(f32, f32)]| {
            let xs = line.iter().map(|at| at.0);
            xs.clone().fold(f32::MIN, f32::max) - xs.fold(f32::MAX, f32::min)
        };
        assert!((across(&read(&whole[0])) - 40.4).abs() < 0.01, "{}", across(&read(&whole[0])));
        // (Sewn with no pull, on its edge.)
        let on_edge = border_lines(pen(&disc), Vec::new(), None, StitchSettings { pull_mm: Some(0.0), ..of(StitchKind::Fill) }, true);
        assert!((across(&read(&on_edge[0])) - 40.0).abs() < 0.01);
        let pulled = StitchSettings { pull_mm: Some(0.25), ..of(StitchKind::Fill) };
        let lines = border_lines(pen(&disc), vec![places(&hole)], None, pulled, true);
        assert_eq!(lines.len(), 2);
        let (edge, inner) = (read(&lines[0]), read(&lines[1]));
        // Each back where it began: round the disc, and round the hole
        // (inside it by as much, its corners square still).
        assert_eq!((edge[0], inner[0]), (edge[edge.len() - 1], inner[inner.len() - 1]));
        assert!((long(&edge) - 40.5 * std::f32::consts::PI).abs() < 0.5, "{}", long(&edge));
        assert!((long(&inner) - 38.0).abs() < 0.1, "{}", long(&inner));
        assert_eq!(inner.len(), 5);
        // Sewn as a border, the one its line and the other a line it has
        // besides: two pieces of thread, twice round each.
        let sewn = crate::stitch_area(pen(&edge), vec![lines[1].clone()], of(StitchKind::Border), 0x63460a, true);
        assert_eq!(sewn.pieces.len(), 2);
        let (round, square) = (sewn.pieces[0].points as usize, sewn.pieces[1].points as usize);
        // (Round the disc at a radius of 20.25, stitches of 2.4 mm;
        // round the hole, four to a side.)
        assert!((100..=112).contains(&round), "{round} stitches round the disc");
        assert_eq!(square, 2 * 4 * 4);
        let stitches = read(&sewn.points);
        for w in stitches[..round].windows(2).chain(stitches[round..].windows(2)) {
            let length = (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1);
            assert!((0.95..=2.45).contains(&length), "a stitch of {length} mm");
        }
    }

    #[test]
    fn a_border_is_sewn_as_long_and_as_often_as_its_set() {
        let outline = pen(&[(-15.0, -10.0), (15.0, -10.0), (15.0, 10.0), (-15.0, 10.0), (-15.0, -10.0)]);
        let count = |settings: StitchSettings| crate::stitch_stroke(outline.clone(), settings, 0, true).points.len() / 8;
        // Until it's said: 2.4 mm, twice over (44 holes round, each twice).
        assert_eq!(count(of(StitchKind::Border)), 88);
        assert_eq!(count(StitchSettings { passes: Some(1), ..of(StitchKind::Border) }), 45);
        assert_eq!(count(StitchSettings { passes: Some(3), ..of(StitchKind::Border) }), 132);
        // Shorter stitches: more of them.
        assert_eq!(count(StitchSettings { length_mm: Some(1.25), ..of(StitchKind::Border) }), 2 * 2 * (24 + 16));
    }

    #[test]
    fn a_satin_is_bordered_round_its_column_and_a_line_not_at_all() {
        // A satin 4 mm wide, 30 mm along: its border is 30 by 4, and as
        // far past that as its stitches are carried for the pull (0.15
        // mm, left to the engine).
        let line = pen(&[(0.0, 0.0), (10.0, 0.0), (20.0, 0.0), (30.0, 0.0)]);
        let satin = StitchSettings { width_mm: Some(4.0), ..of(StitchKind::Satin) };
        let lines = border_lines(line.clone(), Vec::new(), None, satin.clone(), true);
        assert_eq!(lines.len(), 1);
        let ring = read(&lines[0]);
        assert!((long(&ring) - 69.2).abs() < 0.1, "{}", long(&ring));
        assert!(ring.iter().all(|&(x, y)| (-0.16..=30.16).contains(&x) && (y.abs() - 2.15).abs() < 0.01), "{ring:?}");
        // (Sewn with no pull: 30 by 4.)
        let on_edge = border_lines(line.clone(), Vec::new(), None, StitchSettings { pull_mm: Some(0.0), ..satin }, true);
        assert!((long(&read(&on_edge[0])) - 68.0).abs() < 0.1);
        // One placed as a column: from edge to edge of it, and past.
        let pairs: Vec<u8> = [[0.0f32, -3.0, 1.0, 0.0, 3.0, 1.0], [30.0, -3.0, 1.0, 30.0, 3.0, 1.0]].concat().into_iter().flat_map(f32::to_le_bytes).collect();
        let column = border_lines(Vec::new(), Vec::new(), Some(pairs), of(StitchKind::Satin), true);
        assert_eq!(column.len(), 1);
        assert!((long(&read(&column[0])) - 73.2).abs() < 0.1, "{}", long(&read(&column[0])));
        // A running stitch has nothing round it; nor has a border.
        assert!(border_lines(line.clone(), Vec::new(), None, of(StitchKind::Running), true).is_empty());
        assert!(border_lines(line, Vec::new(), None, of(StitchKind::Border), true).is_empty());
    }

    #[test]
    fn outlines_that_overlap_are_bordered_round_the_outside_of_them_all() {
        // Two boxes 10 mm square, one half over the other, and a third
        // apart from them: two borders, the first round both.
        let one = places(&[(0.0, 0.0), (10.0, 0.0), (10.0, 10.0), (0.0, 10.0)]);
        let other = places(&[(5.0, 0.0), (15.0, 0.0), (15.0, 10.0), (5.0, 10.0)]);
        let apart = places(&[(30.0, 0.0), (40.0, 0.0), (40.0, 10.0), (30.0, 10.0)]);
        let round = |sewn: Option<StitchSettings>| {
            let outlines = vec![one.clone(), other.clone(), apart.clone()];
            let mut lines: Vec<f32> = border_lines_round(outlines, false, sewn).iter().map(|line| long(&read(line))).collect();
            lines.sort_by(f32::total_cmp);
            lines
        };
        let lines = round(None);
        assert_eq!(lines.len(), 2);
        assert!((lines[0] - 40.0).abs() < 0.01 && (lines[1] - 50.0).abs() < 0.01, "{lines:?}");
        // Filled (a text's letters): round the outside of the fill's
        // stitches, 0.2 mm past the outlines, the corners square still.
        let lines = round(Some(of(StitchKind::Fill)));
        assert!((lines[0] - 41.6).abs() < 0.01 && (lines[1] - 51.6).abs() < 0.01, "{lines:?}");
        // Sewn along its lines, nothing's past them.
        assert_eq!(round(Some(of(StitchKind::Running))), round(None));
        // Too little to sew round: none.
        let speck = places(&[(0.0, 0.0), (0.5, 0.0), (0.5, 0.5), (0.0, 0.5)]);
        assert!(border_lines_round(vec![speck], false, None).is_empty());
    }

    #[test]
    fn a_border_is_a_dark_tone_of_what_it_goes_round() {
        // Round the caramel bear, a dark brown.
        assert_eq!(border_thread(0xd0a660), 0x63460a);
        // Never lighter than what it goes round, and not black either.
        let light = |rgb: u32| (rgb >> 16 & 0xff) * 299 + (rgb >> 8 & 0xff) * 587 + (rgb & 0xff) * 114;
        for rgb in [0xffffffu32, 0xd62828, 0x1d2f5f, 0x2e8b57, 0x303030, 0xf2c94c] {
            let border = border_thread(rgb);
            assert!(light(border) < light(rgb), "{border:06x} round {rgb:06x}");
            assert_ne!(border, 0);
        }
    }
}
