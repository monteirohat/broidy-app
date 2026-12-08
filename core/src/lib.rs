//! What Broidy asks of the ZigZag engine: a pen stroke in, needle points out.
//!
//! Points cross the bridge as bytes (little-endian `f32`s), not as lists of
//! records: a stroke is re-stitched on every frame while the pen is down, and
//! bytes are copied across in one piece.

mod border;
mod chart_data;
mod erase;
mod export;
mod kept;
mod open;
mod photo;
mod rows;
mod sashiko;
mod text;

pub use border::{border_lines, border_lines_round, border_thread};
pub use erase::{AreaErased, AreaPiece, LineErased, erase_area, erase_line};
pub use export::{AfterSewn, ExportObject, export_machine, export_svg, run_to_next};
pub use kept::{KeptDesign, KeptObject, KeptPiece, KeptPoint, KeptRung, KeptThread, design_kept, design_of_kept};
pub use open::{OpenedDesign, OpenedObject, open_svg};
pub use photo::{PhotoPicture, photo_picture, photo_picture_kept, stitch_photo};
pub use rows::RowShape;
pub use sashiko::{SashikoPattern, sashiko_preview};
pub use text::{TextAlign, TextKern, TextOutline, TextSettings, stitch_text, text_font, text_fonts, text_outline, use_text_fonts};

use zigzag::design::{self, PlanOptions};
use zigzag::geom::{FillRule, P, Polyline, polyline_length};
use zigzag::params::{Kind, Params};
use zigzag::stitch::satin::{Rails, SatinStyle};
use zigzag::svg::{Geometry, Part, Shape};

uniffi::setup_scaffolding!();

/// Engine units in a millimetre (the engine counts in 0.1 mm).
const UNITS: f64 = 10.0;
/// The pen's path is resampled this far apart before it's smoothed, units.
const RESAMPLE: f64 = 5.0;
/// The narrowest satin that still sews as one, mm.
const MIN_SATIN_MM: f64 = 1.0;
/// The widest a satin stitch can safely reach, mm.
const MAX_SATIN_MM: f64 = 12.0;
/// How wide a satin is until it's told, mm.
const SATIN_MM: f64 = 4.0;
/// How narrow the lightest touch makes a pressure-sensitive satin, as a share
/// of its full width.
const LIGHTEST: f64 = 0.3;
/// A satin with a width of its own at each point has a rung this many points
/// of its path apart (2 mm).
const RUNG_EVERY: usize = 4;
/// How far past the column's sides a rung reaches, units.
const RUNG_PAST: f64 = 1.0;
/// A stroke that ends this near where it began is the outline of an area
/// as it is, units: its last point isn't a corner of its own.
const CLOSES: f64 = 5.0;
/// How far a manual stitch may cut a corner of the pen's path, units.
const MANUAL_TOLERANCE: f64 = 1.5;
/// The shortest the steps of a line can be for it to be stitches as it
/// is, each sewn where it is, and not a line drawn (whose points are
/// closer than a stitch is long).
const MANUAL_LEAST: f64 = 9.0;

/// How a stroke is sewn: ZigZag's kinds of stitch. Some sew along the
/// stroke; the others sew the area it goes round (closed from its end
/// straight back to its start).
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum StitchKind {
    /// A line of stitches along the stroke.
    Running,
    /// Stitches side to side across the stroke.
    Satin,
    /// The area, in rows of stitches.
    Fill,
    /// The area, in rings in from its edge.
    Contour,
    /// Along the stroke, with a prong standing off it every so far.
    Blanket,
    /// A patch of cloth sewn on: where it goes, a tack to hold it, and a
    /// satin over its edge, the machine stopping between them.
    Applique,
    /// The area, in one wandering line.
    Meander,
    /// The area, in rings out from its middle.
    Ripple,
    /// The area, in crosses.
    Cross,
    /// The area, in stripes of two threads across and down.
    Tartan,
    /// The area, in rows of a small drawing repeated, sewn as a running
    /// stitch (the settings' `motif`; with none, it's filled).
    Motif,
    /// A stitch at each corner of the stroke, and nowhere else.
    Manual,
    /// A picture, by its light and dark: one thread in rows across it,
    /// wide where it's dark and a single line where it's light. Sewn of
    /// a picture and its frame ([`stitch_photo`]), not of a stroke.
    Photo,
    /// A border: along the stroke (round it, where it ends where it
    /// began) in a running stitch that goes over its own holes, shorter
    /// round a curve and with a hole in each corner. And along each of the
    /// lines given as its holes, the same.
    Border,
    /// The area, in one of the patterns of sashiko (the settings'
    /// `sashiko`), sewn as a running stitch along its lines.
    Sashiko,
}

/// How the copies of a motif are laid out over an area.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum MotifLayout {
    /// Rows and columns.
    Grid,
    /// Every other row half a copy across.
    Brick,
    /// Every other column half a copy down.
    BrickColumn,
    /// As bricks, the rows closer: as hexagons are packed.
    Hex,
    /// And the columns closer.
    HexColumn,
}

impl StitchKind {
    /// It sews the area the stroke goes round, not the stroke.
    fn area(self) -> bool {
        use StitchKind::*;
        matches!(self, Fill | Contour | Applique | Meander | Ripple | Cross | Tartan | Motif | Sashiko)
    }
}

/// What a satin's stitches look like.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum SatinLook {
    /// Each stitch straight across.
    Plain,
    /// Each stitch across in three, as a shallow S.
    SStitch,
    /// An open zigzag.
    Zigzag,
}

/// How a stroke is sewn. All but the kind can be left out: the engine's
/// usual for the kind is sewn. Each kind reads the ones it has a use for.
#[derive(uniffi::Record, Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct StitchSettings {
    pub kind: StitchKind,
    /// The length of a stitch, mm.
    #[uniffi(default = None)]
    pub length_mm: Option<f64>,
    /// A satin's column, a blanket stitch's prong, an appliqué's cover: how
    /// wide, mm.
    #[uniffi(default = None)]
    pub width_mm: Option<f64>,
    /// How far apart stitches, rows or rings lie, mm.
    #[uniffi(default = None)]
    pub spacing_mm: Option<f64>,
    /// Which way a fill's rows run, degrees.
    #[uniffi(default = None)]
    pub angle: Option<f64>,
    /// The line a fill's rows follow, instead of running at one angle (an
    /// arc, a peak, a wave, a line bent by hand): a path's points as
    /// [`fit_path`] gives them, where they are on the cloth.
    #[uniffi(default = None)]
    pub guide: Option<Vec<u8>>,
    /// How far a fill thins out across itself, percent; less than none,
    /// from the other side.
    #[uniffi(default = None)]
    pub fade: Option<f64>,
    /// How much wider it's sewn to make up for the thread pulling in, mm.
    #[uniffi(default = None)]
    pub pull_mm: Option<f64>,
    /// What's sewn under it, as the engine's bits: a satin's center walk 1,
    /// contour 2, zigzag 4; a fill's edge walk 1, rows 2; an appliqué's
    /// cover 1. None of them: 0.
    #[uniffi(default = None)]
    pub underlay: Option<u8>,
    /// How far in from the edge the underlay stays, mm.
    #[uniffi(default = None)]
    pub inset_mm: Option<f64>,
    /// How many times a running stitch goes over each stitch.
    #[uniffi(default = None)]
    pub passes: Option<u32>,
    /// Rings sewn as one spiral.
    #[uniffi(default = None)]
    pub spiral: Option<bool>,
    #[uniffi(default = None)]
    pub look: Option<SatinLook>,
    /// A satin's stitches shortened on the inside of a bend.
    #[uniffi(default = None)]
    pub short_stitches: Option<bool>,
    /// A satin's stitches evenly spaced along its middle.
    #[uniffi(default = None)]
    pub even: Option<bool>,
    /// How far a satin's stitches lean from straight across, degrees.
    #[uniffi(default = None)]
    pub lean: Option<f64>,
    /// A satin's stitches longer than this are sewn in two, mm; 0, never.
    #[uniffi(default = None)]
    pub split_mm: Option<f64>,
    /// The size of a cross-stitch's crosses, mm; of a sashiko, how large
    /// its pattern is.
    #[uniffi(default = None)]
    pub cell_mm: Option<f64>,
    /// A motif fill's motif: its lines, each `f32` pairs (x mm, y mm),
    /// drawn from their top-left corner ([`motif_of`] makes one of a
    /// drawing). A copy is sewn from its first point to its last, and on
    /// to the next copy's first.
    #[uniffi(default = None)]
    pub motif: Option<Vec<Vec<u8>>>,
    /// How far apart the copies of the motif are, across and down, mm:
    /// left out, as far as the motif is wide and tall (they touch).
    #[uniffi(default = None)]
    pub tile_w_mm: Option<f64>,
    #[uniffi(default = None)]
    pub tile_h_mm: Option<f64>,
    /// How they're laid out: as bricks, left out.
    #[uniffi(default = None)]
    pub layout: Option<MotifLayout>,
    /// A photo flatter (to -100) or starker (to 100) than its picture's
    /// own light and dark.
    #[uniffi(default = None)]
    pub contrast: Option<f64>,
    /// A photo sewn on dark cloth in a light thread: the thread is the
    /// picture's light, where on light cloth it's its dark.
    #[uniffi(default = None)]
    pub dark_fabric: Option<bool>,
    /// A photo's background left bare: what's see-through in its picture
    /// or, with nothing see-through, the plain surround its edges are in.
    #[uniffi(default = None)]
    pub remove_background: Option<bool>,
    /// How unlike its edges the picture can be and still be background,
    /// 0 to 1.
    #[uniffi(default = None)]
    pub tolerance: Option<f64>,
    /// A sashiko's pattern: the hemp leaf, with none said. (Its size is
    /// `cell_mm`, its stitches `length_mm` long, each sewn `passes` times;
    /// it's turned `angle` degrees.)
    #[uniffi(default = None)]
    pub sashiko: Option<SashikoPattern>,
    /// Satin: a lighter touch sews a narrower column.
    #[uniffi(default = false)]
    #[serde(default)]
    pub pressure_width: bool,
}

/// A stroke, sewn.
#[derive(uniffi::Record, Clone, Debug)]
pub struct Sewn {
    /// The needle points, as `f32` pairs (x mm, y mm), in sewing order.
    pub points: Vec<u8>,
    /// The pieces of thread they're sewn in, one after another.
    pub pieces: Vec<SewnPiece>,
}

/// A piece of thread: the thread is cut before it.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Eq)]
pub struct SewnPiece {
    /// How many of the needle points are its.
    pub points: u32,
    /// Its thread, as 0xRRGGBB.
    pub thread: u32,
    /// The machine stops before it (for another thread, or a step of an
    /// appliqué).
    pub stop: bool,
}

/// The needle points of one pen stroke.
///
/// `samples`: the pen's path as `f32` fours (x mm, y mm, pressure 0–1, and
/// how many times the settings' width a satin is there: 1, until the stroke
/// is resized). `thread`: what it's sewn in, as 0xRRGGBB. `exact`: the path
/// is as it's meant, corner by corner (placed point by point, not drawn by
/// hand): it's sewn as it is, without the smoothing a hand's line gets.
/// Nothing is sewn of a stroke with no length (or, for a kind that sews an
/// area, one that goes round none).
#[uniffi::export]
pub fn stitch_stroke(samples: Vec<u8>, settings: StitchSettings, thread: u32, exact: bool) -> Sewn {
    let pen = read_samples(&samples);
    let rgb = [(thread >> 16) as u8, (thread >> 8) as u8, thread as u8];
    let mut sewn = Sewn {
        points: Vec::new(),
        pieces: Vec::new(),
    };
    for piece in stitch(&pen, &settings, rgb, exact, &[]) {
        keep(&mut sewn, piece);
    }
    sewn
}

/// [`stitch_stroke`], of an area with holes in it (each the line round
/// one, `f32` pairs, mm): what an eraser leaves of a fill.
#[uniffi::export]
pub fn stitch_area(samples: Vec<u8>, holes: Vec<Vec<u8>>, settings: StitchSettings, thread: u32, exact: bool) -> Sewn {
    let pen = read_samples(&samples);
    let rgb = [(thread >> 16) as u8, (thread >> 8) as u8, thread as u8];
    let holes: Vec<Polyline> = holes.iter().map(|hole| places_in(hole)).filter(|hole| hole.len() >= 3).collect();
    let mut sewn = Sewn {
        points: Vec::new(),
        pieces: Vec::new(),
    };
    for piece in stitch(&pen, &settings, rgb, exact, &holes) {
        keep(&mut sewn, piece);
    }
    sewn
}

/// A piece of thread as it crosses the bridge.
fn keep(sewn: &mut Sewn, piece: Piece) {
    for p in &piece.pts {
        sewn.points.extend_from_slice(&((p.x / UNITS) as f32).to_le_bytes());
        sewn.points.extend_from_slice(&((p.y / UNITS) as f32).to_le_bytes());
    }
    let [r, g, b] = piece.thread;
    sewn.pieces.push(SewnPiece {
        points: piece.pts.len() as u32,
        thread: (r as u32) << 16 | (g as u32) << 8 | b as u32,
        stop: piece.stop,
    });
}

/// How far past the edges of a column a rung goes, of its own length (as
/// ZigZag's do): it crosses both for certain.
const RUNG_OVER: f64 = 0.15;

/// A satin column drawn as a ladder, the Satin Column tool's: pairs of
/// points, one on each edge of the column (`f32`s, six a pair: the first
/// edge's x mm, y mm and whether it's a corner, anything but 0; then the
/// other edge's). Each edge runs straight between its corners and curves
/// through its other points, as the curvature tool's curve does; a stitch
/// lies along each pair, and the ones between turn from one to the next.
/// Sewn as `settings` say a satin is, but for its width, which is the
/// column's own. Nothing, of fewer than two pairs or a column with no
/// width or no length.
#[uniffi::export]
pub fn stitch_column(pairs: Vec<u8>, settings: StitchSettings, thread: u32) -> Sewn {
    let rgb = [(thread >> 16) as u8, (thread >> 8) as u8, thread as u8];
    let mut sewn = Sewn {
        points: Vec::new(),
        pieces: Vec::new(),
    };
    for piece in stitch_ladder(&ladder_pairs(&pairs), &settings, rgb) {
        keep(&mut sewn, piece);
    }
    sewn
}

/// A column's pairs of points as they cross the bridge (`f32`s, six a
/// pair: x, y and whether it's a corner, of the point on one edge and
/// then of the one on the other), as the engine takes them.
fn ladder_pairs(pairs: &[u8]) -> Vec<[(P, bool); 2]> {
    pairs
        .chunks_exact(24)
        .map(|pair| {
            let number = |at: usize| f32::from_le_bytes([pair[at], pair[at + 1], pair[at + 2], pair[at + 3]]);
            let side = |at: usize| (P::new(number(at) as f64 * UNITS, number(at + 4) as f64 * UNITS), number(at + 8) != 0.0);
            [side(0), side(12)]
        })
        .collect()
}

/// The column's two edges and its rungs, as lines; nothing, where it isn't
/// a column (after ZigZag's `column_from_pairs`, Apache-2.0: so this
/// function stays under the Apache License 2.0, LICENSE-APACHE).
fn ladder(pairs: &[[(P, bool); 2]]) -> Vec<(Polyline, bool)> {
    use zigzag::bezier;
    if pairs.len() < 2 {
        return Vec::new();
    }
    let side = |k: usize| -> Vec<(P, bool)> { pairs.iter().map(|pair| pair[k]).collect() };
    let (a, b) = (side(0), side(1));
    let long = |edge: &[(P, bool)]| -> f64 { edge.windows(2).map(|w| w[0].0.dist(w[1].0)).sum() };
    let wide = pairs.iter().any(|pair| pair[0].0.dist(pair[1].0) > 1.0);
    if !wide || long(&a) < 1.0 || long(&b) < 1.0 {
        return Vec::new();
    }
    let traced = |edge: &[(P, bool)]| -> Polyline {
        let path = bezier::curvature_spline(edge, false);
        let mut line: Polyline = Vec::new();
        for (from, to) in path.segments() {
            let curve = path.cubic(from, to);
            let steps = if curve[1] == curve[0] && curve[2] == curve[3] { 1 } else { 32 };
            let skip = usize::from(!line.is_empty());
            line.extend(bezier::sample(&curve, steps).into_iter().skip(skip));
        }
        line
    };
    let mut lines = vec![(traced(&a), false), (traced(&b), false)];
    // (The first pair and the last are the column's ends, not rungs.)
    for pair in &pairs[1..pairs.len() - 1] {
        let (a, b) = (pair[0].0, pair[1].0);
        if a.dist(b) < 1e-6 {
            continue;
        }
        let over = (b - a) * RUNG_OVER;
        lines.push((vec![a - over, b + over], false));
    }
    lines
}

fn stitch_ladder(pairs: &[[(P, bool); 2]], s: &StitchSettings, thread: [u8; 3]) -> Vec<Piece> {
    let lines = ladder(pairs);
    let Some(origin) = lines.first().and_then(|(edge, _)| edge.first().copied()) else {
        return Vec::new();
    };
    let mut params = params_of(&StitchSettings {
        kind: StitchKind::Satin,
        ..s.clone()
    });
    // The first two lines are its edges, told to the engine as such.
    params.rails = Some((1, 2));
    params.width = None;
    let width = SATIN_MM * UNITS;
    planned(Geometry::Stroke { lines, width }, params, false, origin, thread)
}

/// A thread of a maker's chart: its number there, what it's called (if
/// the chart names its threads) and its color, as 0xRRGGBB.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Eq)]
pub struct ChartThread {
    pub code: String,
    pub name: String,
    pub color: u32,
}

/// A maker's chart of threads, in its own order.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Eq)]
pub struct ThreadChart {
    pub name: String,
    pub threads: Vec<ChartThread>,
}

/// The charts of threads there are to choose from: the ones ZigZag has
/// (and so names a design's threads by), and more from libembroidery.
#[uniffi::export]
pub fn thread_charts() -> Vec<ThreadChart> {
    use zigzag::formats::{charts, jef_data, madeira_data, pec_data};
    let color = |r: u8, g: u8, b: u8| (r as u32) << 16 | (g as u32) << 8 | b as u32;
    // One of the charts taken from libembroidery (see `chart_data`).
    let chart = |name: &str, threads: &[(u32, &str, &str)]| ThreadChart {
        name: name.to_string(),
        threads: threads
            .iter()
            .map(|&(color, code, name)| ChartThread {
                code: code.to_string(),
                name: name.to_string(),
                color,
            })
            .collect(),
    };
    let mut brother: Vec<ChartThread> = Vec::new();
    // (Its first place is no thread; and a thread comes once.)
    for &(r, g, b, name) in pec_data::PEC_PALETTE.iter().skip(1) {
        let thread = ChartThread {
            code: charts::brother_number([r, g, b]).unwrap_or("").to_string(),
            name: name.to_string(),
            color: color(r, g, b),
        };
        if !brother.contains(&thread) {
            brother.push(thread);
        }
    }
    vec![
        ThreadChart {
            name: "Madeira Polyneon".to_string(),
            threads: madeira_data::MADEIRA_POLYNEON
                .iter()
                .map(|&(r, g, b, code)| ChartThread {
                    code: code.to_string(),
                    name: String::new(),
                    color: color(r, g, b),
                })
                .collect(),
        },
        chart("Sulky Rayon", &chart_data::SULKY_RAYON),
        ThreadChart {
            name: "Brother".to_string(),
            threads: brother,
        },
        chart("Isacord Polyester", &chart_data::ISACORD_POLYESTER),
        chart("Robison-Anton Rayon", &chart_data::ROBISON_ANTON_RAYON),
        ThreadChart {
            name: "Janome".to_string(),
            threads: jef_data::JEF_PALETTE
                .iter()
                .skip(1)
                .map(|&(r, g, b, name, code)| ChartThread {
                    code: code.to_string(),
                    name: name.to_string(),
                    color: color(r, g, b),
                })
                .collect(),
        },
    ]
}

/// How near a line drawn by hand its fitted path keeps to it, and how
/// near a shape's outline its own, in engine units; and the turn that's
/// kept as a corner of an outline, degrees.
const DRAWN_TOLERANCE: f64 = 3.0;
const OUTLINE_TOLERANCE: f64 = 0.8;
const OUTLINE_CORNER: f64 = 40.0;

/// The points a pen tool would have placed a line or a shape by: as few
/// as go through `points` (`f32` pairs, x mm then y mm), each with the
/// two handles the curve comes into it and leaves it by (at the point
/// itself, where there's none). `closed`: it goes back to its start.
/// `drawn`: it's a line drawn by hand, whose tremor isn't kept; otherwise
/// an outline, whose corners are.
///
/// Out as `f32`s, six a point: x, y, the handle in, the handle out, mm.
/// Nothing, with less than a line to fit.
#[uniffi::export]
pub fn fit_path(points: Vec<u8>, closed: bool, drawn: bool) -> Vec<u8> {
    use zigzag::bezier;
    let line = places_in(&points);
    let fitted = if drawn {
        bezier::fit_stroke(&line, DRAWN_TOLERANCE, 2, closed)
    } else {
        bezier::fit_outline(&line, closed, OUTLINE_TOLERANCE, OUTLINE_CORNER)
    };
    points_out(&fitted.map(|path| path.anchors).unwrap_or_default())
}

/// A line painted by hand with the brush as a path's points: its tremor
/// taken out (more of it with more `tolerance`, mm, and more `passes`),
/// its sharp turns kept; `closed`, its end joins its start. Out as a
/// path's points ([`fit_path`]); nothing, of less than a line.
#[uniffi::export]
pub fn brush_path(points: Vec<u8>, tolerance: f32, passes: u32, closed: bool) -> Vec<u8> {
    let fitted = zigzag::bezier::fit_stroke(&places_in(&points), tolerance as f64 * UNITS, passes as usize, closed);
    points_out(&fitted.map(|path| path.anchors).unwrap_or_default())
}

/// The outline of what a round brush `size` mm across covers, painted
/// along a line by hand (smoothed first, as [`brush_path`] smooths one): a
/// dab, of a line of one point. Out as `f32` pairs (x mm, y mm), round the
/// outside once; what the paint goes round and leaves bare isn't kept.
#[uniffi::export]
pub fn blob_outline(points: Vec<u8>, size: f32, tolerance: f32, passes: u32) -> Vec<u8> {
    use zigzag::bezier;
    let painted = places_in(&points);
    let mut line = painted.clone();
    if painted.len() >= 3
        && let Some(path) = bezier::fit_stroke(&painted, tolerance as f64 * UNITS, passes as usize, false)
    {
        let mut smooth: Vec<P> = Vec::new();
        for (a, b) in path.segments() {
            let curve = path.cubic(a, b);
            let steps = if curve[1] == curve[0] && curve[2] == curve[3] { 1 } else { 24 };
            let skip = usize::from(!smooth.is_empty());
            smooth.extend(bezier::sample(&curve, steps).into_iter().skip(skip));
        }
        if smooth.len() >= 2 {
            line = smooth;
        }
    }
    outline_out(&zigzag::boolean::brush_area(&line, size as f64 * UNITS))
}

/// Two outlines ([`blob_outline`]'s kind) as one, where they overlap: round
/// the outside of both together. Nothing, where they're apart.
#[uniffi::export]
pub fn joined_outline(one: Vec<u8>, other: Vec<u8>) -> Vec<u8> {
    use zigzag::boolean;
    let rings = boolean::union(&[
        (vec![places_in(&one)], FillRule::NonZero),
        (vec![places_in(&other)], FillRule::NonZero),
    ]);
    if boolean::parts(&rings, FillRule::EvenOdd).len() != 1 {
        return Vec::new();
    }
    outline_out(&rings)
}

/// Places as they cross the bridge: `f32` pairs, x mm then y mm.
fn places_in(points: &[u8]) -> Vec<P> {
    points
        .chunks_exact(8)
        .map(|pair| {
            let x = f32::from_le_bytes([pair[0], pair[1], pair[2], pair[3]]) as f64;
            let y = f32::from_le_bytes([pair[4], pair[5], pair[6], pair[7]]) as f64;
            P::new(x * UNITS, y * UNITS)
        })
        .collect()
}

/// The outside of the largest part of a shape, as places cross the bridge,
/// thinned to the points it needs.
fn outline_out(rings: &[Polyline]) -> Vec<u8> {
    use zigzag::boolean;
    let parts = boolean::parts(rings, FillRule::EvenOdd);
    let Some(outside) = parts
        .iter()
        .filter_map(|part| part.first())
        .max_by(|a, b| boolean::ring_area(a).abs().total_cmp(&boolean::ring_area(b).abs()))
    else {
        return Vec::new();
    };
    let thinned = boolean::simplify_rings(std::slice::from_ref(outside), 0.3);
    let ring = thinned.first().unwrap_or(outside);
    let mut out = Vec::with_capacity(ring.len() * 8);
    for place in ring {
        out.extend_from_slice(&((place.x / UNITS) as f32).to_le_bytes());
        out.extend_from_slice(&((place.y / UNITS) as f32).to_le_bytes());
    }
    out
}

/// A path's points as they cross the bridge: `f32`s, six a point (x, y,
/// the handle in, the handle out, mm).
fn points_out(anchors: &[zigzag::bezier::Anchor]) -> Vec<u8> {
    let mut out = Vec::with_capacity(anchors.len() * 24);
    for anchor in anchors {
        for place in [anchor.p, anchor.h_in, anchor.h_out] {
            out.extend_from_slice(&((place.x / UNITS) as f32).to_le_bytes());
            out.extend_from_slice(&((place.y / UNITS) as f32).to_le_bytes());
        }
    }
    out
}

/// And back: a path of them, `closed` or not.
fn path_in(points: &[u8], closed: bool) -> zigzag::bezier::SubPath {
    let place = |at: &[u8]| {
        let x = f32::from_le_bytes([at[0], at[1], at[2], at[3]]) as f64;
        let y = f32::from_le_bytes([at[4], at[5], at[6], at[7]]) as f64;
        P::new(x * UNITS, y * UNITS)
    };
    zigzag::bezier::SubPath {
        anchors: points
            .chunks_exact(24)
            .map(|point| zigzag::bezier::Anchor {
                p: place(&point[0..8]),
                h_in: place(&point[8..16]),
                h_out: place(&point[16..24]),
            })
            .collect(),
        closed,
    }
}

/// A path with the stretch after its point `after` bent, so that the
/// place `along` it (0 to 1) moves by (`dx`, `dy`) mm: the handles at its
/// two ends are what move. (A straight stretch dragged becomes a curve.)
#[uniffi::export]
pub fn path_bend(path: Vec<u8>, closed: bool, after: u32, along: f32, dx: f32, dy: f32) -> Vec<u8> {
    let mut bent = path_in(&path, closed);
    let last = if closed { bent.anchors.len() } else { bent.anchors.len().saturating_sub(1) };
    if (after as usize) < last {
        let delta = P::new(dx as f64 * UNITS, dy as f64 * UNITS);
        // (Only the two handles towards each other: what a point the
        // path goes smoothly through does with its other one is the
        // app's to say, which knows which points those are.)
        zigzag::bezier::bend_segment(&mut bent, after as usize, along as f64, delta, false);
    }
    points_out(&bent.anchors)
}

/// The curvature tool's curve through `points` (`f32`s, three a point: x
/// mm, y mm, and whether it's a corner, anything but 0): smoothly through
/// each that isn't one, every stretch of three following the circle
/// through them; back to the first, `closed`. Out as a path's points
/// ([`fit_path`]).
#[uniffi::export]
pub fn curvature_path(points: Vec<u8>, closed: bool) -> Vec<u8> {
    let through: Vec<(P, bool)> = points
        .chunks_exact(12)
        .map(|point| {
            let number = |at: usize| f32::from_le_bytes([point[at], point[at + 1], point[at + 2], point[at + 3]]);
            (P::new(number(0) as f64 * UNITS, number(4) as f64 * UNITS), number(8) != 0.0)
        })
        .collect();
    points_out(&zigzag::bezier::curvature_spline(&through, closed).anchors)
}

/// An open path gone on with by the curvature tool, from its end to a new
/// end at (x, y) mm. The end it had curves smoothly through its neighbours
/// (`smooth`: it's one the tool placed), or keeps the curve it came in by.
#[uniffi::export]
pub fn curvature_extend(path: Vec<u8>, x: f32, y: f32, smooth: bool) -> Vec<u8> {
    use zigzag::bezier::{self, EndCurve};
    let mut path = path_in(&path, false);
    let how = if smooth { EndCurve::Smooth } else { EndCurve::Keep };
    bezier::curvature_extend(&mut path, false, P::new(x as f64 * UNITS, y as f64 * UNITS), how, false);
    points_out(&path.anchors)
}

/// A path with its point at `index` moved to (x, y) mm as the curvature
/// tool drags one: only the two stretches at it change.
#[uniffi::export]
pub fn curvature_move(path: Vec<u8>, closed: bool, index: u32, x: f32, y: f32) -> Vec<u8> {
    let mut path = path_in(&path, closed);
    zigzag::bezier::curvature_move(&mut path, index as usize, P::new(x as f64 * UNITS, y as f64 * UNITS));
    points_out(&path.anchors)
}

/// A path with a smooth point more, on the stretch after its point at
/// `after`: `along` of the way to the next if that's straight, otherwise
/// where the curve is at `along`. The path keeps its shape.
#[uniffi::export]
pub fn curvature_insert(path: Vec<u8>, closed: bool, after: u32, along: f32) -> Vec<u8> {
    let mut path = path_in(&path, closed);
    let stretch = after as usize;
    let mut at = (along as f64).clamp(0.0, 1.0);
    if let Some(&(a, b)) = path.segments().get(stretch) {
        let curve = path.cubic(a, b);
        if curve[1] == curve[0] && curve[2] == curve[3] {
            // (A straight stretch's own measure runs 3t² − 2t³ of the way
            // along at t: this is that, the other way.)
            at = (0.5 - ((1.0 - 2.0 * at).asin() / 3.0).sin()).clamp(0.0, 1.0);
        }
    }
    zigzag::bezier::curvature_insert(&mut path, stretch, at);
    points_out(&path.anchors)
}

/// A path with its point at `index` turned between a smooth point and a
/// corner, as the curvature tool has them.
#[uniffi::export]
pub fn curvature_turn(path: Vec<u8>, closed: bool, index: u32) -> Vec<u8> {
    use zigzag::bezier;
    let mut path = path_in(&path, closed);
    let index = index as usize;
    if bezier::curvature_is_smooth(&path, index) {
        if let Some(point) = path.anchors.get_mut(index) {
            *point = bezier::Anchor::corner(point.p);
        }
    } else {
        bezier::curvature_smooth(&mut path, index);
    }
    points_out(&path.anchors)
}

/// A point of the pen's path, in engine units, how hard the pen pressed, and
/// how many times the settings' width a satin is there.
#[derive(Clone, Copy, Debug)]
struct Sample {
    p: P,
    pressure: f64,
    width: f64,
}

fn read_samples(bytes: &[u8]) -> Vec<Sample> {
    let f = |b: &[u8]| f32::from_le_bytes([b[0], b[1], b[2], b[3]]) as f64;
    bytes
        .chunks_exact(16)
        .map(|c| Sample {
            p: P::new(f(&c[0..4]) * UNITS, f(&c[4..8]) * UNITS),
            pressure: f(&c[8..12]),
            width: f(&c[12..16]),
        })
        .filter(|s| s.p.x.is_finite() && s.p.y.is_finite() && s.pressure.is_finite() && s.width.is_finite())
        .collect()
}

/// A piece of thread, in engine units.
struct Piece {
    pts: Polyline,
    thread: [u8; 3],
    stop: bool,
}

fn stitch(pen: &[Sample], s: &StitchSettings, thread: [u8; 3], exact: bool, holes: &[Polyline]) -> Vec<Piece> {
    match drawn(pen, s, exact, holes) {
        Some((geometry, params, origin)) => {
            // (An area that's sewn in lines worked out here is lines.)
            let area = matches!(geometry, Geometry::Fill { .. });
            planned(geometry, params, area, origin, thread)
        }
        None => Vec::new(),
    }
}

/// A stroke as the shape the engine sews: what it is (an area, with its
/// holes, or lines), how it's sewn, and where it starts from. Nothing, of
/// less than a line (or, for an area, of nothing it goes round).
fn drawn(pen: &[Sample], s: &StitchSettings, exact: bool, holes: &[Polyline]) -> Option<(Geometry, Params, P)> {
    let line = if exact { as_placed(pen) } else { smoothed(pen) };
    if line.len() < 2 {
        return None;
    }
    let path: Polyline = line.iter().map(|s| s.p).collect();
    let origin = path[0];
    let mut params = params_of(s);
    let width = s.width_mm.unwrap_or(SATIN_MM).clamp(MIN_SATIN_MM, MAX_SATIN_MM) * UNITS;
    let geometry = if s.kind.area() {
        let Some(ring) = ring_of(path) else {
            return None;
        };
        if s.kind == StitchKind::Fill
            && let Some(line) = s.guide.as_deref().filter(|line| line.len() >= 48)
        {
            // (Kept from where the fill starts, as the engine keeps it.)
            params.guide = design::fill_line_from(&path_in(line, false), origin);
        }
        // Everything the stroke goes round, however often; with holes
        // in it (an outline the eraser left, which goes round once), all
        // but them.
        let mut rings = vec![ring];
        rings.extend(holes.iter().cloned());
        let rule = if holes.is_empty() { FillRule::NonZero } else { FillRule::EvenOdd };
        if s.kind == StitchKind::Sashiko {
            // Its needle points, worked out here along the lines of its
            // pattern: the engine sews them as they are.
            let lines = sashiko::sewn(
                &rings,
                rule,
                s.sashiko.unwrap_or(SashikoPattern::Asanoha),
                s.cell_mm.unwrap_or(sashiko::SCALE_MM),
                s.length_mm.unwrap_or(sashiko::LENGTH_MM),
                s.angle.unwrap_or(0.0),
                s.passes.unwrap_or(1),
            );
            if lines.is_empty() {
                return None;
            }
            Geometry::Stroke {
                lines: lines.into_iter().map(|line| (line, false)).collect(),
                width,
            }
        } else {
            Geometry::Fill { rings, rule }
        }
    } else {
        let lines = match s.kind {
            StitchKind::Satin => {
                // Resized, a stroke has a width of its own at each point.
                let resized = line.iter().any(|q| (q.width - 1.0).abs() > 1e-3);
                if s.pressure_width || resized {
                    let (least, most) = (MIN_SATIN_MM * UNITS, MAX_SATIN_MM * UNITS);
                    let widths: Vec<f64> = line
                        .iter()
                        .map(|q| {
                            let share = if s.pressure_width {
                                LIGHTEST + (1.0 - LIGHTEST) * q.pressure.clamp(0.0, 1.0)
                            } else {
                                1.0
                            };
                            (width * share * q.width.max(0.0)).clamp(least, most)
                        })
                        .collect();
                    let rails = rails_of_widths(&path, &widths);
                    if rails.a.len() < 2 {
                        return None;
                    }
                    // The two sides of the column, told to the engine as such,
                    // and a rung across it every so far: the stitch there goes
                    // straight across, as the pen was held.
                    params.rails = Some((1, 2));
                    let rungs: Vec<(Polyline, bool)> = (RUNG_EVERY..rails.a.len().saturating_sub(1))
                        .step_by(RUNG_EVERY)
                        .filter_map(|i| {
                            let (a, b) = (rails.a[i], rails.b[i]);
                            let across = b - a;
                            (across.len() > 1e-6).then(|| {
                                let past = across.norm() * RUNG_PAST;
                                (vec![a - past, b + past], false)
                            })
                        })
                        .collect();
                    let mut lines = vec![(rails.a, false), (rails.b, false)];
                    lines.extend(rungs);
                    lines
                } else {
                    params.width = Some(width / UNITS);
                    vec![(path, false)]
                }
            }
            StitchKind::Manual => {
                // A line that's stitches already (none of them short: a
                // border written out, a design sewn elsewhere) is sewn
                // where each is; any other, at its corners.
                let stitches = path.windows(2).all(|w| w[0].dist(w[1]) >= MANUAL_LEAST);
                vec![(if stitches { path } else { design::simplify_line(&path, MANUAL_TOLERANCE) }, false)]
            }
            StitchKind::Border => {
                // Its needle points, worked out here: the engine sews
                // them as they are. Its own line first, then the others
                // it has (the lines round the rest of what it borders).
                let (most, passes) = (s.length_mm.unwrap_or(border::STEP_MM), s.passes.unwrap_or(border::PASSES));
                let lines: Vec<(Polyline, bool)> = std::iter::once(&path)
                    .chain(holes)
                    .map(|line| border::sewn(line, most, passes, CLOSES))
                    .filter(|sewn| sewn.len() >= 2)
                    .map(|sewn| (sewn, false))
                    .collect();
                if lines.is_empty() {
                    return None;
                }
                lines
            }
            _ => vec![(path, false)],
        };
        Geometry::Stroke { lines, width }
    };
    Some((geometry, params, origin))
}

/// What a line goes round, as the outline of an area: the line without
/// its last point, where that's back on the first. Nothing, of less than
/// three points.
fn ring_of(mut ring: Polyline) -> Option<Polyline> {
    if ring.len() > 3 && ring[0].dist(ring[ring.len() - 1]) < CLOSES {
        ring.pop();
    }
    (ring.len() >= 3).then_some(ring)
}

/// The outline of the area a stroke goes round, as it's filled (see
/// [`stitch`]).
fn area_of(samples: &[u8], exact: bool) -> Option<Vec<Polyline>> {
    let pen = read_samples(samples);
    let line = if exact { as_placed(&pen) } else { smoothed(&pen) };
    if line.len() < 2 {
        return None;
    }
    ring_of(line.iter().map(|s| s.p).collect()).map(|ring| vec![ring])
}

/// A fill's direction line laid for it as an arc, a peak or a wave: from
/// side to side of what the stroke `samples` goes round ([`stitch_stroke`]),
/// through its middle, the way rows at `angle` (degrees) run, bulging up
/// the cloth. Laid on a fill whose `line` is that already, the other way.
/// A path's points ([`fit_path`]); none, where there's nothing to lay it
/// across.
#[uniffi::export]
pub fn fill_rows(samples: Vec<u8>, exact: bool, angle: f64, shape: RowShape, line: Option<Vec<u8>>) -> Vec<u8> {
    let has = line.map(|line| path_in(&line, false));
    area_of(&samples, exact)
        .and_then(|rings| rows::laid(&rings, angle.to_radians(), shape, has.as_ref()))
        .map(|laid| points_out(&laid.anchors))
        .unwrap_or_default()
}

/// A direction line as one of the shapes [`fill_rows`] lays.
#[derive(uniffi::Record, Clone, Copy, Debug, PartialEq, Eq)]
pub struct RowsLaid {
    pub shape: RowShape,
    /// It's the other way: as laid again.
    pub over: bool,
}

/// Which of the shapes a fill's direction line is, as [`fill_rows`] laid
/// it, if any.
#[uniffi::export]
pub fn fill_rows_laid(samples: Vec<u8>, exact: bool, angle: f64, line: Vec<u8>) -> Option<RowsLaid> {
    let rings = area_of(&samples, exact)?;
    rows::shape_of(&rings, angle.to_radians(), &path_in(&line, false)).map(|(shape, over)| RowsLaid { shape, over })
}

/// A fill's direction line gone round with its angle, set from `from` to
/// `to` (degrees): an arc, a peak or a wave is laid again across the fill
/// that way, the same way up; any other line is turned about the middle
/// of its ends.
#[uniffi::export]
pub fn fill_line_turned(samples: Vec<u8>, exact: bool, line: Vec<u8>, from: f64, to: f64) -> Vec<u8> {
    let path = path_in(&line, false);
    area_of(&samples, exact)
        .and_then(|rings| rows::turned(&rings, &path, from, to))
        .map(|turned| points_out(&turned.anchors))
        .unwrap_or(line)
}

/// A fill's direction line with its point `index` dragged to (`x`, `y`)
/// mm: a smooth point between its ends, or one in a straight stretch,
/// bends the line through it; a corner and an end just move.
#[uniffi::export]
pub fn fill_line_dragged(line: Vec<u8>, index: u32, x: f32, y: f32) -> Vec<u8> {
    let mut path = path_in(&line, false);
    rows::dragged(&mut path, index as usize, P::new(x as f64 * UNITS, y as f64 * UNITS));
    points_out(&path.anchors)
}

/// A fill's direction line with one more point, where it passes within
/// `reach` mm of (`x`, `y`): the line goes as it went. As it was, where it
/// passes no nearer.
#[uniffi::export]
pub fn fill_line_split(line: Vec<u8>, x: f32, y: f32, reach: f32) -> Vec<u8> {
    let mut path = vec![path_in(&line, false)];
    let at = P::new(x as f64 * UNITS, y as f64 * UNITS);
    match zigzag::bezier::hit_segment(&path, at, reach as f64 * UNITS) {
        Some((s, a, t)) => {
            zigzag::bezier::split(&mut path, s, a, t);
            points_out(&path[0].anchors)
        }
        None => line,
    }
}

/// What the engine makes of one shape: its pieces of thread. `area`: it's
/// filled, not sewn along. `origin`: where it starts from.
fn planned(geometry: Geometry, params: Params, area: bool, origin: P, thread: [u8; 3]) -> Vec<Piece> {
    let shape = Shape {
        id: String::new(),
        part: if area { Part::Fill } else { Part::Stroke },
        label: String::new(),
        color: thread,
        paint: thread,
        geometry,
        params,
        uid: 0,
        groups: Vec::new(),
        outline: false,
        // Where the pen went down: a fill's rows are laid out from there, so
        // they go where the stroke goes.
        origin,
        joined: Vec::new(),
        stitches: None,
        photo: None,
    };
    pieces_of(&[shape])
}

/// What the engine makes of shapes: their pieces of thread.
fn pieces_of(shapes: &[Shape]) -> Vec<Piece> {
    let planned = design::plan("", shapes, &PlanOptions::default());
    let mut pieces: Vec<Piece> = Vec::new();
    for block in planned.blocks {
        let mut first = true;
        for run in block.runs {
            if run.pts.is_empty() {
                continue;
            }
            match pieces.last_mut() {
                // The thread isn't cut: it goes on from the last stitch.
                Some(last) if !first && !run.trim_before => last.pts.extend(run.pts),
                _ => pieces.push(Piece {
                    pts: run.pts,
                    thread: block.color,
                    stop: first && !pieces.is_empty(),
                }),
            }
            first = false;
        }
    }
    pieces
}

/// A running stitch with nothing of it set: to set a kind and what's
/// wanted of it over.
fn unset() -> StitchSettings {
    StitchSettings {
        kind: StitchKind::Running,
        length_mm: None,
        width_mm: None,
        spacing_mm: None,
        angle: None,
        guide: None,
        fade: None,
        pull_mm: None,
        underlay: None,
        inset_mm: None,
        passes: None,
        spiral: None,
        look: None,
        short_stitches: None,
        even: None,
        lean: None,
        split_mm: None,
        cell_mm: None,
        motif: None,
        tile_w_mm: None,
        tile_h_mm: None,
        layout: None,
        contrast: None,
        dark_fabric: None,
        remove_background: None,
        tolerance: None,
        sashiko: None,
        pressure_width: false,
    }
}

/// The engine this is built on: its version, and the commit of it that's
/// pinned (see `Cargo.toml`; a test holds these to what's built).
const ENGINE_VERSION: &str = "0.1.19";
const ENGINE_COMMIT: &str = "d34c542";

/// Which ZigZag sews here, for the About screen: "0.1.19 (d34c542)".
#[uniffi::export]
pub fn engine_version() -> String {
    format!("{ENGINE_VERSION} ({ENGINE_COMMIT})")
}

/// A motif's lines as the bridge has them, as the engine's: mm.
fn motif_in(lines: &[Vec<u8>]) -> Vec<Vec<(f64, f64)>> {
    let read = |b: &[u8]| f32::from_le_bytes([b[0], b[1], b[2], b[3]]) as f64;
    lines
        .iter()
        .map(|line| {
            line.chunks_exact(8)
                .map(|pair| (read(&pair[0..4]), read(&pair[4..8])))
                .filter(|(x, y)| x.is_finite() && y.is_finite())
                .collect::<Vec<_>>()
        })
        .filter(|line| line.len() >= 2)
        .collect()
}

/// And the engine's as the bridge's.
fn motif_out(lines: &[Vec<(f64, f64)>]) -> Vec<Vec<u8>> {
    lines
        .iter()
        .map(|line| {
            let mut bytes = Vec::with_capacity(line.len() * 8);
            for &(x, y) in line {
                bytes.extend_from_slice(&(x as f32).to_le_bytes());
                bytes.extend_from_slice(&(y as f32).to_le_bytes());
            }
            bytes
        })
        .collect()
}

/// A drawing as a motif: the path the pen drew (`samples`, `exact`, as
/// [`stitch_stroke`] reads them, sewn as `settings`), as lines from its
/// top-left corner, with no more points than say where it goes. A shape
/// goes back to where it began. Nothing, of no drawing.
#[uniffi::export]
pub fn motif_of(samples: Vec<u8>, settings: StitchSettings, exact: bool) -> Vec<Vec<u8>> {
    let Some((geometry, _, _)) = drawn(&read_samples(&samples), &settings, exact, &[]) else {
        return Vec::new();
    };
    let geometry = match geometry {
        Geometry::Stroke { lines, width } => Geometry::Stroke {
            lines: lines.into_iter().map(|(line, closed)| (design::simplify_line(&line, 1.0), closed)).collect(),
            width,
        },
        Geometry::Fill { rings, rule } => Geometry::Fill {
            rings: rings.iter().map(|ring| design::simplify_line(ring, 1.0)).collect(),
            rule,
        },
    };
    motif_out(&design::motif_lines(&geometry))
}

/// The settings as the engine reads them.
fn params_of(s: &StitchSettings) -> Params {
    let kind = match s.kind {
        StitchKind::Running => Kind::Run,
        StitchKind::Satin => Kind::Satin,
        StitchKind::Fill => Kind::Fill,
        StitchKind::Contour => Kind::Contour,
        StitchKind::Blanket => Kind::Blanket,
        StitchKind::Applique => Kind::Applique,
        StitchKind::Meander => Kind::Meander,
        StitchKind::Ripple => Kind::Ripple,
        StitchKind::Cross => Kind::Cross,
        StitchKind::Tartan => Kind::Tartan,
        StitchKind::Motif => Kind::Motif,
        StitchKind::Manual => Kind::Manual,
        StitchKind::Photo => Kind::Photo,
        // (Its needle points are worked out here: see `drawn`.)
        StitchKind::Border | StitchKind::Sashiko => Kind::Manual,
    };
    let mut p = Params {
        kind: Some(kind),
        len: s.length_mm.map(|v| v.clamp(0.5, 12.0)),
        spacing: s.spacing_mm.map(|v| v.clamp(0.15, 12.0)),
        angle: s.angle,
        fade: s.fade,
        pull: s.pull_mm.map(|v| v.clamp(0.0, 1.0)),
        underlay_inset: s.inset_mm.map(|v| v.clamp(0.0, 3.0)),
        repeats: s.passes.map(|n| n.clamp(1, 5)),
        spiral: s.spiral,
        style: s.look.map(|look| match look {
            SatinLook::Plain => SatinStyle::Plain,
            SatinLook::SStitch => SatinStyle::SStitch,
            SatinLook::Zigzag => SatinStyle::Zigzag,
        }),
        short_stitches: s.short_stitches,
        even: s.even,
        lean: s.lean,
        split: s.split_mm,
        cell: s.cell_mm.map(|v| v.clamp(1.0, 12.0)),
        ..Params::default()
    };
    match s.kind {
        StitchKind::Satin => p.satin_underlay = s.underlay,
        StitchKind::Fill => p.fill_underlay = s.underlay,
        StitchKind::Applique => p.underlay = s.underlay.map(|bits| bits != 0),
        _ => {}
    }
    if matches!(s.kind, StitchKind::Blanket | StitchKind::Applique) {
        p.width = s.width_mm.map(|v| v.clamp(0.5, MAX_SATIN_MM));
    }
    if matches!(s.kind, StitchKind::Border | StitchKind::Sashiko) {
        // (How long its stitches are and how often it goes over them is
        // in its needle points already; and so is all else of a sashiko.)
        p.len = None;
        p.repeats = None;
        p.angle = None;
        p.cell = None;
    }
    if s.kind == StitchKind::Photo {
        // (Its rows are never closer than they can be sewn, or further
        // apart than still reads as a picture.)
        let rows = zigzag::photo::SPACING_MM;
        p.spacing = s.spacing_mm.map(|v| v.clamp(*rows.start(), *rows.end()));
        p.angle = s.angle.map(|v| v.clamp(-90.0, 90.0));
        p.contrast = s.contrast.map(|v| v.clamp(-100.0, 100.0));
        p.dark = s.dark_fabric;
        p.no_background = s.remove_background;
        p.tolerance = s.tolerance.map(|v| v.clamp(0.0, 1.0));
    }
    if s.kind == StitchKind::Motif {
        let lines = s.motif.as_deref().map(motif_in).unwrap_or_default();
        if !lines.is_empty() {
            // How far apart its copies are: as set; with one of the two
            // left out, as far as the motif is wide or tall. (A motif with
            // no width or no height to speak of, a straight line, has its
            // copies a mm apart that way: with none, there's nothing sewn.)
            let points = lines.iter().flatten();
            let (lo, hi) = points.fold(((f64::MAX, f64::MAX), (f64::MIN, f64::MIN)), |(lo, hi), &(x, y)| {
                ((lo.0.min(x), lo.1.min(y)), (hi.0.max(x), hi.1.max(y)))
            });
            let own = (hi.0 - lo.0, hi.1 - lo.1);
            if s.tile_w_mm.is_some() || s.tile_h_mm.is_some() || own.0 < 0.5 || own.1 < 0.5 {
                let least = |own: f64| if own < 0.5 { 1.0 } else { own };
                let across = s.tile_w_mm.unwrap_or(least(own.0)).clamp(0.5, 100.0);
                let down = s.tile_h_mm.unwrap_or(least(own.1)).clamp(0.5, 100.0);
                p.tile = Some((across, down));
            }
            p.motif = Some(lines);
            p.layout = s.layout.map(|layout| {
                use zigzag::stitch::motif::Layout;
                match layout {
                    MotifLayout::Grid => Layout::Grid,
                    MotifLayout::Brick => Layout::Brick,
                    MotifLayout::BrickColumn => Layout::BrickColumn,
                    MotifLayout::Hex => Layout::Hex,
                    MotifLayout::HexColumn => Layout::HexColumn,
                }
            });
        }
    }
    p
}

/// A path placed point by point, as it is: only a point on top of the one
/// before it is left out. Nothing, for a path with no length.
fn as_placed(pen: &[Sample]) -> Vec<Sample> {
    let mut line: Vec<Sample> = Vec::with_capacity(pen.len());
    for &q in pen {
        if line.last().is_none_or(|last| last.p.dist(q.p) > 1e-6) {
            line.push(q);
        }
    }
    line
}

/// The pen's path evenly spaced and with the hand's tremor taken out. The ends
/// stay where the pen went down and came up.
fn smoothed(pen: &[Sample]) -> Vec<Sample> {
    let mut line = resampled(pen, RESAMPLE);
    if line.len() < 3 {
        return line;
    }
    for _ in 0..3 {
        let before = line.clone();
        for i in 1..line.len() - 1 {
            let (a, b, c) = (before[i - 1], before[i], before[i + 1]);
            line[i] = Sample {
                p: (a.p + b.p * 2.0 + c.p) * 0.25,
                pressure: (a.pressure + b.pressure * 2.0 + c.pressure) * 0.25,
                width: (a.width + b.width * 2.0 + c.width) * 0.25,
            };
        }
    }
    line
}

/// `pen` at points `step` apart along it (and its last point).
fn resampled(pen: &[Sample], step: f64) -> Vec<Sample> {
    let Some(&first) = pen.first() else {
        return Vec::new();
    };
    let path: Polyline = pen.iter().map(|s| s.p).collect();
    if polyline_length(&path) < 1e-6 {
        return Vec::new();
    }
    let mut out = vec![first];
    // How far along the current segment the next point is due.
    let mut due = step;
    for w in pen.windows(2) {
        let (a, b) = (w[0], w[1]);
        let len = a.p.dist(b.p);
        if len < 1e-9 {
            continue;
        }
        while due <= len {
            let t = due / len;
            out.push(Sample {
                p: a.p.lerp(b.p, t),
                pressure: a.pressure + (b.pressure - a.pressure) * t,
                width: a.width + (b.width - a.width) * t,
            });
            due += step;
        }
        due -= len;
    }
    let last = pen[pen.len() - 1];
    match out.last() {
        // The end, rather than a point a hair short of it.
        Some(q) if out.len() > 1 && q.p.dist(last.p) < step * 0.5 => {
            let n = out.len();
            out[n - 1] = last;
        }
        _ => out.push(last),
    }
    out
}

/// Rails for a satin along `line` that is `widths[i]` wide at `line[i]`:
/// [`satin::rails_from_centerline`], with a width of its own at each point.
fn rails_of_widths(line: &[P], widths: &[f64]) -> Rails {
    let n = line.len();
    let empty = Rails {
        a: Vec::new(),
        b: Vec::new(),
        closed: false,
        sync: Vec::new(),
    };
    if n < 2 || widths.len() != n {
        return empty;
    }
    let dir = |i: usize, j: usize| (line[j] - line[i]).norm();
    let mut a: Polyline = Vec::with_capacity(n);
    let mut b: Polyline = Vec::with_capacity(n);
    let mut sync = Vec::with_capacity(n);
    let (mut la, mut lb) = (0.0, 0.0);
    for i in 0..n {
        let prev = if i > 0 { dir(i - 1, i) } else { dir(0, 1) };
        let next = if i + 1 < n { dir(i, i + 1) } else { dir(n - 2, n - 1) };
        let avg = (prev + next).norm();
        let t = if avg.len() < 1e-9 { next } else { avg };
        // Wider at a bend, so the column keeps its width round it, but not
        // so wide a sharp turn throws a spike.
        let miter = (1.0 / t.dot(next).abs().max(0.5)).min(2.0);
        let nrm = t.perp() * (widths[i] * 0.5 * miter);
        let (pa, pb) = (line[i] + nrm, line[i] - nrm);
        if let (Some(&qa), Some(&qb)) = (a.last(), b.last()) {
            la += pa.dist(qa);
            lb += pb.dist(qb);
            if i + 1 < n {
                sync.push((la, lb));
            }
        }
        a.push(pa);
        b.push(pb);
    }
    Rails {
        a,
        b,
        closed: false,
        sync,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NAVY: u32 = 0x1D2F5F;

    fn pen(n: usize, len_mm: f32, pressure: impl Fn(f32) -> f32) -> Vec<u8> {
        pen_of_width(n, len_mm, pressure, 1.0)
    }

    /// A pen's path whose satin is `width` times the settings' width.
    fn pen_of_width(n: usize, len_mm: f32, pressure: impl Fn(f32) -> f32, width: f32) -> Vec<u8> {
        let mut out = Vec::new();
        for i in 0..n {
            let t = i as f32 / (n - 1) as f32;
            for v in [t * len_mm, 5.0 * (t * 6.0).sin(), pressure(t), width] {
                out.extend_from_slice(&v.to_le_bytes());
            }
        }
        out
    }

    /// A pen's path round a circle `across` mm wide about (`x`, `y`), turned
    /// `turned` degrees, ending where it began.
    fn pen_round(across: f32, x: f32, y: f32, turned: f32) -> Vec<u8> {
        let mut out = Vec::new();
        for i in 0..=360 {
            let at = (i as f32 + turned).to_radians();
            for v in [x + across / 2.0 * at.cos(), y + across / 2.0 * at.sin(), 1.0, 1.0] {
                out.extend_from_slice(&v.to_le_bytes());
            }
        }
        out
    }

    fn points(bytes: &[u8]) -> Vec<(f32, f32)> {
        assert_eq!(bytes.len() % 8, 0);
        bytes
            .chunks_exact(8)
            .map(|c| {
                (
                    f32::from_le_bytes(c[0..4].try_into().unwrap()),
                    f32::from_le_bytes(c[4..8].try_into().unwrap()),
                )
            })
            .collect()
    }

    fn plain(kind: StitchKind) -> StitchSettings {
        StitchSettings {
            kind,
            length_mm: None,
            width_mm: None,
            spacing_mm: None,
            angle: None,
            fade: None,
            pull_mm: None,
            underlay: None,
            inset_mm: None,
            passes: None,
            spiral: None,
            look: None,
            guide: None,
            short_stitches: None,
            even: None,
            lean: None,
            split_mm: None,
            cell_mm: None,
            motif: None,
            tile_w_mm: None,
            tile_h_mm: None,
            layout: None,
            contrast: None,
            dark_fabric: None,
            remove_background: None,
            tolerance: None,
            sashiko: None,
            pressure_width: false,
        }
    }

    /// A satin that is only its stitches across, each in one: nothing under
    /// it, nothing added for pull.
    fn bare_satin(pressure_width: bool) -> StitchSettings {
        StitchSettings {
            width_mm: Some(4.0),
            spacing_mm: Some(0.4),
            underlay: Some(0),
            pull_mm: Some(0.0),
            split_mm: Some(0.0),
            pressure_width,
            ..plain(StitchKind::Satin)
        }
    }

    fn sewn(samples: Vec<u8>, settings: StitchSettings) -> (Vec<(f32, f32)>, Vec<SewnPiece>) {
        let sewn = stitch_stroke(samples, settings, NAVY, false);
        let pts = points(&sewn.points);
        assert_eq!(sewn.pieces.iter().map(|p| p.points as usize).sum::<usize>(), pts.len());
        (pts, sewn.pieces)
    }

    /// How far each stitch reaches, mm.
    fn spans(pts: &[(f32, f32)]) -> Vec<f32> {
        pts.windows(2)
            .map(|w| ((w[1].0 - w[0].0).powi(2) + (w[1].1 - w[0].1).powi(2)).sqrt())
            .collect()
    }

    #[test]
    fn running_starts_and_ends_where_the_pen_did() {
        let (out, pieces) = sewn(
            pen(400, 60.0, |_| 1.0),
            StitchSettings {
                length_mm: Some(2.5),
                ..plain(StitchKind::Running)
            },
        );
        assert!(out.len() > 20, "{} stitches", out.len());
        assert_eq!(pieces.len(), 1, "one piece of thread");
        assert_eq!(pieces[0].thread, NAVY);
        let (first, last) = (out[0], out[out.len() - 1]);
        assert!(first.0.abs() < 0.05 && first.1.abs() < 0.05, "{first:?}");
        assert!((last.0 - 60.0).abs() < 0.05, "{last:?}");
        // No stitch longer than asked for.
        assert!(spans(&out).iter().all(|&d| d <= 2.5 + 0.05));
    }

    #[test]
    fn running_three_times_over_sews_three_times_the_stitches() {
        let once = sewn(pen(400, 60.0, |_| 1.0), plain(StitchKind::Running)).0.len();
        let thrice = sewn(
            pen(400, 60.0, |_| 1.0),
            StitchSettings {
                passes: Some(3),
                ..plain(StitchKind::Running)
            },
        )
        .0
        .len();
        assert!(thrice > once * 5 / 2 && thrice < once * 7 / 2, "{once} once, {thrice} three times");
    }

    #[test]
    fn satin_is_as_wide_as_asked() {
        let (out, pieces) = sewn(pen(400, 60.0, |_| 1.0), bare_satin(false));
        assert!(out.len() > 200, "{} stitches", out.len());
        assert_eq!(pieces.len(), 1, "one piece of thread");
        let widest = spans(&out).into_iter().fold(0.0f32, f32::max);
        assert!((3.8..=5.0).contains(&widest), "widest stitch {widest} mm");
    }

    #[test]
    fn a_satin_left_to_the_engine_has_underlay_and_pull() {
        let bare = sewn(pen(400, 60.0, |_| 1.0), bare_satin(false)).0;
        let usual = sewn(
            pen(400, 60.0, |_| 1.0),
            StitchSettings {
                width_mm: Some(4.0),
                spacing_mm: Some(0.4),
                ..plain(StitchKind::Satin)
            },
        )
        .0;
        // A walk down its middle, under it.
        assert!(usual.len() > bare.len() + 15, "{} with underlay, {} without", usual.len(), bare.len());
    }

    #[test]
    fn a_resized_satin_is_as_many_times_as_wide() {
        let widest = |width: f32, pressure_width: bool| {
            let (out, _) = sewn(pen_of_width(400, 60.0, |_| 1.0, width), bare_satin(pressure_width));
            spans(&out).into_iter().fold(0.0f32, f32::max)
        };
        for pressure_width in [false, true] {
            let (half, twice) = (widest(0.5, pressure_width), widest(2.0, pressure_width));
            assert!((1.8..=2.6).contains(&half), "half as wide: {half} mm");
            assert!((7.6..=9.6).contains(&twice), "twice as wide: {twice} mm");
            // No wider than a stitch can safely reach, however far it's resized.
            let most = widest(10.0, pressure_width);
            assert!(most <= 14.5, "ten times as wide: {most} mm");
        }
    }

    #[test]
    fn a_lighter_touch_sews_a_narrower_satin() {
        // Pressed hard for the first half, lightly for the second.
        let (out, _) = sewn(pen(400, 60.0, |t| if t < 0.5 { 1.0 } else { 0.1 }), bare_satin(true));
        let mean_span = |from: f32, to: f32| {
            let s: Vec<f32> = out
                .windows(2)
                .filter(|w| w[0].0 >= from && w[0].0 <= to)
                .map(|w| ((w[1].0 - w[0].0).powi(2) + (w[1].1 - w[0].1).powi(2)).sqrt())
                .collect();
            s.iter().sum::<f32>() / s.len() as f32
        };
        let (hard, light) = (mean_span(5.0, 20.0), mean_span(40.0, 55.0));
        assert!(hard > 3.0, "pressed hard: {hard} mm");
        assert!(light < 2.2, "pressed lightly: {light} mm");
    }

    #[test]
    fn a_tap_sews_nothing() {
        let tap = pen(5, 0.0, |_| 1.0);
        // All five samples in one place (the sine of 0 is 0 only at the first).
        let mut still = Vec::new();
        for _ in 0..5 {
            still.extend_from_slice(&tap[0..16]);
        }
        for kind in [StitchKind::Running, StitchKind::Satin, StitchKind::Fill, StitchKind::Manual] {
            for exact in [false, true] {
                assert!(stitch_stroke(still.clone(), plain(kind), NAVY, exact).points.is_empty(), "{kind:?}");
                assert!(stitch_stroke(Vec::new(), plain(kind), NAVY, exact).points.is_empty(), "{kind:?}");
            }
        }
    }

    #[test]
    fn every_kind_for_an_area_sews_inside_what_the_pen_went_round() {
        use StitchKind::*;
        for kind in [Fill, Contour, Applique, Meander, Ripple, Cross, Tartan] {
            let (out, pieces) = sewn(pen_round(30.0, 10.0, -5.0, 0.0), plain(kind));
            assert!(out.len() > 40, "{kind:?}: {} stitches", out.len());
            // (An appliqué's cover and the pull of a fill reach a little out.)
            let reach = out
                .iter()
                .map(|p| ((p.0 - 10.0).powi(2) + (p.1 + 5.0).powi(2)).sqrt())
                .fold(0.0f32, f32::max);
            assert!(reach < 15.0 + 2.5, "{kind:?}: {reach} mm from the middle");
            assert!(!pieces.is_empty());
        }
    }

    #[test]
    fn the_engine_said_is_the_engine_built() {
        // As the lock file has it: the version, and the commit pinned.
        let lock = include_str!("../Cargo.lock");
        let at = lock.find("name = \"zigzag\"\n").expect("no engine among what's built");
        let entry = &lock[at..lock[at..].find("\n\n").map_or(lock.len(), |end| at + end)];
        assert!(entry.contains(&format!("version = \"{ENGINE_VERSION}\"")), "{entry}");
        assert!(entry.contains(&format!("#{ENGINE_COMMIT}")), "{entry}");
        assert_eq!(engine_version(), "0.1.19 (d34c542)");
    }

    /// A motif's lines for the bridge: each a list of places, mm.
    fn motif(lines: &[&[(f32, f32)]]) -> Vec<Vec<u8>> {
        lines.iter().map(|line| places(line)).collect()
    }

    #[test]
    fn a_motif_fill_sews_a_small_drawing_over_and_over_inside_the_area() {
        use StitchKind::*;
        // A zigzag 4 mm across and 2 mm tall, over a round area 30 mm
        // across: rows of it, open, far fewer stitches than a fill.
        let zigzag = motif(&[&[(0.0, 2.0), (2.0, 0.0), (4.0, 2.0)]]);
        let set = StitchSettings { motif: Some(zigzag.clone()), ..plain(Motif) };
        let (out, pieces) = sewn(pen_round(30.0, 10.0, -5.0, 0.0), set.clone());
        let filled = sewn(pen_round(30.0, 10.0, -5.0, 0.0), plain(Fill)).0.len();
        assert!(out.len() > 150 && out.len() * 3 < filled, "{} stitches, {filled} filled", out.len());
        assert!(!pieces.is_empty());
        let reach = out.iter().map(|p| ((p.0 - 10.0).powi(2) + (p.1 + 5.0).powi(2)).sqrt()).fold(0.0f32, f32::max);
        assert!(reach < 15.5, "{reach} mm from the middle");
        // Its stitches go up and down as the zigzag does: none of them
        // level, as a fill's rows are.
        let level = out.windows(2).filter(|w| (w[1].1 - w[0].1).abs() < 0.2 && (w[1].0 - w[0].0).abs() > 1.0).count();
        assert!(level * 10 < out.len(), "{level} level stitches of {}", out.len());
        // With no motif, it's filled.
        assert_eq!(sewn(pen_round(30.0, 10.0, -5.0, 0.0), plain(Motif)).0.len(), filled);

        // Its copies further apart, there are fewer of them; shorter
        // stitches along it, more stitches.
        let count = |set: StitchSettings| sewn(pen_round(30.0, 10.0, -5.0, 0.0), set).0.len();
        let apart = count(StitchSettings { tile_h_mm: Some(4.0), ..set.clone() });
        assert!((apart as f32) < 0.7 * out.len() as f32, "{apart} with the rows twice as far apart, {} before", out.len());
        let wide = count(StitchSettings { tile_w_mm: Some(8.0), ..set.clone() });
        assert!(wide < out.len(), "{wide} with the copies twice as far apart, {} before", out.len());
        let short = count(StitchSettings { length_mm: Some(1.0), ..set.clone() });
        assert!(short > out.len() + 50, "{short} of 1 mm, {} before", out.len());
        // Laid out as a grid, its rows aren't half a copy across from one
        // another, as bricks are: sewn somewhere else.
        let grid = sewn(pen_round(30.0, 10.0, -5.0, 0.0), StitchSettings { layout: Some(MotifLayout::Grid), ..set.clone() }).0;
        assert!(grid.len() > 150);
        assert!(grid != out, "a grid is sewn as bricks are");
        let hex = count(StitchSettings { layout: Some(MotifLayout::Hex), ..set.clone() });
        assert!(hex as f32 > 1.15 * out.len() as f32, "{hex} with the rows packed closer, {} before", out.len());

        // A drawing as a motif: from its top-left corner, with no more
        // points than say where it goes.
        let mut drawn = Vec::new();
        for (x, y) in [(20.0f32, 30.0f32), (23.0, 26.0), (26.0, 30.0)] {
            for v in [x, y, 1.0, 1.0] {
                drawn.extend_from_slice(&v.to_le_bytes());
            }
        }
        let lines = motif_of(drawn, plain(Running), true);
        assert_eq!(lines.len(), 1);
        assert_eq!(points(&lines[0]), [(0.0, 4.0), (3.0, 0.0), (6.0, 4.0)]);
        let own = count(StitchSettings { motif: Some(lines), ..plain(Motif) });
        assert!(own > 50 && own < out.len(), "{own} of a larger motif, {} before", out.len());
        // A line drawn by hand comes to a few points, not all the pen took.
        let wave = motif_of(pen(60, 12.0, |_| 1.0), plain(Running), false);
        assert_eq!(wave.len(), 1);
        assert!(wave[0].len() / 8 >= 3 && wave[0].len() / 8 < 40, "{} points", wave[0].len() / 8);
        assert!(motif_of(Vec::new(), plain(Running), false).is_empty());
        // A straight line has no height: its copies are rows a mm apart.
        let level = count(StitchSettings { motif: Some(motif(&[&[(0.0, 0.0), (5.0, 0.0)]])), ..plain(Motif) });
        assert!(level > 100 && level * 2 < filled, "{level} of a level line, {filled} filled");

        // Written out, ZigZag reads the motif and how it's laid out; and
        // read back here, it's a motif fill still.
        let laid = StitchSettings { tile_w_mm: Some(5.0), tile_h_mm: Some(3.0), layout: Some(MotifLayout::Grid), ..set };
        let svg = export_svg("Motif".to_string(), 100.0, 100.0, vec![object("Leaf", pen_round(30.0, 10.0, -5.0, 0.0), laid.clone(), NAVY)]);
        let document = zigzag::document::Document::from_svg(&svg, "Motif", None).expect("ZigZag doesn't open it");
        let params = &document.shapes[0].params;
        assert_eq!(params.kind, Some(zigzag::params::Kind::Motif));
        assert_eq!(params.motif, Some(vec![vec![(0.0, 2.0), (2.0, 0.0), (4.0, 2.0)]]));
        assert_eq!(params.tile, Some((5.0, 3.0)));
        assert_eq!(params.layout, Some(zigzag::stitch::motif::Layout::Grid));
        let opened = open_svg(svg).expect("what was written isn't read");
        let read = &opened.objects[0].settings;
        assert_eq!(read.kind, Motif);
        assert_eq!((read.motif.clone(), read.tile_w_mm, read.tile_h_mm, read.layout), (Some(zigzag), Some(5.0), Some(3.0), Some(MotifLayout::Grid)));
    }

    #[test]
    fn a_fill_covers_the_area_in_rows_the_way_its_angle_says() {
        let rows = |angle: f64, turned: f32| {
            let (out, _) = sewn(
                pen_round(30.0, 0.0, 0.0, turned),
                StitchSettings {
                    angle: Some(angle),
                    underlay: Some(0),
                    ..plain(Fill)
                },
            );
            // Which way the long stitches go, as an angle from 0 to 180
            // (down the screen from the x axis).
            let (mut x, mut y) = (0.0f32, 0.0f32);
            for w in out.windows(2) {
                let (dx, dy) = (w[1].0 - w[0].0, w[1].1 - w[0].1);
                if dx.hypot(dy) < 2.0 {
                    continue;
                }
                // Doubled, so the two ways along a row are one.
                let twice = 2.0 * dy.atan2(dx);
                x += twice.cos();
                y += twice.sin();
            }
            (y.atan2(x).to_degrees() / 2.0).rem_euclid(180.0)
        };
        use StitchKind::Fill;
        let level = rows(0.0, 0.0);
        assert!(level < 3.0 || level > 177.0, "rows at 0: {level}");
        // The way a clock's hands go, on the screen (y is down).
        let turned = rows(30.0, 0.0);
        assert!((turned - 30.0).abs() < 3.0, "rows at 30: {turned}");
        // Wherever the pen went down.
        let elsewhere = rows(30.0, 90.0);
        assert!((elsewhere - 30.0).abs() < 3.0, "rows at 30, begun elsewhere: {elsewhere}");
    }

    /// A path's points from the bridge: where each is, and its handles.
    fn line_points(bytes: &[u8]) -> Vec<[(f32, f32); 3]> {
        assert_eq!(bytes.len() % 24, 0);
        points(bytes).chunks_exact(3).map(|c| [c[0], c[1], c[2]]).collect()
    }

    /// Of a fill's long stitches, how many lean more than 10° from level.
    fn leaning(pts: &[(f32, f32)]) -> f32 {
        let (mut long, mut lean) = (0, 0);
        for w in pts.windows(2) {
            let (dx, dy) = (w[1].0 - w[0].0, w[1].1 - w[0].1);
            if dx.hypot(dy) < 2.0 {
                continue;
            }
            long += 1;
            let from_level = dy.atan2(dx).to_degrees().rem_euclid(180.0);
            if from_level > 10.0 && from_level < 170.0 {
                lean += 1;
            }
        }
        lean as f32 / long.max(1) as f32
    }

    #[test]
    fn a_fills_rows_follow_an_arc_a_peak_or_a_wave_laid_across_it() {
        let round = || pen_round(30.0, 0.0, 0.0, 0.0);
        let fill = |guide: Option<Vec<u8>>| {
            sewn(round(), StitchSettings { angle: Some(0.0), underlay: Some(0), guide, ..plain(StitchKind::Fill) }).0
        };
        let straight = fill(None);
        assert!(leaning(&straight) < 0.05, "straight rows lean: {}", leaning(&straight));
        for (shape, count) in [(RowShape::Arc, 3), (RowShape::Peak, 3), (RowShape::Wave, 5)] {
            let line = fill_rows(round(), false, 0.0, shape, None);
            let laid = line_points(&line);
            assert_eq!(laid.len(), count, "{shape:?}");
            // From side to side of the round, through its middle.
            let (first, last) = (laid[0][0], laid[count - 1][0]);
            assert!((first.0 + 15.0).abs() < 0.3 && (last.0 - 15.0).abs() < 0.3, "{shape:?}: {first:?} to {last:?}");
            let middle = laid[count / 2][0];
            assert!(middle.0.abs() < 0.2 && middle.1.abs() < 0.2, "{shape:?}: {middle:?}");
            assert_eq!(
                fill_rows_laid(round(), false, 0.0, line.clone()),
                Some(RowsLaid { shape, over: false }),
                "{shape:?}"
            );
            // Its rows go the way the line does: not level any more.
            let rows = fill(Some(line.clone()));
            assert!(rows.len() > straight.len() / 2, "{shape:?}: {} stitches", rows.len());
            assert!(leaning(&rows) > 0.3, "{shape:?}: {} of its rows lean", leaning(&rows));
            // Laid again, it's the other way up.
            let again = fill_rows(round(), false, 0.0, shape, Some(line.clone()));
            assert_ne!(again, line, "{shape:?}");
            assert_eq!(
                fill_rows_laid(round(), false, 0.0, again.clone()),
                Some(RowsLaid { shape, over: true }),
                "{shape:?}"
            );
            // And once more, as it was.
            assert_eq!(line_points(&fill_rows(round(), false, 0.0, shape, Some(again))), laid, "{shape:?}");
        }
        // (A peak bulges up the cloth: its ends lower than its point.)
        let peak = line_points(&fill_rows(round(), false, 0.0, RowShape::Peak, None));
        assert!(peak[0][0].1 > peak[1][0].1 + 5.0, "{peak:?}");
    }

    #[test]
    fn a_direction_line_goes_round_with_the_angle() {
        let round = || pen_round(30.0, 0.0, 0.0, 0.0);
        // A wave laid level is a wave still, laid upright.
        let wave = fill_rows(round(), false, 0.0, RowShape::Wave, None);
        let upright = fill_line_turned(round(), false, wave.clone(), 0.0, 90.0);
        assert_eq!(fill_rows_laid(round(), false, 90.0, upright.clone()), Some(RowsLaid { shape: RowShape::Wave, over: false }));
        let ends = line_points(&upright);
        assert!(ends[0][0].0.abs() < 0.3 && (ends[0][0].1 + 15.0).abs() < 0.3, "{:?}", ends[0]);
        // A line laid by hand turns about the middle of its ends.
        let mut by_hand = Vec::new();
        for (x, y) in [(-10.0f32, 2.0f32), (0.0, 6.0), (10.0, 2.0)] {
            for v in [x, y, x, y, x, y] {
                by_hand.extend_from_slice(&v.to_le_bytes());
            }
        }
        assert_eq!(fill_rows_laid(round(), false, 0.0, by_hand.clone()), None);
        let turned = line_points(&fill_line_turned(round(), false, by_hand, 0.0, 90.0));
        let at = |k: usize| turned[k][0];
        assert!(at(0).0.abs() < 0.01 && (at(0).1 + 8.0).abs() < 0.01, "{:?}", at(0));
        assert!((at(1).0 + 4.0).abs() < 0.01 && (at(1).1 - 2.0).abs() < 0.01, "{:?}", at(1));
        assert!(at(2).0.abs() < 0.01 && (at(2).1 - 12.0).abs() < 0.01, "{:?}", at(2));
    }

    #[test]
    fn a_point_of_a_direction_line_dragged_bends_it_and_a_tap_on_it_adds_a_point() {
        let mut straight = Vec::new();
        for (x, y) in [(-10.0f32, 0.0f32), (0.0, 0.0), (10.0, 0.0)] {
            for v in [x, y, x, y, x, y] {
                straight.extend_from_slice(&v.to_le_bytes());
            }
        }
        // Its middle point: the arc through the three.
        let bent = line_points(&fill_line_dragged(straight.clone(), 1, 0.0, -4.0));
        assert_eq!(bent.len(), 3);
        assert_eq!((bent[0][0], bent[2][0]), ((-10.0, 0.0), (10.0, 0.0)));
        assert!(bent[1][0].0.abs() < 1e-3 && (bent[1][0].1 + 4.0).abs() < 1e-3, "{:?}", bent[1]);
        assert!(bent[1][2].0 > 1.0 && (bent[1][2].1 + 4.0).abs() < 1e-3, "no curve through it: {:?}", bent[1]);
        // An end: it moves, and nothing else.
        let moved = line_points(&fill_line_dragged(straight.clone(), 2, 10.0, 5.0));
        assert_eq!(moved[2], [(10.0, 5.0); 3]);
        assert_eq!(moved[..2], line_points(&straight)[..2]);
        // One more point where it's tapped, none away from it.
        let split = line_points(&fill_line_split(straight.clone(), 5.0, 0.3, 1.0));
        assert_eq!(split.len(), 4);
        assert!((split[2][0].0 - 5.0).abs() < 0.05 && split[2][0].1.abs() < 0.05, "{:?}", split[2]);
        assert_eq!(fill_line_split(straight.clone(), 5.0, 4.0, 1.0), straight);
    }

    /// A text as it's set to begin with, in a font the app comes with.
    fn lettering(text: &str) -> TextSettings {
        use_text_fonts(concat!(env!("CARGO_MANIFEST_DIR"), "/../Broidy/Fonts").to_string());
        TextSettings {
            text: text.to_string(),
            font: "Oswald".to_string(),
            size_mm: 8.0,
            spacing_mm: 0.4,
            bold: false,
            italic: false,
            leading: 1.5,
            align: TextAlign::Center,
            h_scale: 100.0,
            v_scale: 100.0,
            arc_mm: 0.0,
            path: None,
            path_closed: false,
            path_start: 0.0,
            path_end: None,
            path_flip: false,
            kern: Vec::new(),
        }
    }

    /// The box round stitches: its middle, and how wide and tall it is.
    fn boxed(pts: &[(f32, f32)]) -> ((f32, f32), (f32, f32)) {
        let (mut x0, mut y0, mut x1, mut y1) = (f32::MAX, f32::MAX, f32::MIN, f32::MIN);
        for &(x, y) in pts {
            (x0, y0, x1, y1) = (x0.min(x), y0.min(y), x1.max(x), y1.max(y));
        }
        (((x0 + x1) / 2.0, (y0 + y1) / 2.0), (x1 - x0, y1 - y0))
    }

    fn text_sewn(text: TextSettings, kind: StitchKind, x: f32, y: f32, turned: f32) -> Vec<(f32, f32)> {
        points(&stitch_text(text, plain(kind), x, y, turned, false, NAVY).points)
    }

    #[test]
    fn the_fonts_the_app_comes_with_are_there_to_set_text_in() {
        lettering("");
        let fonts = text_fonts();
        for family in ["Oswald", "Dancing Script", "Hershey Sans", "Relief SingleLine"] {
            assert!(fonts.iter().any(|f| f == family), "no {family}");
        }
        assert!(fonts.iter().any(|f| *f == text_font()), "the usual font isn't one of them");
    }

    #[test]
    fn a_text_is_sewn_as_tall_as_its_set_where_its_put() {
        let sewn = text_sewn(lettering("HEN"), StitchKind::Satin, 12.0, -7.0, 0.0);
        assert!(sewn.len() > 100, "{} stitches", sewn.len());
        let (middle, size) = boxed(&sewn);
        assert!((middle.0 - 12.0).abs() < 0.6 && (middle.1 + 7.0).abs() < 0.6, "{middle:?}");
        // Capitals 8 mm tall (and a little for the thread's pull).
        assert!((size.1 - 8.0).abs() < 1.0, "{size:?}");
        assert!(size.0 > 10.0, "{size:?}");
        // No text, nothing; nor of a text of spaces.
        assert!(text_sewn(lettering(" "), StitchKind::Satin, 0.0, 0.0, 0.0).is_empty());
        // Taller, wider and with more room between letters, it's larger.
        let taller = boxed(&text_sewn(TextSettings { size_mm: 16.0, ..lettering("HEN") }, StitchKind::Satin, 0.0, 0.0, 0.0)).1;
        assert!((taller.1 - 16.0).abs() < 1.5 && taller.0 > 1.7 * size.0, "{taller:?}");
        let wider = boxed(&text_sewn(TextSettings { h_scale: 150.0, ..lettering("HEN") }, StitchKind::Satin, 0.0, 0.0, 0.0)).1;
        assert!(wider.0 > 1.3 * size.0 && (wider.1 - size.1).abs() < 0.6, "{wider:?}");
        let spaced = boxed(&text_sewn(TextSettings { spacing_mm: 3.0, ..lettering("HEN") }, StitchKind::Satin, 0.0, 0.0, 0.0)).1;
        assert!((spaced.0 - size.0 - 2.0 * 2.6).abs() < 1.0, "{spaced:?} from {size:?}");
        // More room before one letter only.
        let kerned = TextSettings { kern: vec![TextKern { at: 2, mm: 2.0 }], ..lettering("HEN") };
        let kerned = boxed(&text_sewn(kerned, StitchKind::Satin, 0.0, 0.0, 0.0)).1;
        assert!((kerned.0 - size.0 - 2.0).abs() < 0.6, "{kerned:?} from {size:?}");
        // Turned a quarter, it's as tall as it was wide.
        let turned = boxed(&text_sewn(lettering("HEN"), StitchKind::Satin, 12.0, -7.0, 90.0));
        assert!((turned.1.0 - size.1).abs() < 0.3 && (turned.1.1 - size.0).abs() < 0.3, "{turned:?}");
        assert!((turned.0.0 - 12.0).abs() < 0.6 && (turned.0.1 + 7.0).abs() < 0.6, "{turned:?}");
    }

    #[test]
    fn a_text_is_sewn_in_the_kind_of_stitch_and_the_style_its_given() {
        let satin = text_sewn(lettering("Bo"), StitchKind::Satin, 0.0, 0.0, 0.0);
        let fill = text_sewn(lettering("Bo"), StitchKind::Fill, 0.0, 0.0, 0.0);
        let run = text_sewn(lettering("Bo"), StitchKind::Running, 0.0, 0.0, 0.0);
        assert!(run.len() > 20 && run.len() < satin.len() / 2, "{} run, {} satin", run.len(), satin.len());
        assert!(fill.len() > 50 && fill != satin, "{} fill", fill.len());
        // Bold is heavier; italic leans.
        let bold = text_sewn(TextSettings { bold: true, ..lettering("Bo") }, StitchKind::Fill, 0.0, 0.0, 0.0);
        assert!(bold.len() > fill.len(), "{} bold, {} not", bold.len(), fill.len());
        // (In a font that has italics: of the ones the app comes with,
        // none does. One of the system's, where it's there.)
        if text_fonts().iter().any(|f| f == "Helvetica") {
            let helvetica = |italic: bool| {
                let text = TextSettings { font: "Helvetica".to_string(), italic, ..lettering("Bo") };
                text_sewn(text, StitchKind::Fill, 0.0, 0.0, 0.0)
            };
            assert!(helvetica(true) != helvetica(false), "italic is sewn as upright");
        }
        // A font drawn as single lines has nothing to fill: a line of stitches.
        let lines = text_sewn(TextSettings { font: "Hershey Sans".to_string(), ..lettering("Bo") }, StitchKind::Running, 0.0, 0.0, 0.0);
        assert!(lines.len() > 10, "{} stitches", lines.len());
        // As shapes: outlines to fill (a B's, and the two it has inside
        // it, and an o's two), where they're sewn; or the lines of a font
        // drawn in lines.
        let outline = text_outline(lettering("Bo"), 5.0, 5.0, 0.0, false);
        assert!(outline.filled && outline.lines.len() == 5, "{} outlines", outline.lines.len());
        let all: Vec<(f32, f32)> = outline.lines.iter().flat_map(|line| points(line)).collect();
        let (middle, size) = boxed(&all);
        assert!((middle.0 - 5.0).abs() < 0.6 && (middle.1 - 5.0).abs() < 0.6 && (size.1 - 8.0).abs() < 1.0, "{middle:?}, {size:?}");
        let single = text_outline(TextSettings { font: "Hershey Sans".to_string(), ..lettering("Bo") }, 0.0, 0.0, 0.0, false);
        assert!(!single.lines.is_empty(), "no lines of a font drawn in lines");
    }

    #[test]
    fn a_text_has_lines_and_goes_on_an_arc_or_a_path() {
        let one = boxed(&text_sewn(lettering("HEN"), StitchKind::Fill, 0.0, 0.0, 0.0)).1;
        // Lines, one and a half letters apart; closer with less leading.
        let two = boxed(&text_sewn(lettering("HEN\nHEN"), StitchKind::Fill, 0.0, 0.0, 0.0)).1;
        assert!((two.1 - one.1 - 12.0).abs() < 1.0, "{two:?} from {one:?}");
        let closer = boxed(&text_sewn(TextSettings { leading: 1.0, ..lettering("HEN\nHEN") }, StitchKind::Fill, 0.0, 0.0, 0.0)).1;
        assert!((closer.1 - one.1 - 8.0).abs() < 1.0, "{closer:?}");
        // Lines of different lengths, to one side or the other.
        let left = text_sewn(TextSettings { align: TextAlign::Left, ..lettering("HENHEN\nH") }, StitchKind::Fill, 0.0, 0.0, 0.0);
        let right = text_sewn(TextSettings { align: TextAlign::Right, ..lettering("HENHEN\nH") }, StitchKind::Fill, 0.0, 0.0, 0.0);
        let low = |pts: &[(f32, f32)]| {
            let below: Vec<f32> = pts.iter().filter(|p| p.1 > 3.0).map(|p| p.0).collect();
            below.iter().sum::<f32>() / below.len().max(1) as f32
        };
        assert!(low(&left) < -5.0 && low(&right) > 5.0, "{} and {}", low(&left), low(&right));
        // Over an arc, it's taller than straight, its letters fanned out;
        // under one, taller too, their tops drawn together.
        let over = boxed(&text_sewn(TextSettings { arc_mm: 15.0, ..lettering("HENHEN") }, StitchKind::Fill, 0.0, 0.0, 0.0)).1;
        let under = boxed(&text_sewn(TextSettings { arc_mm: -15.0, ..lettering("HENHEN") }, StitchKind::Fill, 0.0, 0.0, 0.0)).1;
        assert!(over.1 > one.1 + 3.0 && under.1 > one.1 + 3.0 && over.0 > under.0 + 5.0, "{over:?} and {under:?} from {one:?}");
        // Along a path: a line going up the cloth, where it is.
        let mut path = Vec::new();
        for (x, y) in [(20.0f32, 30.0f32), (20.0, -30.0)] {
            for v in [x, y, x, y, x, y] {
                path.extend_from_slice(&v.to_le_bytes());
            }
        }
        let along = TextSettings { path: Some(path), align: TextAlign::Left, ..lettering("HEN") };
        let (middle, size) = boxed(&text_sewn(along.clone(), StitchKind::Fill, 0.0, 0.0, 0.0));
        assert!(size.1 > 1.5 * size.0, "not up the cloth: {size:?}");
        assert!(middle.0 < 20.0 && middle.0 > 10.0 && middle.1 > 5.0, "{middle:?}");
        // On its other side; and further along it.
        let flipped = boxed(&text_sewn(TextSettings { path_flip: true, ..along.clone() }, StitchKind::Fill, 0.0, 0.0, 0.0)).0;
        assert!(flipped.0 > 20.0, "{flipped:?}");
        let further = boxed(&text_sewn(TextSettings { path_start: 0.5, ..along }, StitchKind::Fill, 0.0, 0.0, 0.0)).0;
        assert!(further.1 < middle.1 - 20.0, "{further:?} from {middle:?}");
    }

    #[test]
    fn a_text_turned_over_reads_as_in_a_mirror() {
        // An L: its foot is to the right of its stem; turned over, to the
        // left. Stitch for stitch, it's the same text across its middle.
        let sewn = |turned: f32, mirrored: bool| {
            points(&stitch_text(lettering("L"), plain(StitchKind::Fill), 12.0, -7.0, turned, mirrored, NAVY).points)
        };
        let (plain_l, over) = (sewn(0.0, false), sewn(0.0, true));
        assert_eq!(plain_l.len(), over.len());
        assert!(plain_l.len() > 50);
        for (a, b) in plain_l.iter().zip(&over) {
            assert!((b.0 - (24.0 - a.0)).abs() < 0.11 && (b.1 - a.1).abs() < 0.11, "{a:?} became {b:?}");
        }
        // (Where most of its stitches are: the stem's side.)
        let mean = |pts: &[(f32, f32)]| pts.iter().map(|p| p.0).sum::<f32>() / pts.len() as f32;
        let (middle, _) = boxed(&plain_l);
        assert!(mean(&plain_l) < middle.0 - 0.2, "an L with no stem to its left");
        assert!(mean(&over) > boxed(&over).0 .0 + 0.2, "turned over, its stem isn't to the right");
        // Turned over first, then turned: a quarter turn takes what was
        // (dx, dy) from the middle to (-dy, dx).
        let turned = sewn(90.0, true);
        for (a, b) in over.iter().zip(&turned) {
            let (dx, dy) = (a.0 - 12.0, a.1 + 7.0);
            assert!((b.0 - (12.0 - dy)).abs() < 0.11 && (b.1 - (-7.0 + dx)).abs() < 0.11, "{a:?} became {b:?}");
        }
        // Its letters' shapes are turned over as its stitches are.
        let shape = |mirrored: bool| {
            let outline = text_outline(lettering("L"), 12.0, -7.0, 0.0, mirrored);
            outline.lines.iter().flat_map(|line| points(line)).collect::<Vec<_>>()
        };
        for (a, b) in shape(false).iter().zip(&shape(true)) {
            assert!((b.0 - (24.0 - a.0)).abs() < 0.01 && (b.1 - a.1).abs() < 0.01, "{a:?} became {b:?}");
        }

        // On a path, it's turned over where the path is: a line up the
        // cloth has the text to its left, and turned over to its right.
        let mut path = Vec::new();
        for (x, y) in [(20.0f32, 30.0f32), (20.0, -30.0)] {
            for v in [x, y, x, y, x, y] {
                path.extend_from_slice(&v.to_le_bytes());
            }
        }
        let along = TextSettings { path: Some(path), align: TextAlign::Left, ..lettering("HEN") };
        let on = |mirrored: bool| {
            boxed(&points(&stitch_text(along.clone(), plain(StitchKind::Fill), 0.0, 0.0, 0.0, mirrored, NAVY).points))
        };
        let ((left, over), (size, over_size)) = ((on(false).0, on(true).0), (on(false).1, on(true).1));
        assert!(left.0 < 20.0 && over.0 > 20.0, "{left:?} and {over:?}");
        assert!((over.0 - (40.0 - left.0)).abs() < 0.3 && (over.1 - left.1).abs() < 0.3, "{left:?} and {over:?}");
        assert!((size.0 - over_size.0).abs() < 0.3 && (size.1 - over_size.1).abs() < 0.3);

        // Written out as a drawing, it's turned over for ZigZag too.
        let said = lettering("L");
        let text = ExportObject {
            sewn: stitch_text(said.clone(), plain(StitchKind::Fill), 12.0, -7.0, 0.0, true, NAVY),
            text: Some(said),
            x: 12.0,
            y: -7.0,
            mirrored: true,
            ..object("L", Vec::new(), plain(StitchKind::Fill), NAVY)
        };
        let svg = export_svg("L".to_string(), 100.0, 100.0, vec![text]);
        let document = zigzag::document::Document::from_svg(&svg, "L", None).expect("ZigZag doesn't open it");
        let planned = zigzag::design::plan("", &document.shapes[..1], &zigzag::design::PlanOptions::default());
        let there: Vec<(f32, f32)> = planned
            .blocks
            .iter()
            .flat_map(|block| &block.runs)
            .flat_map(|run| &run.pts)
            .map(|p| ((p.x / UNITS) as f32, (p.y / UNITS) as f32))
            .collect();
        assert!(there.len() > 50, "{} stitches there", there.len());
        assert!(mean(&there) > boxed(&there).0 .0 + 0.2, "written out, its stem isn't to the right");
    }

    /// How much an outline from the bridge goes round, mm².
    fn round_of(ring: &[u8]) -> f32 {
        let pts = points(ring);
        let n = pts.len();
        ((0..n).map(|k| pts[k].0 * pts[(k + 1) % n].1 - pts[(k + 1) % n].0 * pts[k].1).sum::<f32>() / 2.0).abs()
    }

    #[test]
    fn the_eraser_takes_what_its_rubbed_over_out_of_an_area() {
        let round = || pen_round(30.0, 0.0, 0.0, 0.0);
        let whole = std::f32::consts::PI * 15.0 * 15.0;
        // Beside it, nothing.
        let beside = erase_area(round(), false, Vec::new(), places(&[(30.0, -10.0), (30.0, 10.0)]), 4.0, false);
        assert!(!beside.touched && beside.pieces.is_empty());
        // Right across it: two pieces, a band 4 mm wide gone from between
        // them.
        let across = erase_area(round(), false, Vec::new(), places(&[(-25.0, 0.0), (25.0, 0.0)]), 4.0, false);
        assert!(across.touched);
        assert_eq!(across.pieces.len(), 2);
        assert!(across.pieces.iter().all(|piece| piece.holes.is_empty()));
        let left: f32 = across.pieces.iter().map(|piece| round_of(&piece.outline)).sum();
        assert!((whole - left - 4.0 * 29.8).abs() < 8.0, "{left} left of {whole}");
        for piece in &across.pieces {
            let (middle, size) = boxed(&points(&piece.outline));
            assert!(middle.1.abs() > 6.0 && size.1 < 13.5 && size.1 > 12.0, "{middle:?}, {size:?}");
        }
        // A bite out of its edge: one piece still, smaller.
        let bitten = erase_area(round(), false, Vec::new(), places(&[(15.0, 0.0)]), 8.0, false);
        assert!(bitten.touched && bitten.pieces.len() == 1 && bitten.pieces[0].holes.is_empty());
        assert!(round_of(&bitten.pieces[0].outline) < whole - 15.0);
        // A dab in the middle of it: a hole, 6 mm across, and no stitches
        // sewn in it.
        let dabbed = erase_area(round(), false, Vec::new(), places(&[(0.0, 0.0)]), 6.0, false);
        assert!(dabbed.touched);
        assert_eq!(dabbed.pieces.len(), 1);
        let holed = &dabbed.pieces[0];
        assert_eq!(holed.holes.len(), 1);
        assert!((round_of(&holed.outline) - whole).abs() < 8.0);
        assert!((round_of(&holed.holes[0]) - std::f32::consts::PI * 9.0).abs() < 2.0, "{}", round_of(&holed.holes[0]));
        let mut outline = Vec::new();
        for (x, y) in points(&holed.outline) {
            for v in [x, y, 1.0, 1.0] {
                outline.extend_from_slice(&v.to_le_bytes());
            }
        }
        let fill = StitchSettings { underlay: Some(0), ..plain(StitchKind::Fill) };
        let sewn = points(&stitch_area(outline.clone(), holed.holes.clone(), fill.clone(), NAVY, true).points);
        let solid = points(&stitch_area(outline.clone(), Vec::new(), fill, NAVY, true).points);
        // (As many stitches or more: its rows are sewn round the hole.)
        assert!(sewn.len() > 200, "{} with the hole, {} without", sewn.len(), solid.len());
        assert!(sewn.iter().all(|p| p.0.hypot(p.1) > 2.3), "a stitch in the hole");
        assert!(solid.iter().any(|p| p.0.hypot(p.1) < 2.0));
        // Rubbed from the hole out to the edge, the hole is a bay.
        let opened = erase_area(outline.clone(), true, holed.holes.clone(), places(&[(0.0, 0.0), (20.0, 0.0)]), 4.0, false);
        assert!(opened.touched && opened.pieces.len() == 1 && opened.pieces[0].holes.is_empty());
        // And all of it rubbed over, it's gone.
        let gone = erase_area(round(), false, Vec::new(), places(&[(-20.0, 0.0), (20.0, 0.0)]), 40.0, false);
        assert!(gone.touched && gone.pieces.is_empty());
    }

    #[test]
    fn the_eraser_parts_a_round_drawn_by_hand_and_not_quite_closed() {
        let mut round = Vec::new();
        for i in 0..=200 {
            let turn = i as f32 / 200.0 * 1.9 * std::f32::consts::PI;
            for v in [16.0 * turn.cos(), 12.0 * turn.sin(), 1.0, 1.0] {
                round.extend_from_slice(&v.to_le_bytes());
            }
        }
        // Rubbed down the middle of it, by a hand: many places.
        let down: Vec<(f32, f32)> = (0..=60).map(|i| (0.0, -22.0 + i as f32 * 44.0 / 60.0)).collect();
        let parted = erase_area(round, false, Vec::new(), places(&down), 3.0, false);
        assert!(parted.touched);
        assert_eq!(parted.pieces.len(), 2, "{:?}", parted.pieces.iter().map(|p| round_of(&p.outline)).collect::<Vec<_>>());
    }

    #[test]
    fn a_square_eraser_rubs_out_a_square_that_stays_upright() {
        let round = || pen_round(30.0, 0.0, 0.0, 0.0);
        // A dab: a square hole, 6 mm a side (a disc's is less).
        let dabbed = erase_area(round(), false, Vec::new(), places(&[(0.0, 0.0)]), 6.0, true);
        assert!(dabbed.touched && dabbed.pieces.len() == 1 && dabbed.pieces[0].holes.len() == 1);
        let hole = &dabbed.pieces[0].holes[0];
        assert!((round_of(hole) - 36.0).abs() < 0.5, "{}", round_of(hole));
        let (middle, size) = boxed(&points(hole));
        assert!(middle.0.abs() < 0.05 && middle.1.abs() < 0.05 && (size.0 - 6.0).abs() < 0.05 && (size.1 - 6.0).abs() < 0.05);
        // Taken across at a slant, it's wider than it is a side: from one
        // of its corners to the one across from it.
        let slanted = erase_area(round(), false, Vec::new(), places(&[(-3.0, -3.0), (3.0, 3.0)]), 4.0, true);
        let hole = &slanted.pieces[0].holes[0];
        assert!((round_of(hole) - (16.0 + 2.0 * 4.0 * 6.0)).abs() < 0.5, "{}", round_of(hole));
        // And a line under it is cut at its sides: 2 mm either way of a
        // dab 4 mm a side, wherever across its top or bottom it is.
        let mut line = Vec::new();
        for (x, y) in [(-10.0f32, 1.9f32), (10.0, 1.9)] {
            for v in [x, y, x, y, x, y] {
                line.extend_from_slice(&v.to_le_bytes());
            }
        }
        let cut = erase_line(line.clone(), false, places(&[(0.0, 0.0)]), 4.0, 0.5, true);
        assert!(cut.touched);
        assert_eq!(cut.pieces.len(), 2);
        let first = line_points(&cut.pieces[0]);
        assert!((first[first.len() - 1][0].0 + 2.0).abs() < 0.15, "{:?}", first[first.len() - 1]);
        // (A disc that size doesn't reach it there.)
        assert!(!erase_line(line, false, places(&[(0.0, 0.0)]), 3.6, 0.5, false).touched);
    }

    #[test]
    fn a_stretch_of_a_path_dragged_bends_into_a_curve() {
        let mut square = Vec::new();
        for (x, y) in [(-10.0f32, -10.0f32), (10.0, -10.0), (10.0, 10.0), (-10.0, 10.0)] {
            for v in [x, y, x, y, x, y] {
                square.extend_from_slice(&v.to_le_bytes());
            }
        }
        // Its top, dragged up by its middle: the corners stay, and the
        // handles towards each other go up, so the middle is 6 mm higher.
        let bent = line_points(&path_bend(square.clone(), true, 0, 0.5, 0.0, -6.0));
        assert_eq!(bent.len(), 4);
        assert_eq!((bent[0][0], bent[1][0]), ((-10.0, -10.0), (10.0, -10.0)));
        let (out, into) = (bent[0][2], bent[1][1]);
        assert!((out.1 + 18.0).abs() < 0.01 && (into.1 + 18.0).abs() < 0.01, "{out:?}, {into:?}");
        // (The middle of a curve is 3/4 of the way to its handles.)
        let middle = 0.125 * (-10.0) + 0.375 * out.1 + 0.375 * into.1 + 0.125 * (-10.0);
        assert!((middle + 16.0).abs() < 0.01, "{middle}");
        // The rest of it is as it was.
        assert_eq!(bent[2], [(10.0, 10.0); 3]);
        assert_eq!(bent[3][0], (-10.0, 10.0));
        // The stretch that closes it bends too; one there isn't, doesn't.
        assert_ne!(path_bend(square.clone(), true, 3, 0.5, -4.0, 0.0), square);
        assert_eq!(path_bend(square.clone(), false, 3, 0.5, -4.0, 0.0), square);
    }

    #[test]
    fn the_eraser_cuts_a_line_where_it_passes_over_it() {
        let path = |corners: &[(f32, f32)]| {
            let mut bytes = Vec::new();
            for &(x, y) in corners {
                for v in [x, y, x, y, x, y] {
                    bytes.extend_from_slice(&v.to_le_bytes());
                }
            }
            bytes
        };
        let line = || path(&[(-10.0, 0.0), (10.0, 0.0)]);
        // Beside it, nothing.
        let beside = erase_line(line(), false, places(&[(0.0, 5.0)]), 4.0, 0.5, false);
        assert!(!beside.touched && beside.pieces.is_empty());
        // Across its middle: two lines, 4 mm gone from between them.
        let cut = erase_line(line(), false, places(&[(0.0, -5.0), (0.0, 5.0)]), 4.0, 0.5, false);
        assert!(cut.touched);
        assert_eq!(cut.pieces.len(), 2);
        let ends: Vec<(f32, f32)> = cut.pieces.iter().map(|piece| {
            let at = line_points(piece);
            (at[0][0].0, at[at.len() - 1][0].0)
        }).collect();
        assert!((ends[0].0 + 10.0).abs() < 0.01 && (ends[0].1 + 2.0).abs() < 0.2, "{ends:?}");
        assert!((ends[1].0 - 2.0).abs() < 0.2 && (ends[1].1 - 10.0).abs() < 0.01, "{ends:?}");
        // Near an end, what's left past it is too short to keep.
        let trimmed = erase_line(line(), false, places(&[(8.5, 0.0)]), 2.0, 1.0, false);
        assert!(trimmed.touched && trimmed.pieces.len() == 1, "{} pieces", trimmed.pieces.len());
        // All of it, gone.
        let gone = erase_line(line(), false, places(&[(-10.0, 0.0), (10.0, 0.0)]), 4.0, 0.5, false);
        assert!(gone.touched && gone.pieces.is_empty());
        // A shape's outline, cut once, is one line: open.
        let square = path(&[(-10.0, -10.0), (10.0, -10.0), (10.0, 10.0), (-10.0, 10.0)]);
        let opened = erase_line(square, true, places(&[(0.0, -10.0)]), 4.0, 0.5, false);
        assert!(opened.touched);
        assert_eq!(opened.pieces.len(), 1);
        assert!(line_points(&opened.pieces[0]).len() >= 5);
    }

    /// A stroke as an object to write out, sewn as it's set.
    fn object(name: &str, samples: Vec<u8>, settings: StitchSettings, thread: u32) -> ExportObject {
        ExportObject {
            name: name.to_string(),
            thread,
            sewn: stitch_stroke(samples.clone(), settings.clone(), thread, false),
            settings,
            samples,
            exact: false,
            holes: Vec::new(),
            column: None,
            text: None,
            x: 0.0,
            y: 0.0,
            turned: 0.0,
            mirrored: false,
            photo: None,
            after: AfterSewn::Trim,
        }
    }

    #[test]
    fn a_border_is_written_as_the_stitches_it_is() {
        // Round a box 30 by 20 mm: 44 holes, each sewn twice.
        let outline: Vec<u8> = [(-15.0f32, -10.0f32), (15.0, -10.0), (15.0, 10.0), (-15.0, 10.0), (-15.0, -10.0)]
            .iter()
            .flat_map(|&(x, y)| [x, y, 1.0, 1.0])
            .flat_map(f32::to_le_bytes)
            .collect();
        let settings = plain(StitchKind::Border);
        let sewn = stitch_stroke(outline.clone(), settings.clone(), 0x63460A, true);
        assert_eq!(sewn.points.len() / 8, 88);
        let written = ExportObject { sewn: sewn.clone(), exact: true, ..object("Border 1", outline, settings, 0x63460A) };
        assert!(!export_machine("Border".to_string(), vec![written.clone()], "dst".to_string()).is_empty());
        // In a drawing, stitches put where they are: read back, the same
        // needle points, to sew by hand.
        let opened = open_svg(export_svg("Border".to_string(), 130.0, 180.0, vec![written])).expect("what was written isn't read");
        assert_eq!(opened.objects.len(), 1);
        let read = &opened.objects[0];
        assert_eq!((read.settings.kind, read.thread), (StitchKind::Manual, 0x63460A));
        let again: Vec<u8> = points(&read.line).iter().flat_map(|&(x, y)| [x, y, 1.0, 1.0]).flat_map(f32::to_le_bytes).collect();
        let resewn = stitch_stroke(again, read.settings.clone(), read.thread, true);
        assert_eq!(resewn.points.len(), sewn.points.len());
        for (a, b) in points(&resewn.points).iter().zip(points(&sewn.points)) {
            assert!((a.0 - b.0).abs() < 0.06 && (a.1 - b.1).abs() < 0.06, "{a:?} for {b:?}");
        }
    }

    #[test]
    fn a_photo_is_written_with_its_picture_and_read_back_where_it_was() {
        use crate::photo::tests::{corners, halves};
        // A frame moved off the middle and turned a little: 60 by 40 mm.
        let (sin, cos) = 20f32.to_radians().sin_cos();
        let at = |x: f32, y: f32| (15.0 + x * cos - y * sin, -8.0 + x * sin + y * cos);
        let frame = [at(-30.0, -20.0), at(30.0, -20.0), at(30.0, 20.0), at(-30.0, 20.0)];
        let settings = StitchSettings {
            angle: Some(30.0),
            spacing_mm: Some(1.2),
            contrast: Some(25.0),
            dark_fabric: Some(true),
            ..plain(StitchKind::Photo)
        };
        let picture = halves();
        let sewn = stitch_photo(picture.clone(), corners(frame), settings.clone(), 0xF0F0F0);
        assert!(sewn.points.len() / 8 > 500);
        let samples: Vec<u8> =
            frame.iter().flat_map(|&(x, y)| [x, y, 1.0, 1.0]).flat_map(f32::to_le_bytes).collect();
        let written = ExportObject {
            photo: Some(picture),
            sewn: sewn.clone(),
            exact: true,
            ..object("Portrait", samples, settings.clone(), 0xF0F0F0)
        };
        // A machine's file has its stitches, as anything else's.
        assert!(!export_machine("Photo".to_string(), vec![written.clone()], "dst".to_string()).is_empty());
        // The drawing keeps its picture, and says it's a photo.
        let svg = export_svg("Photo".to_string(), 130.0, 180.0, vec![written]);
        assert!(svg.contains("data:image/png;base64,"), "no picture in it");
        let opened = open_svg(svg).expect("what was written isn't read");
        assert_eq!(opened.objects.len(), 1);
        let read = &opened.objects[0];
        assert_eq!(read.settings.kind, StitchKind::Photo);
        assert_eq!(read.thread, 0xF0F0F0);
        assert_eq!(read.settings.angle, Some(30.0));
        assert_eq!(read.settings.spacing_mm, Some(1.2));
        assert_eq!(read.settings.contrast, Some(25.0));
        assert_eq!(read.settings.dark_fabric, Some(true));
        // Its frame is where it was, corner for corner…
        let corners_read: Vec<f32> = read.line.chunks_exact(4).map(|c| f32::from_le_bytes([c[0], c[1], c[2], c[3]])).collect();
        assert_eq!(corners_read.len(), 8);
        for (k, &(x, y)) in frame.iter().enumerate() {
            let (rx, ry) = (corners_read[k * 2], corners_read[k * 2 + 1]);
            assert!((rx - x).abs() < 0.11 && (ry - y).abs() < 0.11, "corner {k}: ({rx}, {ry}), not ({x}, {y})");
        }
        // …and it's sewn again as it was: as many stitches, give or take.
        let again = stitch_photo(read.photo.clone().expect("its picture"), read.line.clone(), read.settings.clone(), read.thread);
        let (was, is) = (sewn.points.len() as f64 / 8.0, again.points.len() as f64 / 8.0);
        assert!((was - is).abs() < was * 0.05, "{was} stitches, then {is}");
    }

    #[test]
    fn a_design_is_written_as_the_files_machines_read() {
        let line = object("Line", pen(40, 30.0, |_| 1.0), plain(StitchKind::Running), NAVY);
        let column = object("Column", pen(40, 30.0, |_| 1.0), bare_satin(false), 0xC8102E);
        let stitches = (line.sewn.points.len() + column.sewn.points.len()) / 8;
        assert!(stitches > 100);
        let both = || vec![line.clone(), column.clone()];
        // Each as its machines know it.
        let pes = export_machine("Rose".to_string(), both(), "pes".to_string());
        assert!(pes.starts_with(b"#PES"), "{:?}", &pes[..8.min(pes.len())]);
        let dst = export_machine("Rose".to_string(), both(), "dst".to_string());
        assert!(dst.starts_with(b"LA:Rose"), "{:?}", String::from_utf8_lossy(&dst[..16.min(dst.len())]));
        // (A DST is three bytes a stitch, after its heading of 512: every
        // stitch is there, and the moves and the change of thread.)
        assert!(dst.len() >= 512 + 3 * stitches, "{} bytes for {stitches} stitches", dst.len());
        let vp3 = export_machine("Rose".to_string(), both(), "vp3".to_string());
        assert!(vp3.starts_with(b"%vsm%"), "{:?}", &vp3[..8.min(vp3.len())]);
        for format in ["exp", "jef", "pec"] {
            let file = export_machine("Rose".to_string(), both(), format.to_string());
            assert!(file.len() > 100, "{format}: {} bytes", file.len());
        }
        // (And the two threads of it, for a BERNINA to read beside an EXP.)
        assert!(export_machine("Rose".to_string(), both(), "inf".to_string()).len() > 20);
        // The same stitches, read back.
        let read = zigzag::formats::read::read_stitch_file(&dst, "dst").expect("the DST isn't one");
        let back: usize = read.blocks.iter().flat_map(|block| &block.runs).map(|run| run.len()).sum();
        // (And a few more: the thread is tied in and off at each end.)
        assert!(back >= stitches && back as f64 <= 1.2 * stitches as f64, "{back} read back of {stitches}");
        assert_eq!(read.blocks.len(), 2, "two threads, two color blocks");
        // A format there isn't, or nothing to sew: nothing.
        assert!(export_machine("Rose".to_string(), both(), "hus".to_string()).is_empty());
        assert!(export_machine("Rose".to_string(), Vec::new(), "dst".to_string()).is_empty());
    }

    #[test]
    fn what_the_thread_does_after_an_object_is_what_the_file_says() {
        // Two lines in one thread, the second 20 mm on from the first's end.
        let lines = |after: AfterSewn| {
            let first = ExportObject { after, ..object("One", pen(40, 30.0, |_| 1.0), plain(StitchKind::Running), NAVY) };
            let mut far = Vec::new();
            for i in 0..40 {
                for v in [50.0 + i as f32 * 0.75, 0.0, 1.0, 1.0] {
                    far.extend_from_slice(&v.to_le_bytes());
                }
            }
            vec![first, object("Two", far, plain(StitchKind::Running), NAVY)]
        };
        let read = |after: AfterSewn| {
            let dst = export_machine("Two".to_string(), lines(after), "dst".to_string());
            zigzag::formats::read::read_stitch_file(&dst, "dst").expect("the DST isn't one")
        };
        let sewn = |file: &zigzag::formats::read::StitchFile| -> usize { file.blocks.iter().flat_map(|b| &b.runs).map(|r| r.len()).sum() };
        // Cut: two runs of stitches, the thread cut before the second.
        let cut = read(AfterSewn::Trim);
        assert_eq!(cut.blocks.len(), 1);
        assert_eq!(cut.blocks[0].runs.len(), 2);
        assert_eq!(cut.blocks[0].trims.last(), Some(&true));
        // Carried there: two runs still, and no cut between them.
        let carried = read(AfterSewn::Jump);
        assert_eq!(carried.blocks[0].runs.len(), 2);
        assert_eq!(carried.blocks[0].trims.last(), Some(&false));
        // Sewn there: one run, with the stitches of the way between (20 mm
        // of it, 2.5 mm each).
        let run = read(AfterSewn::Run);
        assert_eq!((run.blocks.len(), run.blocks[0].runs.len()), (1, 1));
        assert!(sewn(&run) >= sewn(&carried) + 5 - 6 && sewn(&run) > sewn(&cut) - 8, "{} sewn there, {} cut", sewn(&run), sewn(&cut));
        assert_eq!(run_to_next(30.0, 0.0, 50.0, 0.0).len() / 8, 7);
        // Stopped: the same thread, in a color block of its own.
        // (A DST says where the machine stops, not for which thread.)
        let stopped = read(AfterSewn::Stop);
        assert_eq!(stopped.blocks.len(), 2);
        assert_eq!(stopped.blocks[0].runs.len() + stopped.blocks[1].runs.len(), 2);

        // And as an SVG it's kept, to read back: of each object.
        for after in [AfterSewn::Trim, AfterSewn::Jump, AfterSewn::Run, AfterSewn::Stop] {
            let svg = export_svg("Two".to_string(), 100.0, 100.0, lines(after));
            let opened = open_svg(svg).expect("what was written isn't read");
            assert_eq!(opened.objects[0].after, after);
            assert_eq!(opened.objects[1].after, AfterSewn::Trim);
        }
    }

    #[test]
    fn a_design_is_written_as_an_svg_zigzag_opens_and_sews_the_same() {
        use zigzag::params::Kind;
        let line = object("Line", pen(40, 30.0, |_| 1.0), plain(StitchKind::Running), NAVY);
        let column = object("Column", pen(40, 30.0, |_| 1.0), bare_satin(false), 0xC8102E);
        // A round fill at a slant, with a hole in it and its rows in waves.
        let round = pen_round(30.0, 0.0, 20.0, 0.0);
        let wavy = StitchSettings {
            angle: Some(30.0),
            spacing_mm: Some(0.4),
            guide: Some(fill_rows(round.clone(), false, 30.0, RowShape::Wave, None)),
            ..plain(StitchKind::Fill)
        };
        let mut fill = object("Leaf", round.clone(), wavy.clone(), 0x2E8B57);
        fill.holes = vec![places(&[(-3.0, 17.0), (3.0, 17.0), (3.0, 23.0), (-3.0, 23.0)])];
        fill.sewn = stitch_area(round, fill.holes.clone(), wavy, 0x2E8B57, false);
        // And a text, turned.
        let said = lettering("Hi");
        let text = ExportObject {
            sewn: stitch_text(said.clone(), plain(StitchKind::Fill), -20.0, -25.0, 30.0, false, NAVY),
            text: Some(said),
            x: -20.0,
            y: -25.0,
            turned: 30.0,
            ..object("Hi", Vec::new(), plain(StitchKind::Fill), NAVY)
        };
        let objects = vec![line.clone(), column.clone(), fill.clone(), text.clone()];
        let svg = export_svg("Rose".to_string(), 130.0, 180.0, objects.clone());
        assert!(svg.starts_with("<svg") && svg.contains("130mm") && svg.contains("180mm"), "{}", &svg[..200.min(svg.len())]);
        // What's in it is where it is on the hoop, for any program that
        // reads it: the line begins at the hoop's middle, the canvas's
        // (0, 0), with nothing to move it from there.
        let drawn_at = svg.find("<path").map(|at| &svg[svg[..at].rfind("<g ").unwrap_or(at)..(at + 160).min(svg.len())]).unwrap_or("");
        let moved_by: Vec<f64> = drawn_at
            .split("matrix(1 0 0 1 ")
            .nth(1)
            .and_then(|rest| rest.split(')').next())
            .map(|by| by.split(' ').filter_map(|v| v.parse().ok()).collect())
            .unwrap_or_default();
        assert!(moved_by.len() == 2 && moved_by.iter().all(|v: &f64| v.abs() < 0.001), "{drawn_at}");
        assert!(drawn_at.contains("d=\"M0 0 "), "{drawn_at}");

        // ZigZag opens it: the same hoop, the same objects in the same
        // order, each sewn the same way.
        let document = zigzag::document::Document::from_svg(&svg, "Rose", None).expect("ZigZag doesn't open it");
        assert_eq!(document.settings.hoop, (130.0, 180.0));
        let shapes = &document.shapes;
        let kinds: Vec<Option<Kind>> = shapes.iter().map(|shape| shape.params.kind).collect();
        assert_eq!(kinds, [Some(Kind::Run), Some(Kind::Satin), Some(Kind::Fill), Some(Kind::Fill)]);
        assert_eq!(shapes[1].color, [0xC8, 0x10, 0x2E]);
        assert_eq!(shapes[1].params.spacing, Some(0.4));
        assert_eq!(shapes[2].params.angle, Some(30.0));
        assert!(shapes[2].params.guide.as_ref().is_some_and(|line| line.len() == 5), "the fill's rows have no wave to follow");
        assert!(document.is_lettering(3));
        assert_eq!(document.lettering(3).map(|spec| spec.text), Some("Hi".to_string()));
        // (The hole is one still: an outline and one more inside it.)
        match &shapes[2].geometry {
            zigzag::svg::Geometry::Fill { rings, .. } => assert_eq!(rings.len(), 2),
            other => panic!("the fill is {other:?}"),
        }
        // Sewn there, each is about as many stitches as it is here, where
        // it is here. (ZigZag opens a design in the middle of its hoop:
        // all of it moved by as much, which it says.)
        // (Its own places are counted from the corner of the canvas: half
        // the hoop from ours, which are from its middle.)
        let moved = ((document.offset.x / UNITS) as f32 - 65.0, (document.offset.y / UNITS) as f32 - 90.0);
        for (index, object) in objects.iter().enumerate() {
            let planned = zigzag::design::plan("", &shapes[index..=index], &zigzag::design::PlanOptions::default());
            let there: Vec<(f32, f32)> = planned
                .blocks
                .iter()
                .flat_map(|block| &block.runs)
                .flat_map(|run| &run.pts)
                .map(|p| ((p.x / UNITS) as f32 + moved.0, (p.y / UNITS) as f32 + moved.1))
                .collect();
            let here = points(&object.sewn.points);
            assert!(
                (there.len() as f32 - here.len() as f32).abs() <= 0.12 * here.len() as f32 + 4.0,
                "{}: {} stitches there, {} here",
                object.name,
                there.len(),
                here.len()
            );
            let (at, size) = (boxed(&there), boxed(&here));
            assert!(
                (at.0.0 - size.0.0).abs() < 1.0 && (at.0.1 - size.0.1).abs() < 1.0 && (at.1.0 - size.1.0).abs() < 1.5 && (at.1.1 - size.1.1).abs() < 1.5,
                "{}: {at:?} there, {size:?} here",
                object.name
            );
        }
    }

    #[test]
    fn a_design_written_as_an_svg_is_read_back_as_it_was() {
        let line = object("Line", pen(40, 30.0, |_| 1.0), plain(StitchKind::Running), NAVY);
        let column = object("Column", pen(40, 30.0, |_| 1.0), bare_satin(false), 0xC8102E);
        let round = pen_round(30.0, 0.0, 20.0, 0.0);
        let wavy = StitchSettings {
            angle: Some(30.0),
            spacing_mm: Some(0.4),
            guide: Some(fill_rows(round.clone(), false, 30.0, RowShape::Wave, None)),
            ..plain(StitchKind::Fill)
        };
        let mut fill = object("Leaf", round, wavy, 0x2E8B57);
        fill.holes = vec![places(&[(-3.0, 17.0), (3.0, 17.0), (3.0, 23.0), (-3.0, 23.0)])];
        let said = lettering("Hi");
        let text = ExportObject { text: Some(said), x: -20.0, y: -25.0, ..object("Hi", Vec::new(), plain(StitchKind::Fill), NAVY) };
        let svg = export_svg("Rose".to_string(), 130.0, 180.0, vec![line, column, fill, text]);

        let opened = open_svg(svg).expect("what was written isn't read");
        assert_eq!(opened.hoop, Some(vec![130.0, 180.0]));
        let kinds: Vec<StitchKind> = opened.objects.iter().map(|o| o.settings.kind).collect();
        assert_eq!(kinds, [StitchKind::Running, StitchKind::Satin, StitchKind::Fill, StitchKind::Fill]);
        let names: Vec<&str> = opened.objects.iter().map(|o| o.name.as_str()).collect();
        assert_eq!(names, ["Line", "Column", "Leaf", "Hi"]);
        // Each where it was on the hoop, in its thread, sewn as it was.
        let (line, column, fill, text) = (&opened.objects[0], &opened.objects[1], &opened.objects[2], &opened.objects[3]);
        let drawn = points(&line.line);
        assert!(drawn[0].0.abs() < 0.05 && drawn[0].1.abs() < 0.05, "{:?}", drawn[0]);
        assert!((drawn[drawn.len() - 1].0 - 30.0).abs() < 0.05, "{:?}", drawn[drawn.len() - 1]);
        assert!(!line.closed && line.thread == NAVY);
        assert_eq!((column.thread, column.settings.width_mm, column.settings.spacing_mm), (0xC8102E, Some(4.0), Some(0.4)));
        assert!(fill.closed && fill.thread == 0x2E8B57);
        let (middle, size) = boxed(&points(&fill.line));
        assert!(middle.0.abs() < 0.1 && (middle.1 - 20.0).abs() < 0.1 && (size.0 - 30.0).abs() < 0.2, "{middle:?}, {size:?}");
        assert_eq!(fill.holes.len(), 1);
        assert!((round_of(&fill.holes[0]) - 36.0).abs() < 0.5);
        assert_eq!((fill.settings.angle, fill.settings.spacing_mm), (Some(30.0), Some(0.4)));
        let wave = fill.settings.guide.as_ref().map(|line| line_points(line)).expect("the fill's rows have no wave to follow");
        assert_eq!(wave.len(), 5);
        assert!(wave[2][0].0.abs() < 0.2 && (wave[2][0].1 - 20.0).abs() < 0.2, "the wave isn't across the fill: {:?}", wave[2]);
        // The text is a text still, where it was.
        let read = text.text.as_ref().expect("the text is its letters' shapes");
        assert_eq!((read.text.as_str(), read.font.as_str(), read.size_mm), ("Hi", "Oswald", 8.0));
        assert!((text.x + 20.0).abs() < 0.6 && (text.y + 25.0).abs() < 0.6, "({}, {})", text.x, text.y);
        // Sewn again as it's read, it's what it was.
        let again = stitch_area(
            fill.line.chunks_exact(8).flat_map(|at| [at, &1.0f32.to_le_bytes()[..], &1.0f32.to_le_bytes()[..]].concat()).collect(),
            fill.holes.clone(),
            fill.settings.clone(),
            fill.thread,
            true,
        );
        assert!(points(&again.points).len() > 300);
    }

    #[test]
    fn any_drawing_is_read_as_fills_and_lines_in_the_middle_of_the_hoop() {
        let svg = r##"<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="100mm" viewBox="0 0 100 100">
            <rect id="box" x="20" y="20" width="30" height="20" fill="#c8102e"/>
            <path id="stem" d="M10 70 L80 70" fill="none" stroke="#1d2f5f" stroke-width="0.5"/>
            <circle id="ring" cx="70" cy="30" r="8" fill="none" stroke="#2e8b57" stroke-width="1"/>
        </svg>"##;
        let opened = open_svg(svg.to_string()).expect("a drawing isn't read");
        // Nothing says what hoop it's for.
        assert_eq!(opened.hoop, None);
        let said: Vec<(&str, StitchKind, bool, u32)> =
            opened.objects.iter().map(|o| (o.name.as_str(), o.settings.kind, o.closed, o.thread)).collect();
        assert_eq!(
            said,
            [
                ("box", StitchKind::Fill, true, 0xC8102E),
                ("stem", StitchKind::Running, false, 0x1D2F5F),
                // (A line drawn a mm wide is a column that wide, to the engine.)
                ("ring", StitchKind::Satin, false, 0x2E8B57),
            ]
        );
        assert_eq!(opened.objects[2].settings.width_mm, Some(1.0));
        // The box is 30 by 20 mm; all of it together is in the middle.
        let (_, size) = boxed(&points(&opened.objects[0].line));
        assert!((size.0 - 30.0).abs() < 0.1 && (size.1 - 20.0).abs() < 0.1, "{size:?}");
        let all: Vec<(f32, f32)> = opened.objects.iter().flat_map(|o| points(&o.line)).collect();
        let (middle, _) = boxed(&all);
        assert!(middle.0.abs() < 0.5 && middle.1.abs() < 0.5, "{middle:?}");
        // (A ring's line comes back to where it began.)
        let ring = points(&opened.objects[2].line);
        assert!((ring[0].0 - ring[ring.len() - 1].0).abs() < 0.01 && (ring[0].1 - ring[ring.len() - 1].1).abs() < 0.01);
        // What isn't a drawing, or has nothing in it: nothing.
        assert!(open_svg("not a drawing".to_string()).is_none());
        assert!(open_svg(r#"<svg xmlns="http://www.w3.org/2000/svg" width="10mm" height="10mm"></svg>"#.to_string()).is_none());
    }

    #[test]
    fn a_closer_fill_has_more_stitches() {
        let count = |spacing: f64| {
            sewn(
                pen_round(30.0, 0.0, 0.0, 0.0),
                StitchSettings {
                    spacing_mm: Some(spacing),
                    ..plain(StitchKind::Fill)
                },
            )
            .0
            .len()
        };
        let (close, open) = (count(0.2), count(0.6));
        assert!(close > open * 2, "{close} at 0.2 mm, {open} at 0.6 mm");
    }

    #[test]
    fn a_tartan_is_sewn_in_two_threads() {
        let (_, pieces) = sewn(pen_round(30.0, 0.0, 0.0, 0.0), plain(StitchKind::Tartan));
        let mut threads: Vec<u32> = pieces.iter().map(|p| p.thread).collect();
        threads.sort();
        threads.dedup();
        assert_eq!(threads.len(), 2, "{threads:x?}");
        assert!(threads.contains(&NAVY));
        assert!(pieces.iter().skip(1).any(|p| p.stop), "the machine stops for the other thread");
    }

    #[test]
    fn an_applique_stops_twice() {
        let (_, pieces) = sewn(pen_round(30.0, 0.0, 0.0, 0.0), plain(StitchKind::Applique));
        assert_eq!(pieces.iter().filter(|p| p.stop).count(), 2, "{pieces:?}");
        assert!(pieces.iter().all(|p| p.thread == NAVY));
    }

    #[test]
    fn a_blanket_stitch_stands_off_the_line() {
        let (out, _) = sewn(
            pen(400, 60.0, |_| 0.0),
            StitchSettings {
                width_mm: Some(3.0),
                spacing_mm: Some(2.0),
                ..plain(StitchKind::Blanket)
            },
        );
        let prongs = spans(&out).iter().filter(|&&d| (d - 3.0).abs() < 0.2).count();
        assert!(prongs > 40, "{prongs} prongs in {} stitches", out.len());
    }

    #[test]
    fn manual_stitches_only_at_the_corners() {
        // Along, then down: a corner in the middle.
        let mut bent = Vec::new();
        for i in 0..200 {
            let t = i as f32 / 199.0;
            let (x, y) = if t < 0.5 { (t * 40.0, 0.0) } else { (20.0, (t - 0.5) * 40.0) };
            for v in [x, y, 1.0, 1.0] {
                bent.extend_from_slice(&v.to_le_bytes());
            }
        }
        let (out, _) = sewn(bent, plain(StitchKind::Manual));
        assert!((3..=8).contains(&out.len()), "{out:?}");
    }

    /// A path through `corners` (mm), as the pen tool places it.
    fn placed(corners: &[(f32, f32)]) -> Vec<u8> {
        let mut out = Vec::new();
        for &(x, y) in corners {
            for v in [x, y, 1.0, 1.0] {
                out.extend_from_slice(&v.to_le_bytes());
            }
        }
        out
    }

    #[test]
    fn a_path_placed_point_by_point_keeps_its_corners() {
        // Along, then down: a stitch lands right on the corner, which a
        // line drawn by hand has rounded off.
        let bent = placed(&[(0.0, 0.0), (20.0, 0.0), (20.0, 20.0)]);
        let nearest = |exact: bool| {
            points(&stitch_stroke(bent.clone(), plain(StitchKind::Running), NAVY, exact).points)
                .iter()
                .map(|p| (p.0 - 20.0).hypot(p.1))
                .fold(f32::MAX, f32::min)
        };
        assert!(nearest(true) < 0.01, "{} mm off the corner", nearest(true));
        assert!(nearest(false) > 0.05, "a hand's line is {} mm off it", nearest(false));
    }

    #[test]
    fn a_shape_placed_point_by_point_is_filled_to_its_corners() {
        // A square, back to where it began.
        let square = placed(&[(0.0, 0.0), (30.0, 0.0), (30.0, 30.0), (0.0, 30.0), (0.0, 0.0)]);
        let out = points(&stitch_stroke(square, plain(StitchKind::Fill), NAVY, true).points);
        assert!(out.len() > 500, "{} stitches", out.len());
        let near = |x: f32, y: f32| out.iter().map(|p| (p.0 - x).hypot(p.1 - y)).fold(f32::MAX, f32::min);
        for (x, y) in [(0.0, 0.0), (30.0, 0.0), (30.0, 30.0), (0.0, 30.0)] {
            assert!(near(x, y) < 0.6, "{} mm short of the corner at {x}, {y}", near(x, y));
        }
        // And no further out than the pull it's sewn wider for.
        assert!(out.iter().all(|p| p.0 > -0.6 && p.0 < 30.6 && p.1 > -0.6 && p.1 < 30.6));
    }
    #[test]
    fn the_charts_of_threads_are_the_makers_own() {
        let charts = thread_charts();
        let names: Vec<&str> = charts.iter().map(|c| c.name.as_str()).collect();
        assert_eq!(
            names,
            ["Madeira Polyneon", "Sulky Rayon", "Brother", "Isacord Polyester", "Robison-Anton Rayon", "Janome"]
        );
        // Madeira's, by number; the others by name and number.
        let madeira = &charts[0].threads;
        assert_eq!(madeira.len(), 425);
        assert_eq!(madeira[0], ChartThread { code: "1500".into(), name: String::new(), color: 0x2E2A2F });
        let red = charts[2].threads.iter().find(|t| t.name == "Red").expect("no red");
        assert_eq!((red.code.as_str(), red.color), ("800", 0xED171F));
        assert!(charts[5].threads.iter().any(|t| t.name == "Black" && t.code == "002"));
        // Sulky's and Robison-Anton's by name and number; Isacord's by its
        // four digits.
        assert!(charts[1].threads.iter().any(|t| t.name == "Xmas Red" && t.code == "1147"));
        assert!(charts[3].threads.iter().any(|t| t.code == "0020" && t.color == 0));
        assert!(charts[4].threads.iter().any(|t| t.name == "Begonia" && t.code == "2228"));
        // No thread twice, and none without a number or a name.
        for chart in &charts {
            for (i, thread) in chart.threads.iter().enumerate() {
                assert!(!thread.code.is_empty() || !thread.name.is_empty(), "{}", chart.name);
                assert!(!chart.threads[..i].contains(thread), "{} has {:?} twice", chart.name, thread);
            }
        }
    }

    /// Points as they cross the bridge, and the anchors that come back.
    fn fitted(points: &[(f32, f32)], closed: bool, drawn: bool) -> Vec<[f32; 6]> {
        let mut bytes = Vec::new();
        for &(x, y) in points {
            bytes.extend_from_slice(&x.to_le_bytes());
            bytes.extend_from_slice(&y.to_le_bytes());
        }
        fit_path(bytes, closed, drawn)
            .chunks_exact(24)
            .map(|anchor| std::array::from_fn(|i| f32::from_le_bytes(anchor[4 * i..4 * i + 4].try_into().unwrap())))
            .collect()
    }

    #[test]
    fn a_square_is_fitted_by_its_four_corners() {
        let square = [(-20.0, -20.0), (20.0, -20.0), (20.0, 20.0), (-20.0, 20.0), (-20.0, -20.0)];
        let anchors = fitted(&square, true, false);
        assert_eq!(anchors.len(), 4);
        for anchor in &anchors {
            // A corner: no handles, and where a corner of the square is.
            assert_eq!((anchor[0], anchor[1]), (anchor[2], anchor[3]));
            assert_eq!((anchor[0], anchor[1]), (anchor[4], anchor[5]));
            assert!((anchor[0].abs() - 20.0).abs() < 0.01 && (anchor[1].abs() - 20.0).abs() < 0.01);
        }
    }

    #[test]
    fn a_circle_is_fitted_by_a_few_points_with_handles() {
        let round: Vec<(f32, f32)> = (0..96)
            .map(|i| {
                let turn = i as f32 / 96.0 * std::f32::consts::TAU;
                (20.0 * turn.cos(), 20.0 * turn.sin())
            })
            .collect();
        let anchors = fitted(&round, true, false);
        assert!((3..=12).contains(&anchors.len()), "{} points", anchors.len());
        for anchor in &anchors {
            assert!((anchor[0].hypot(anchor[1]) - 20.0).abs() < 0.3);
            assert!((anchor[4] - anchor[0]).hypot(anchor[5] - anchor[1]) > 1.0, "no handle out");
        }
    }

    #[test]
    fn a_line_drawn_by_hand_is_fitted_by_far_fewer_points_than_it_has() {
        let wave: Vec<(f32, f32)> = (0..200)
            .map(|i| {
                let x = i as f32 * 0.4;
                (x - 40.0, 8.0 * (x / 12.0).sin() + 0.05 * ((i * 7) % 3) as f32)
            })
            .collect();
        let anchors = fitted(&wave, false, true);
        assert!((2..=24).contains(&anchors.len()), "{} points", anchors.len());
        // It starts and ends where the line does.
        let (first, last) = (anchors[0], anchors[anchors.len() - 1]);
        assert!((first[0] + 40.0).abs() < 0.5 && (last[0] - 39.6).abs() < 0.5);
        // Less than a line fits nothing.
        assert!(fitted(&[(0.0, 0.0)], false, true).is_empty());
    }

    /// A path's points as they come back across the bridge.
    fn path_points(bytes: Vec<u8>) -> Vec<[f32; 6]> {
        bytes
            .chunks_exact(24)
            .map(|point| std::array::from_fn(|i| f32::from_le_bytes(point[4 * i..4 * i + 4].try_into().unwrap())))
            .collect()
    }

    fn through(places: &[(f32, f32, bool)]) -> Vec<u8> {
        let mut bytes = Vec::new();
        for &(x, y, corner) in places {
            for number in [x, y, if corner { 1.0 } else { 0.0 }] {
                bytes.extend_from_slice(&number.to_le_bytes());
            }
        }
        bytes
    }

    fn has_handles(point: &[f32; 6]) -> bool {
        (point[2], point[3]) != (point[0], point[1]) || (point[4], point[5]) != (point[0], point[1])
    }

    #[test]
    fn the_curvature_tools_curve_goes_smoothly_through_its_points() {
        // Two points are a line; a third makes it a curve through all three.
        let line = path_points(curvature_path(through(&[(0.0, 0.0, false), (20.0, 0.0, false)]), false));
        assert_eq!(line.len(), 2);
        assert!(line.iter().all(|p| !has_handles(p)));
        let places = [(0.0, 0.0, false), (20.0, 10.0, false), (40.0, 0.0, false)];
        let curve = path_points(curvature_path(through(&places), false));
        assert_eq!(curve.len(), 3);
        for (point, place) in curve.iter().zip(places) {
            assert_eq!((point[0], point[1]), (place.0, place.1), "it goes through the points placed");
        }
        assert!(has_handles(&curve[1]));
        // The middle one's handles are in line: level, by the symmetry.
        assert!((curve[1][3] - 10.0).abs() < 1e-3 && (curve[1][5] - 10.0).abs() < 1e-3);
        // A corner has none.
        let cornered = path_points(curvature_path(through(&[(0.0, 0.0, false), (20.0, 10.0, true), (40.0, 0.0, false)]), false));
        assert!(!has_handles(&cornered[1]));
        // Closed, every point curves.
        let round = path_points(curvature_path(through(&[(0.0, 0.0, false), (20.0, 10.0, false), (40.0, 0.0, false), (20.0, -10.0, false)]), true));
        assert!(round.iter().all(has_handles));
    }

    #[test]
    fn the_curvature_tool_goes_on_with_turns_moves_and_adds_to_a_path() {
        let curve = curvature_path(through(&[(0.0, 0.0, false), (20.0, 10.0, false), (40.0, 0.0, false)]), false);
        // Gone on with: a point more, the ones before where they were.
        let longer = path_points(curvature_extend(curve.clone(), 60.0, 10.0, true));
        assert_eq!(longer.len(), 4);
        assert_eq!((longer[3][0], longer[3][1]), (60.0, 10.0));
        assert_eq!((longer[1][0], longer[1][1]), (20.0, 10.0));
        assert!(has_handles(&longer[2]), "the end it had curves into the new stretch");
        // Turned to a corner, and back.
        let turned = curvature_turn(curve.clone(), false, 1);
        assert!(!has_handles(&path_points(turned.clone())[1]));
        assert!(has_handles(&path_points(curvature_turn(turned, false, 1))[1]));
        // Moved: it's where it's put, the others where they were.
        let moved = path_points(curvature_move(curve.clone(), false, 1, 20.0, 20.0));
        assert_eq!((moved[1][0], moved[1][1]), (20.0, 20.0));
        assert_eq!((moved[0][0], moved[0][1], moved[2][0], moved[2][1]), (0.0, 0.0, 40.0, 0.0));
        // A point more on a stretch: between its ends.
        let more = path_points(curvature_insert(curve, false, 0, 0.5));
        assert_eq!(more.len(), 4);
        assert!(more[1][0] > 2.0 && more[1][0] < 18.0);
        // On a straight stretch, half way is half way.
        let line = curvature_path(through(&[(0.0, 0.0, false), (20.0, 0.0, false)]), false);
        let halved = path_points(curvature_insert(line, false, 0, 0.5));
        assert!((halved[1][0] - 10.0).abs() < 1e-3 && halved[1][1].abs() < 1e-3);
    }

    fn places(pairs: &[(f32, f32)]) -> Vec<u8> {
        let mut bytes = Vec::new();
        for &(x, y) in pairs {
            bytes.extend_from_slice(&x.to_le_bytes());
            bytes.extend_from_slice(&y.to_le_bytes());
        }
        bytes
    }

    /// The area an outline from the bridge goes round, mm².
    fn area(outline: &[u8]) -> f32 {
        let ring = points(outline);
        let mut sum = 0.0;
        for (i, a) in ring.iter().enumerate() {
            let b = ring[(i + 1) % ring.len()];
            sum += a.0 * b.1 - b.0 * a.1;
        }
        sum.abs() / 2.0
    }

    #[test]
    fn a_line_painted_with_the_brush_is_a_smooth_path() {
        let wobbly: Vec<(f32, f32)> = (0..160)
            .map(|i| (i as f32 * 0.25 - 20.0, 0.12 * ((i * 5) % 4) as f32))
            .collect();
        // The more smoothing, the fewer points; its ends where it was painted.
        let fine = path_points(brush_path(places(&wobbly), 0.1, 0, false));
        let smooth = path_points(brush_path(places(&wobbly), 0.8, 4, false));
        assert!(smooth.len() >= 2 && smooth.len() < fine.len(), "{} and {}", smooth.len(), fine.len());
        assert!((smooth[0][0] + 20.0).abs() < 0.5 && (smooth[smooth.len() - 1][0] - 19.75).abs() < 0.5);
        assert!(path_points(brush_path(places(&[(0.0, 0.0)]), 0.5, 2, false)).is_empty());
    }

    #[test]
    fn the_blob_brush_paints_what_its_round_tip_covers() {
        // A dab is a disc as wide as the brush.
        let dab = blob_outline(places(&[(0.0, 0.0)]), 4.0, 0.3, 2);
        assert!((area(&dab) - std::f32::consts::PI * 4.0).abs() < 0.6, "{}", area(&dab));
        // A line 20 mm long: that much of the brush's width, and round ends.
        let line: Vec<(f32, f32)> = (0..=40).map(|i| (i as f32 * 0.5, 0.0)).collect();
        let painted = blob_outline(places(&line), 4.0, 0.3, 2);
        let whole = 20.0 * 4.0 + std::f32::consts::PI * 4.0;
        assert!((area(&painted) - whole).abs() < 2.0, "{}", area(&painted));
        // Paint over it joins it; paint apart from it doesn't.
        let across: Vec<(f32, f32)> = (0..=40).map(|i| (10.0, i as f32 * 0.5 - 10.0)).collect();
        let crossed = joined_outline(painted.clone(), blob_outline(places(&across), 4.0, 0.3, 2));
        assert!(area(&crossed) > area(&painted) * 1.5 && area(&crossed) < area(&painted) * 2.0);
        let apart: Vec<(f32, f32)> = (0..=40).map(|i| (i as f32 * 0.5, 30.0)).collect();
        assert!(joined_outline(painted, blob_outline(places(&apart), 4.0, 0.3, 2)).is_empty());
    }

    /// A ladder as it crosses the bridge: pairs of (x, y, corner).
    fn rungs(pairs: &[[(f32, f32, bool); 2]]) -> Vec<u8> {
        let mut bytes = Vec::new();
        for pair in pairs {
            for &(x, y, corner) in pair {
                for number in [x, y, if corner { 1.0 } else { 0.0 }] {
                    bytes.extend_from_slice(&number.to_le_bytes());
                }
            }
        }
        bytes
    }

    #[test]
    fn a_column_drawn_as_a_ladder_is_sewn_from_edge_to_edge() {
        // Straight, 30 mm long and 4 mm wide: its stitches go across, from
        // one edge to the other, none longer than the column is wide.
        let straight = [[(0.0, 0.0, true), (0.0, 4.0, true)], [(30.0, 0.0, true), (30.0, 4.0, true)]];
        let sewn = stitch_column(rungs(&straight), plain(StitchKind::Satin), 0);
        let needle = points(&sewn.points);
        assert!(needle.len() > 60, "{} stitches", needle.len());
        for place in &needle {
            assert!(place.0 > -0.6 && place.0 < 30.6 && place.1 > -0.6 && place.1 < 4.6, "{place:?}");
        }
        let across = needle.windows(2).filter(|w| (w[0].1 - w[1].1).abs() > 3.0).count();
        assert!(across * 2 > needle.len(), "{across} of {} go across", needle.len());

        // Wider at one end than the other: the stitches are as long as the
        // column is wide where they are.
        let wedge = [[(0.0, 0.0, true), (0.0, 2.0, true)], [(30.0, -2.0, true), (30.0, 6.0, true)]];
        let sewn = stitch_column(rungs(&wedge), plain(StitchKind::Satin), 0);
        let needle = points(&sewn.points);
        let long = |from: f32, to: f32| {
            needle
                .windows(2)
                .filter(|w| w[0].0 >= from && w[0].0 <= to)
                .map(|w| (w[0].0 - w[1].0).hypot(w[0].1 - w[1].1))
                .fold(0.0_f32, f32::max)
        };
        assert!(long(2.0, 8.0) < 4.5 && long(22.0, 28.0) > 5.5, "{} and {}", long(2.0, 8.0), long(22.0, 28.0));

        // A pair in the middle that leans: the stitch there leans with it.
        let leaning = [
            [(0.0, 0.0, true), (0.0, 4.0, true)],
            [(12.0, 0.0, true), (18.0, 4.0, true)],
            [(30.0, 0.0, true), (30.0, 4.0, true)],
        ];
        let sewn = stitch_column(rungs(&leaning), plain(StitchKind::Satin), 0);
        let needle = points(&sewn.points);
        let lean = |from: f32, to: f32| {
            needle
                .windows(2)
                .filter(|w| (w[0].1 - w[1].1).abs() > 3.0)
                .filter(|w| ((w[0].0 + w[1].0) / 2.0 >= from) && ((w[0].0 + w[1].0) / 2.0 <= to))
                .map(|w| (w[0].0 - w[1].0).abs())
                .fold(0.0_f32, f32::max)
        };
        assert!(lean(13.0, 17.0) > 4.0, "the stitches in the middle lean {} mm", lean(13.0, 17.0));
        // (Where it starts, they go straight across still.)
        assert!(lean(0.0, 1.5) < 1.5, "the ones at its start lean {} mm", lean(0.0, 1.5));

        // Less than a column is nothing.
        assert!(stitch_column(rungs(&straight[..1]), plain(StitchKind::Satin), 0).points.is_empty());
        let flat = [[(0.0, 0.0, true), (0.0, 0.0, true)], [(30.0, 0.0, true), (30.0, 0.0, true)]];
        assert!(stitch_column(rungs(&flat), plain(StitchKind::Satin), 0).points.is_empty());
    }

}
