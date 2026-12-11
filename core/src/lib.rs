//! What Broidy asks of its engine: a pen stroke in, needle points out.
//!
//! Points cross the bridge as bytes (little-endian `f32`s), not as lists of
//! records: a stroke is re-stitched on every frame while the pen is down, and
//! bytes are copied across in one piece.

mod border;
mod catalog;
mod curve;
mod erase;
mod export;
mod issues;
mod kept;
mod mcp;
mod open;
mod photo;
mod reference;
mod rows;
mod sashiko;
mod text;
mod weave;

pub use border::{border_lines, border_lines_round, border_thread};
pub use catalog::{
    CatalogGroupRead, CatalogShapeRead, ReadyShapeRead, ReadyShapesRead, ShapeCatalogRead, catalog_title, ready_shapes,
    shape_catalog, shapes_in_file,
};
pub use erase::{AreaErased, AreaPiece, LineErased, erase_area, erase_line};
pub use export::{AfterSewn, ExportObject, export_machine, export_svg, run_to_next};
pub use issues::{DesignIssue, IssueKind, IssueLevel, design_issues};
pub use kept::{KeptDesign, KeptObject, KeptPiece, KeptPoint, KeptRung, KeptThread, design_kept, design_of_kept};
pub use mcp::{
    McpAgent, McpCall, McpChange, McpDesigns, McpListed, McpObject, McpPart, McpRead, McpReply, McpServer, McpStep, McpTool, mcp_agents,
    mcp_tools,
};
pub use open::{OpenedDesign, OpenedObject, open_svg};
pub use photo::{PhotoPicture, photo_picture, photo_picture_kept, stitch_photo};
pub use reference::{KeptReference, lay_reference};
pub use rows::RowShape;
pub use sashiko::{SashikoPattern, sashiko_preview};
pub use text::{TextAlign, TextKern, TextOutline, TextSettings, stitch_text, text_font, text_fonts, text_outline, use_text_fonts};
pub use weave::{PreviewFabric, preview_fabric_repeat, preview_fabric_tile, preview_fabrics};

use broidy_engine::geom::{Anchor, Area, FLATTEN_TOLERANCE, FillRule, Fit, Path, Point, Rect, Subpath, polyline, pt};
use broidy_engine::model::{
    AppliqueStitch, BlanketStitch, BorderStitch, Color, ContourStitch, CrossStitch, Design, FillStitch, FillUnderlay,
    MeanderStitch, MotifStitch, Object, RippleStitch, RunStitch, SashikoStitch, SatinColumn, SatinStitch, SatinStyle,
    SatinUnderlay, Stitch, Stripe, TartanStitch,
};
use broidy_engine::plan;
use curve::{knots_in, knots_out, number, path_in, path_out, places_in, places_out, put};

uniffi::setup_scaffolding!();

/// The pen's path is resampled this far apart before it's smoothed, mm.
const RESAMPLE: f64 = 0.5;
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
/// How far past the column's sides a rung reaches, mm.
const RUNG_PAST: f64 = 0.1;
/// A stroke that ends this near where it began is the outline of an area
/// as it is, mm: its last point isn't a corner of its own.
const CLOSES: f64 = 0.5;
/// How far a manual stitch may cut a corner of the pen's path, mm.
const MANUAL_TOLERANCE: f64 = 0.15;
/// The shortest the steps of a line can be for it to be stitches as it
/// is, each sewn where it is, and not a line drawn (whose points are
/// closer than a stitch is long), mm.
const MANUAL_LEAST: f64 = 0.9;
/// How near a drawing made into a motif its lines keep to it, mm.
const MOTIF_TOLERANCE: f64 = 0.1;
/// How near an outline given back across the bridge keeps to the shape
/// it goes round, mm.
const OUTLINE_KEPT: f64 = 0.03;

/// How a stroke is sewn: the engine's kinds of stitch. Some sew along the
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

impl MotifLayout {
    fn engines(self) -> broidy_engine::model::MotifLayout {
        use broidy_engine::model::MotifLayout as Engines;
        match self {
            MotifLayout::Grid => Engines::Grid,
            MotifLayout::Brick => Engines::Brick,
            MotifLayout::BrickColumn => Engines::BrickColumn,
            MotifLayout::Hex => Engines::Hex,
            MotifLayout::HexColumn => Engines::HexColumn,
        }
    }

    fn of(layout: broidy_engine::model::MotifLayout) -> MotifLayout {
        use broidy_engine::model::MotifLayout as Engines;
        match layout {
            Engines::Grid => MotifLayout::Grid,
            Engines::Brick => MotifLayout::Brick,
            Engines::BrickColumn => MotifLayout::BrickColumn,
            Engines::Hex => MotifLayout::Hex,
            Engines::HexColumn => MotifLayout::HexColumn,
        }
    }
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
    /// What's sewn under it, as bits: a satin's center walk 1, contour 2,
    /// zigzag 4; a fill's edge walk 1, rows 2; an appliqué's cover 1. None
    /// of them: 0.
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
    /// A photo sewn as Reef: one line of running stitch wandering over
    /// the picture, its loops close where it's dark (`spacing_mm` is then
    /// how far apart they are where it's darkest, 0.6 to 3). Left out, as
    /// Flash: in rows, `spacing_mm` apart (0.8 to 4) at `angle`.
    #[uniffi(default = None)]
    pub reef: Option<bool>,
    /// A Reef photo's line in long winding passages, a maze: left out, in
    /// short twigs branching every way, as coral.
    #[uniffi(default = None)]
    pub maze: Option<bool>,
    /// How much a Reef photo's features stand out of their shading, 0 (as
    /// the picture) to 2: 1, left out.
    #[uniffi(default = None)]
    pub detail: Option<f64>,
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

/// A thread as it crosses the bridge (0xRRGGBB), as the engine's.
pub(crate) fn color_of(thread: u32) -> Color {
    Color::rgb((thread >> 16) as u8, (thread >> 8) as u8, thread as u8)
}

/// And back.
pub(crate) fn thread_of(color: Color) -> u32 {
    (color.r as u32) << 16 | (color.g as u32) << 8 | color.b as u32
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
    sewn_of(stitch(&read_samples(&samples), &settings, color_of(thread), exact, &[]))
}

/// [`stitch_stroke`], of an area with holes in it (each the line round
/// one, `f32` pairs, mm): what an eraser leaves of a fill.
#[uniffi::export]
pub fn stitch_area(samples: Vec<u8>, holes: Vec<Vec<u8>>, settings: StitchSettings, thread: u32, exact: bool) -> Sewn {
    sewn_of(stitch(&read_samples(&samples), &settings, color_of(thread), exact, &holes_in(&holes)))
}

/// The lines round the holes of an area, as they cross the bridge.
pub(crate) fn holes_in(holes: &[Vec<u8>]) -> Vec<Vec<Point>> {
    holes.iter().map(|hole| places_in(hole)).filter(|hole| hole.len() >= 3).collect()
}

/// Pieces of thread as they cross the bridge.
pub(crate) fn sewn_of(pieces: Vec<Piece>) -> Sewn {
    let mut sewn = Sewn {
        points: Vec::new(),
        pieces: Vec::new(),
    };
    for piece in pieces {
        for &at in &piece.pts {
            put(&mut sewn.points, at);
        }
        sewn.pieces.push(SewnPiece {
            points: piece.pts.len() as u32,
            thread: thread_of(piece.thread),
            stop: piece.stop,
        });
    }
    sewn
}

/// How far past the edges of a column a rung goes, of its own length: it
/// crosses both for certain.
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
    sewn_of(column(&ladder_pairs(&pairs), &settings, color_of(thread)).map(planned).unwrap_or_default())
}

/// A column's pairs of points as they cross the bridge (`f32`s, six a
/// pair: x, y and whether it's a corner, of the point on one edge and
/// then of the one on the other).
pub(crate) fn ladder_pairs(pairs: &[u8]) -> Vec<[Anchor; 2]> {
    pairs
        .chunks_exact(24)
        .map(|pair| {
            let side = |at: usize| Anchor {
                at: pt(number(&pair[at..]), number(&pair[at + 4..])),
                corner: number(&pair[at + 8..]) != 0.0,
            };
            [side(0), side(12)]
        })
        .collect()
}

/// A column drawn as a ladder, as the engine sews one: its two edges,
/// each a line through its side of the pairs, and a rung across at each
/// pair between the first and the last (those are its ends). None, where
/// it isn't a column.
pub(crate) fn ladder(pairs: &[[Anchor; 2]]) -> Option<Path> {
    if pairs.len() < 2 {
        return None;
    }
    let edge = |k: usize| -> Option<Subpath> {
        let side: Vec<Anchor> = pairs.iter().map(|pair| pair[k]).collect();
        let long: f64 = side.windows(2).map(|w| w[0].at.distance(w[1].at)).sum();
        if long < 0.1 { None } else { Subpath::through(&side, false) }
    };
    if !pairs.iter().any(|pair| pair[0].at.distance(pair[1].at) > 0.1) {
        return None;
    }
    let mut path = Path { subpaths: vec![edge(0)?, edge(1)?] };
    for pair in &pairs[1..pairs.len() - 1] {
        let (a, b) = (pair[0].at, pair[1].at);
        if a.distance(b) > 1e-7 {
            let over = (b - a) * RUNG_OVER;
            path.subpaths.extend(Path::line(a - over, b + over).subpaths);
        }
    }
    Some(path)
}

/// A column drawn as a ladder, to sew: a satin between its edges.
pub(crate) fn column(pairs: &[[Anchor; 2]], s: &StitchSettings, thread: Color) -> Option<Object> {
    let satin = SatinStitch {
        column: SatinColumn::Rails,
        ..satin_of(s, SATIN_MM)
    };
    Some(Object::new(ladder(pairs)?, Stitch::Satin(satin), thread))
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

/// The charts of threads there are to choose from: the engine's (which
/// names a design's threads by them). The six there were first, as they
/// were listed; then every other line the engine has, by its maker's
/// name, in the engine's order.
#[uniffi::export]
pub fn thread_charts() -> Vec<ThreadChart> {
    use broidy_engine::threads::Chart;
    let first = [
        (Chart::Madeira, "Madeira Polyneon"),
        (Chart::Sulky, "Sulky Rayon"),
        (Chart::Brother, "Brother"),
        (Chart::Isacord, "Isacord Polyester"),
        (Chart::RobisonAnton, "Robison-Anton Rayon"),
        (Chart::Janome, "Janome"),
    ];
    let more = (Chart::ALL.into_iter())
        .filter(|chart| !first.iter().any(|(listed, _)| listed == chart))
        .map(|chart| (chart, chart.name()));
    (first.into_iter().chain(more))
    .map(|(chart, name)| {
        let mut threads: Vec<ChartThread> = Vec::new();
        for thread in chart.threads() {
            let thread = ChartThread {
                code: thread.number.unwrap_or("").to_string(),
                name: thread.name.to_string(),
                color: thread_of(thread.color),
            };
            // (A thread comes once.)
            if !threads.contains(&thread) {
                threads.push(thread);
            }
        }
        ThreadChart { name: name.to_string(), threads }
    })
    .collect()
}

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
    let line = places_in(&points);
    let fit = if drawn { Fit::DRAWN } else { Fit::OUTLINE };
    fit.line(&line, closed).map(|path| path_out(&path)).unwrap_or_default()
}

/// A line with its tremor taken out, `passes` times over: each point
/// drawn towards the middle of its neighbours, but for a point where the
/// line turns sharply, and the ends of a line that isn't `closed`.
fn steadied(line: &[Point], passes: u32, closed: bool) -> Vec<Point> {
    let n = line.len();
    let mut line = line.to_vec();
    if n < 3 {
        return line;
    }
    // (A turn this sharp is one that was meant.)
    let sharp = |a: Point, b: Point, c: Point| (b - a).normalized().dot((c - b).normalized()) < 0.5;
    for _ in 0..passes.min(16) {
        let before = line.clone();
        for i in 0..n {
            if !closed && (i == 0 || i + 1 == n) {
                continue;
            }
            let (a, b, c) = (before[(i + n - 1) % n], before[i], before[(i + 1) % n]);
            if !sharp(a, b, c) {
                line[i] = (a + b * 2.0 + c) * 0.25;
            }
        }
    }
    line
}

/// A line painted by hand with the brush as a path's points: its tremor
/// taken out (more of it with more `tolerance`, mm, and more `passes`),
/// its sharp turns kept; `closed`, its end joins its start. Out as a
/// path's points ([`fit_path`]); nothing, of less than a line.
#[uniffi::export]
pub fn brush_path(points: Vec<u8>, tolerance: f32, passes: u32, closed: bool) -> Vec<u8> {
    brushed(&places_in(&points), tolerance, passes, closed)
        .map(|path| path_out(&path))
        .unwrap_or_default()
}

fn brushed(line: &[Point], tolerance: f32, passes: u32, closed: bool) -> Option<Subpath> {
    let fit = Fit {
        tolerance: (tolerance as f64).clamp(0.01, 10.0),
        corner: Some(60.0),
    };
    fit.line(&steadied(line, passes, closed), closed)
}

/// The outline of what a round brush `size` mm across covers, painted
/// along a line by hand (smoothed first, as [`brush_path`] smooths one): a
/// dab, of a line of one point. Out as `f32` pairs (x mm, y mm), round the
/// outside once; what the paint goes round and leaves bare isn't kept.
#[uniffi::export]
pub fn blob_outline(points: Vec<u8>, size: f32, tolerance: f32, passes: u32) -> Vec<u8> {
    let painted: Vec<Point> = places_in(&points).into_iter().filter(|at| at.is_finite()).collect();
    let size = (size as f64).max(0.1);
    let mut line = painted.clone();
    if painted.len() >= 3
        && let Some(path) = brushed(&painted, tolerance, passes, false)
    {
        let smooth = curve::flat(&path);
        if smooth.len() >= 2 {
            line = smooth;
        }
    }
    polyline::dedupe(&mut line, 1e-6);
    let covered = match line.as_slice() {
        [] => return Vec::new(),
        [dab] => Area::from_path(&Path::circle(*dab, size / 2.0), FillRule::NonZero, OUTLINE_KEPT / 3.0),
        _ => Area::stroke(&[(line, false)], size),
    };
    outline_out(&covered)
}

/// Two outlines ([`blob_outline`]'s kind) as one, where they overlap: round
/// the outside of both together. Nothing, where they're apart.
#[uniffi::export]
pub fn joined_outline(one: Vec<u8>, other: Vec<u8>) -> Vec<u8> {
    let area = |ring: &[u8]| Area::from_rings(&[places_in(ring)], FillRule::NonZero);
    let both = area(&one).union(&area(&other));
    if both.polygons.len() != 1 {
        return Vec::new();
    }
    outline_out(&both)
}

/// The outside of the largest part of a shape, as places cross the bridge,
/// thinned to the points it needs.
fn outline_out(area: &Area) -> Vec<u8> {
    let Some(part) = area.polygons.iter().max_by(|a, b| a.area().total_cmp(&b.area())) else {
        return Vec::new();
    };
    let mut ring = polyline::simplify(&polyline::closed(&part.outer), OUTLINE_KEPT);
    ring.pop();
    places_out(if ring.len() >= 3 { &ring } else { &part.outer })
}

/// A path with the stretch after its point `after` bent, so that the
/// place `along` it (0 to 1) moves by (`dx`, `dy`) mm: the handles at its
/// two ends are what move. (A straight stretch dragged becomes a curve.)
#[uniffi::export]
pub fn path_bend(path: Vec<u8>, closed: bool, after: u32, along: f32, dx: f32, dy: f32) -> Vec<u8> {
    let knots = knots_in(&path);
    let last = if closed { knots.len() } else { knots.len().saturating_sub(1) };
    if (after as usize) >= last {
        return knots_out(&knots);
    }
    knots_out(&curve::bent(knots, closed, after as usize, along as f64, pt(dx as f64, dy as f64)))
}

/// The curvature tool's curve through `points` (`f32`s, three a point: x
/// mm, y mm, and whether it's a corner, anything but 0): smoothly through
/// each that isn't one; back to the first, `closed`. Out as a path's
/// points ([`fit_path`]).
#[uniffi::export]
pub fn curvature_path(points: Vec<u8>, closed: bool) -> Vec<u8> {
    let through: Vec<(Point, bool)> = points
        .chunks_exact(12)
        .map(|point| (pt(number(&point[0..]), number(&point[4..])), number(&point[8..]) != 0.0))
        .collect();
    knots_out(&curve::through(&through, closed))
}

/// An open path gone on with by the curvature tool, from its end to a new
/// end at (x, y) mm. The end it had curves smoothly through its neighbours
/// (`smooth`: it's one the tool placed), or keeps the curve it came in by.
#[uniffi::export]
pub fn curvature_extend(path: Vec<u8>, x: f32, y: f32, smooth: bool) -> Vec<u8> {
    knots_out(&curve::extended(knots_in(&path), pt(x as f64, y as f64), smooth))
}

/// A path with its point at `index` moved to (x, y) mm as the curvature
/// tool drags one: only the two stretches at it change.
#[uniffi::export]
pub fn curvature_move(path: Vec<u8>, closed: bool, index: u32, x: f32, y: f32) -> Vec<u8> {
    knots_out(&curve::moved(knots_in(&path), closed, index as usize, pt(x as f64, y as f64)))
}

/// A path with a smooth point more, on the stretch after its point at
/// `after`: `along` of the way to the next if that's straight, otherwise
/// where the curve is at `along`. The path keeps its shape.
#[uniffi::export]
pub fn curvature_insert(path: Vec<u8>, closed: bool, after: u32, along: f32) -> Vec<u8> {
    knots_out(&curve::inserted(knots_in(&path), closed, after as usize, along as f64))
}

/// A path with its point at `index` turned between a smooth point and a
/// corner, as the curvature tool has them.
#[uniffi::export]
pub fn curvature_turn(path: Vec<u8>, closed: bool, index: u32) -> Vec<u8> {
    knots_out(&curve::turned(knots_in(&path), closed, index as usize))
}

/// A point of the pen's path, mm, how hard the pen pressed, and how many
/// times the settings' width a satin is there.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Sample {
    pub p: Point,
    pressure: f64,
    width: f64,
}

pub(crate) fn read_samples(bytes: &[u8]) -> Vec<Sample> {
    bytes
        .chunks_exact(16)
        .map(|c| Sample {
            p: pt(number(&c[0..]), number(&c[4..])),
            pressure: number(&c[8..]),
            width: number(&c[12..]),
        })
        .filter(|s| s.p.is_finite() && s.pressure.is_finite() && s.width.is_finite())
        .collect()
}

/// A piece of thread.
pub(crate) struct Piece {
    pub pts: Vec<Point>,
    pub thread: Color,
    pub stop: bool,
}

fn stitch(pen: &[Sample], s: &StitchSettings, thread: Color, exact: bool, holes: &[Vec<Point>]) -> Vec<Piece> {
    drawn(pen, s, exact, holes, thread).map(planned).unwrap_or_default()
}

/// The pen's path as the line that's sewn: as placed, or as a hand's line
/// is smoothed. Nothing, of less than a line.
fn line_of(pen: &[Sample], exact: bool) -> Option<Vec<Sample>> {
    let line = if exact { as_placed(pen) } else { smoothed(pen) };
    (line.len() >= 2).then_some(line)
}

/// A stroke as the object the engine sews: what it is (an area, with its
/// holes, or lines) and how it's sewn. Nothing, of less than a line (or,
/// for an area, of nothing it goes round).
pub(crate) fn drawn(pen: &[Sample], s: &StitchSettings, exact: bool, holes: &[Vec<Point>], thread: Color) -> Option<Object> {
    let line = line_of(pen, exact)?;
    let path: Vec<Point> = line.iter().map(|s| s.p).collect();
    let origin = path[0];
    let width = s.width_mm.unwrap_or(SATIN_MM).clamp(MIN_SATIN_MM, MAX_SATIN_MM);
    let mut object = if s.kind.area() {
        let ring = ring_of(path)?;
        // Everything the stroke goes round, however often; with holes
        // in it (an outline the eraser left, which goes round once), all
        // but them.
        let mut rings = vec![ring];
        rings.extend(holes.iter().cloned());
        let mut outline = Path::new();
        for ring in &rings {
            outline.subpaths.extend(Subpath::polyline(ring, true));
        }
        let mut object = Object::new(outline, area_stitch(s, thread), thread);
        object.fill_rule = if holes.is_empty() { FillRule::NonZero } else { FillRule::EvenOdd };
        if object.area().is_empty() {
            return None;
        }
        object
    } else {
        match s.kind {
            StitchKind::Satin => {
                // Resized, a stroke has a width of its own at each point.
                let resized = line.iter().any(|q| (q.width - 1.0).abs() > 1e-3);
                if s.pressure_width || resized {
                    let widths: Vec<f64> = line
                        .iter()
                        .map(|q| {
                            let share = if s.pressure_width {
                                LIGHTEST + (1.0 - LIGHTEST) * q.pressure.clamp(0.0, 1.0)
                            } else {
                                1.0
                            };
                            (width * share * q.width.max(0.0)).clamp(MIN_SATIN_MM, MAX_SATIN_MM)
                        })
                        .collect();
                    let (a, b) = sides(&path, &widths)?;
                    // The two sides of the column, told to the engine as
                    // such, and a rung across it every so far: the stitch
                    // there goes straight across, as the pen was held.
                    let mut rails = Path::polyline(&a, false);
                    rails.subpaths.extend(Subpath::polyline(&b, false));
                    for i in (RUNG_EVERY..a.len().saturating_sub(1)).step_by(RUNG_EVERY) {
                        let across = b[i] - a[i];
                        if across.length() > 1e-7 {
                            let past = across.normalized() * RUNG_PAST;
                            rails.subpaths.extend(Path::line(a[i] - past, b[i] + past).subpaths);
                        }
                    }
                    let satin = SatinStitch {
                        column: SatinColumn::Rails,
                        ..satin_of(s, width)
                    };
                    Object::new(rails, Stitch::Satin(satin), thread)
                } else {
                    Object::new(Path::polyline(&path, false), Stitch::Satin(satin_of(s, width)), thread)
                }
            }
            StitchKind::Manual => {
                // A line that's stitches already (none of them short: a
                // border written out, a design sewn elsewhere) is sewn
                // where each is; any other, at its corners.
                let stitches = path.windows(2).all(|w| w[0].distance(w[1]) >= MANUAL_LEAST);
                let corners = if stitches { path } else { polyline::simplify(&path, MANUAL_TOLERANCE) };
                Object::new(Path::polyline(&corners, false), Stitch::Manual, thread)
            }
            StitchKind::Border => {
                // Its own line first, then the others it has (the lines
                // round the rest of what it borders).
                let mut lines = Path::polyline(&path, false);
                for line in holes.iter().filter(|line| line.len() >= 2) {
                    lines.subpaths.extend(Subpath::polyline(line, false));
                }
                let border = BorderStitch {
                    length: s.length_mm,
                    passes: s.passes.unwrap_or(BorderStitch::default().passes),
                };
                Object::new(lines, Stitch::Border(border), thread)
            }
            StitchKind::Blanket => {
                let blanket = BlanketStitch {
                    spacing: spacing_of(s),
                    width: s.width_mm.map(|v| v.clamp(0.5, MAX_SATIN_MM)),
                    flip: false,
                };
                Object::new(Path::polyline(&path, false), Stitch::Blanket(blanket), thread)
            }
            // (A photo is sewn of its picture, not of a stroke.)
            StitchKind::Photo => return None,
            _ => Object::new(Path::polyline(&path, false), Stitch::Run(run_of(s)), thread),
        }
    };
    // Where the pen went down: it's sewn from there.
    object.start = Some(origin);
    Some(object)
}

fn length_of(s: &StitchSettings) -> Option<f64> {
    s.length_mm.map(|v| v.clamp(0.5, 12.0))
}

fn spacing_of(s: &StitchSettings) -> Option<f64> {
    s.spacing_mm.map(|v| v.clamp(0.15, 12.0))
}

fn inset_of(s: &StitchSettings) -> Option<f64> {
    s.inset_mm.map(|v| v.clamp(0.0, 3.0))
}

fn pull_of(s: &StitchSettings) -> Option<f64> {
    s.pull_mm.map(|v| v.clamp(0.0, 1.0))
}

/// A running stitch as it's set.
pub(crate) fn run_of(s: &StitchSettings) -> RunStitch {
    RunStitch {
        length: length_of(s),
        passes: s.passes.map_or(1, |n| n.clamp(1, 5)),
        ..RunStitch::default()
    }
}

/// A satin as it's set, `width` mm wide along its line.
pub(crate) fn satin_of(s: &StitchSettings, width: f64) -> SatinStitch {
    SatinStitch {
        spacing: spacing_of(s),
        style: match s.look {
            Some(SatinLook::SStitch) => SatinStyle::SStitch,
            Some(SatinLook::Zigzag) => SatinStyle::Zigzag,
            Some(SatinLook::Plain) | None => SatinStyle::Satin,
        },
        underlay: s.underlay.map(|bits| SatinUnderlay {
            center: bits & 1 != 0,
            edge: bits & 2 != 0,
            zigzag: bits & 4 != 0,
        }),
        underlay_inset: inset_of(s),
        pull: pull_of(s),
        split: s.split_mm,
        short_stitches: s.short_stitches,
        lean: s.lean.unwrap_or(0.0),
        // Even: each step along the column shared between the stitch
        // over and the stitch back. Not: the one straight across and the
        // other the whole step. (Either way they're spaced along the
        // outside of a bend, never further apart there than asked.)
        square: !s.even.unwrap_or(true),
        ..SatinStitch::of_width(width)
    }
}

/// A fill in rows as it's set.
pub(crate) fn fill_of(s: &StitchSettings) -> FillStitch {
    FillStitch {
        angle: s.angle.unwrap_or(0.0),
        spacing: spacing_of(s),
        length: length_of(s),
        underlay: s.underlay.map(|bits| FillUnderlay {
            edge: bits & 1 != 0,
            rows: bits & 2 != 0,
        }),
        underlay_inset: inset_of(s),
        pull: pull_of(s),
        fade: s.fade.unwrap_or(0.0),
        guide: s
            .guide
            .as_deref()
            .filter(|line| line.len() >= 48)
            .and_then(|line| path_in(line, false))
            .map(|line| Path { subpaths: vec![line] }),
        ..FillStitch::default()
    }
}

/// The other thread of a tartan sewn in `thread`: a lighter one of the
/// same color.
fn lighter(thread: Color) -> Color {
    Color::rgb(thread.r / 2 + 128, thread.g / 2 + 128, thread.b / 2 + 128)
}

/// How a kind of stitch that covers an area is sewn, as it's set.
pub(crate) fn area_stitch(s: &StitchSettings, thread: Color) -> Stitch {
    let (length, spacing) = (length_of(s), spacing_of(s));
    let angle = s.angle.unwrap_or(0.0);
    match s.kind {
        StitchKind::Contour => Stitch::Contour(ContourStitch {
            spacing,
            length,
            spiral: s.spiral.unwrap_or(false),
        }),
        StitchKind::Ripple => Stitch::Ripple(RippleStitch {
            spacing,
            length,
            spiral: s.spiral.unwrap_or(false),
        }),
        StitchKind::Meander => Stitch::Meander(MeanderStitch { spacing, length }),
        StitchKind::Cross => Stitch::Cross(CrossStitch {
            cell: s.cell_mm.map(|v| v.clamp(1.0, 12.0)),
        }),
        StitchKind::Applique => Stitch::Applique(AppliqueStitch {
            width: s.width_mm.map(|v| v.clamp(0.5, MAX_SATIN_MM)),
            spacing,
            underlay: s.underlay.map(|bits| bits != 0),
        }),
        // Two threads: its own, in stripes twice as wide as the other's.
        StitchKind::Tartan => Stitch::Tartan(TartanStitch {
            sett: vec![
                Stripe { color: thread, width: 4.0 },
                Stripe { color: lighter(thread), width: 2.0 },
            ],
            angle,
            spacing,
            length,
        }),
        StitchKind::Sashiko => Stitch::Sashiko(SashikoStitch {
            pattern: s.sashiko.unwrap_or(SashikoPattern::Asanoha).engines(),
            size: s.cell_mm,
            length: s.length_mm,
            angle,
            bean: s.passes.unwrap_or(1).max(1),
        }),
        StitchKind::Motif => match motif_stitch(s) {
            Some(motif) => Stitch::Motif(motif),
            // (With no motif, it's filled.)
            None => Stitch::Fill(fill_of(s)),
        },
        _ => Stitch::Fill(fill_of(s)),
    }
}

/// A motif fill as it's set. None, with no motif to sew.
fn motif_stitch(s: &StitchSettings) -> Option<MotifStitch> {
    let lines = s.motif.as_deref().map(motif_in).unwrap_or_default();
    if lines.is_empty() {
        return None;
    }
    let mut figure = Path::new();
    for line in &lines {
        figure.subpaths.extend(Subpath::polyline(line, false));
    }
    // How far apart its copies are: as set; with one of the two left
    // out, as far as the motif is wide or tall. (A motif with no width
    // or no height to speak of, a straight line, has its copies a mm
    // apart that way: with none, there's nothing sewn.)
    let own = Rect::of(&lines.concat());
    let tile = (s.tile_w_mm.is_some() || s.tile_h_mm.is_some()).then(|| {
        let least = |own: f64| if own < 0.5 { 1.0 } else { own };
        (
            s.tile_w_mm.unwrap_or(least(own.width())).clamp(0.5, 100.0),
            s.tile_h_mm.unwrap_or(least(own.height())).clamp(0.5, 100.0),
        )
    });
    Some(MotifStitch {
        angle: s.angle.unwrap_or(0.0),
        length: length_of(s),
        tile,
        layout: s.layout.map(MotifLayout::engines),
        ..MotifStitch::drawn(figure)
    })
}

/// What a line goes round, as the outline of an area: the line without
/// its last point, where that's back on the first. Nothing, of less than
/// three points.
fn ring_of(mut ring: Vec<Point>) -> Option<Vec<Point>> {
    if ring.len() > 3 && ring[0].distance(ring[ring.len() - 1]) < CLOSES {
        ring.pop();
    }
    (ring.len() >= 3).then_some(ring)
}

/// The outline of the area a stroke goes round, as it's filled (see
/// [`stitch`]).
pub(crate) fn area_of(samples: &[u8], exact: bool) -> Option<Vec<Point>> {
    let line = line_of(&read_samples(samples), exact)?;
    ring_of(line.iter().map(|s| s.p).collect())
}

/// A fill's direction line laid for it as an arc, a peak or a wave: from
/// side to side of what the stroke `samples` goes round ([`stitch_stroke`]),
/// through its middle, the way rows at `angle` (degrees) run, bulging up
/// the cloth. Laid on a fill whose `line` is that already, the other way.
/// A path's points ([`fit_path`]); none, where there's nothing to lay it
/// across.
#[uniffi::export]
pub fn fill_rows(samples: Vec<u8>, exact: bool, angle: f64, shape: RowShape, line: Option<Vec<u8>>) -> Vec<u8> {
    let has = line.map(|line| knots_in(&line));
    area_of(&samples, exact)
        .and_then(|ring| rows::laid(&ring, angle.to_radians(), shape, has.as_deref()))
        .map(|laid| knots_out(&laid))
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
    let ring = area_of(&samples, exact)?;
    rows::shape_of(&ring, angle.to_radians(), &knots_in(&line)).map(|(shape, over)| RowsLaid { shape, over })
}

/// A fill's direction line gone round with its angle, set from `from` to
/// `to` (degrees): an arc, a peak or a wave is laid again across the fill
/// that way, the same way up; any other line is turned about the middle
/// of its ends.
#[uniffi::export]
pub fn fill_line_turned(samples: Vec<u8>, exact: bool, line: Vec<u8>, from: f64, to: f64) -> Vec<u8> {
    area_of(&samples, exact)
        .and_then(|ring| rows::turned(&ring, &knots_in(&line), from, to))
        .map(|turned| knots_out(&turned))
        .unwrap_or(line)
}

/// A fill's direction line with its point `index` dragged to (`x`, `y`)
/// mm: a smooth point between its ends, or one in a straight stretch,
/// bends the line through it; a corner and an end just move.
#[uniffi::export]
pub fn fill_line_dragged(line: Vec<u8>, index: u32, x: f32, y: f32) -> Vec<u8> {
    knots_out(&rows::dragged(knots_in(&line), index as usize, pt(x as f64, y as f64)))
}

/// A fill's direction line with one more point, where it passes within
/// `reach` mm of (`x`, `y`): the line goes as it went. As it was, where it
/// passes no nearer.
#[uniffi::export]
pub fn fill_line_split(line: Vec<u8>, x: f32, y: f32, reach: f32) -> Vec<u8> {
    let Some(path) = path_in(&line, false) else {
        return line;
    };
    match path.nearest(pt(x as f64, y as f64)) {
        Some((at, _, far)) if far <= reach as f64 => path_out(&path.inserted(at)),
        _ => line,
    }
}

/// As far as the thread is sewn across from one line to the next of a
/// cover whose lines are in the open (a ripple's rings, a motif's rows),
/// rather than cut, mm.
const OPEN_REACH: f64 = 6.0;
/// How far apart a ripple's lines are until it's said, mm.
const RIPPLE_MM: f64 = 2.5;

/// An object with what's left unset of it as Broidy sews it, where
/// that's not how the engine would of its own accord: a ripple's lines
/// 2.5 mm apart; a satin's stitches further apart in a narrow column,
/// where they'd pile up, and a little closer in a wide one.
fn usual(mut object: Object) -> Object {
    // A satin's, by how wide each of its columns is: said, where they
    // all come to the same.
    let satin = match &object.stitch {
        Stitch::Satin(satin) if satin.spacing.is_none() && object.lettering.is_none() => {
            let by = |width: f64| match width {
                w if w < 1.5 => 1.25,
                w if w < 2.5 => 1.1,
                w if w > 5.0 => 0.92,
                _ => 1.0,
            };
            let all: Vec<f64> = plan::satin_rails(&object, satin)
                .map(|columns| columns.iter().map(|column| by(column.mean_width())).collect())
                .unwrap_or_default();
            let cloth = Design::new("").fabric.preset().satin_spacing;
            all.first().filter(|first| all.iter().all(|k| k == *first)).map(|k| cloth * k)
        }
        _ => None,
    };
    match &mut object.stitch {
        Stitch::Ripple(ripple) if ripple.spacing.is_none() => ripple.spacing = Some(RIPPLE_MM),
        Stitch::Satin(set) if satin.is_some() => set.spacing = satin,
        _ => {}
    }
    object
}

/// What the engine makes of one object: its pieces of thread.
pub(crate) fn planned(object: Object) -> Vec<Piece> {
    let mut design = Design::new("");
    let object = usual(object);
    if matches!(object.stitch, Stitch::Ripple(_) | Stitch::Motif(_)) {
        // From one of its lines to the next, sewn across: they're in
        // the open, but a stitch there shows less than a cut's two ends.
        design.settings.connect = OPEN_REACH;
    }
    if matches!(object.stitch, Stitch::Border(_)) && object.path.subpaths.len() > 1 {
        // A border's lines in the order they're given: its own, then
        // the others it has. (Of one object, the engine goes to
        // whichever is nearest.)
        for line in &object.path.subpaths {
            let mut alone = object.clone();
            alone.path = Path { subpaths: vec![line.clone()] };
            design.add(alone);
        }
    } else {
        design.add(object);
    }
    pieces_of(&design)
}

/// What the engine makes of a design: its pieces of thread, the thread
/// cut between one and the next.
pub(crate) fn pieces_of(design: &Design) -> Vec<Piece> {
    let mut pieces: Vec<Piece> = Vec::new();
    for block in plan::plan(design).blocks {
        let mut first = true;
        for run in block.runs {
            if run.points.is_empty() {
                continue;
            }
            pieces.push(Piece {
                pts: run.points,
                thread: block.color,
                stop: first && !pieces.is_empty(),
            });
            first = false;
        }
    }
    pieces
}

/// A running stitch with nothing of it set: to set a kind and what's
/// wanted of it over.
pub(crate) fn unset() -> StitchSettings {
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
        reef: None,
        maze: None,
        detail: None,
        sashiko: None,
        pressure_width: false,
    }
}

/// The commit of the engine this is built on (worked out as it's built:
/// see `build.rs`).
const ENGINE_COMMIT: &str = env!("BROIDY_ENGINE_COMMIT");

/// Which engine sews here, for the About screen: its version and the
/// commit of it that's built, as "0.1.0 (ae4f4a0)".
#[uniffi::export]
pub fn engine_version() -> String {
    format!("{} ({ENGINE_COMMIT})", broidy_engine::VERSION)
}

/// A motif's lines as the bridge has them, as places: mm.
pub(crate) fn motif_in(lines: &[Vec<u8>]) -> Vec<Vec<Point>> {
    lines
        .iter()
        .map(|line| places_in(line).into_iter().filter(|at| at.is_finite()).collect::<Vec<_>>())
        .filter(|line| line.len() >= 2)
        .collect()
}

/// And back.
pub(crate) fn motif_out(lines: &[Vec<Point>]) -> Vec<Vec<u8>> {
    lines.iter().map(|line| places_out(line)).collect()
}

/// A drawing as a motif: the path the pen drew (`samples`, `exact`, as
/// [`stitch_stroke`] reads them, sewn as `settings`), as lines from its
/// top-left corner, with no more points than say where it goes. A shape
/// goes back to where it began. Nothing, of no drawing.
#[uniffi::export]
pub fn motif_of(samples: Vec<u8>, settings: StitchSettings, exact: bool) -> Vec<Vec<u8>> {
    let Some(object) = drawn(&read_samples(&samples), &settings, exact, &[], Color::BLACK) else {
        return Vec::new();
    };
    let lines: Vec<Vec<Point>> = object
        .path
        .flatten(FLATTEN_TOLERANCE)
        .into_iter()
        .map(|line| {
            let whole = if line.closed { polyline::closed(&line.points) } else { line.points };
            polyline::simplify(&whole, MOTIF_TOLERANCE)
        })
        .filter(|line| line.len() >= 2)
        .collect();
    let corner = Rect::of(&lines.concat()).min;
    let from_corner: Vec<Vec<Point>> = lines
        .iter()
        .map(|line| line.iter().map(|&at| at - corner).collect())
        .collect();
    motif_out(&from_corner)
}

/// A path placed point by point, as it is: only a point on top of the one
/// before it is left out. Nothing, for a path with no length.
fn as_placed(pen: &[Sample]) -> Vec<Sample> {
    let mut line: Vec<Sample> = Vec::with_capacity(pen.len());
    for &q in pen {
        if line.last().is_none_or(|last| last.p.distance(q.p) > 1e-7) {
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
    let (Some(&first), Some(&last)) = (pen.first(), pen.last()) else {
        return Vec::new();
    };
    if pen.windows(2).map(|w| w[0].p.distance(w[1].p)).sum::<f64>() < 1e-7 {
        return Vec::new();
    }
    let mut out = vec![first];
    // How far along the current stretch the next point is due.
    let mut due = step;
    for w in pen.windows(2) {
        let (a, b) = (w[0], w[1]);
        let len = a.p.distance(b.p);
        if len < 1e-10 {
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
    match out.last() {
        // The end, rather than a point a hair short of it.
        Some(q) if out.len() > 1 && q.p.distance(last.p) < step * 0.5 => {
            let n = out.len();
            out[n - 1] = last;
        }
        _ => out.push(last),
    }
    out
}

/// The two sides of a satin along `line` that is `widths[i]` wide at
/// `line[i]`. None, of less than a line.
pub(crate) fn sides(line: &[Point], widths: &[f64]) -> Option<(Vec<Point>, Vec<Point>)> {
    let n = line.len();
    if n < 2 || widths.len() != n {
        return None;
    }
    let toward = |i: usize, j: usize| (line[j] - line[i]).normalized();
    let (mut a, mut b) = (Vec::with_capacity(n), Vec::with_capacity(n));
    for i in 0..n {
        let before = if i > 0 { toward(i - 1, i) } else { toward(0, 1) };
        let after = if i + 1 < n { toward(i, i + 1) } else { toward(n - 2, n - 1) };
        let mean = before + after;
        let along = if mean.length() < 1e-9 { after } else { mean.normalized() };
        // Wider at a bend, so the column keeps its width round it, but not
        // so wide a sharp turn throws a spike.
        let miter = (1.0 / along.dot(after).abs().max(0.5)).min(2.0);
        let out = along.perp() * (widths[i] * 0.5 * miter);
        a.push(line[i] + out);
        b.push(line[i] - out);
    }
    Some((a, b))
}

#[cfg(test)]
mod tests {
    use super::*;

    const NAVY: u32 = 0x1D2F5F;

    /// A design written as a drawing, as the engine reads it back.
    fn read_design(svg: &str) -> Design {
        let options = broidy_engine::io::svg::SvgOptions {
            fonts: crate::text::fonts(),
            ..Default::default()
        };
        broidy_engine::io::svg::design_from_svg(svg.as_bytes(), "", &options).expect("the engine doesn't open it").0
    }

    /// One object of a design sewn on its own: its needle points, mm.
    fn sewn_alone(design: &Design, index: usize) -> Vec<(f32, f32)> {
        let mut alone = design.clone();
        alone.objects = vec![design.objects[index].clone()];
        plan::plan(&alone).runs().flat_map(|run| run.points.clone()).map(|p| (p.x as f32, p.y as f32)).collect()
    }

    /// A DST as the engine reads one back.
    fn read_dst(dst: &[u8]) -> plan::StitchPlan {
        broidy_engine::formats::read(dst, broidy_engine::formats::Format::Dst).expect("the DST isn't one")
    }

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
            reef: None,
            maze: None,
            detail: None,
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
        // As the lock file has it: the engine's version; and the commit
        // of it that's built, which is the one pinned where one is.
        let lock = include_str!("../Cargo.lock");
        let at = lock.find("name = \"broidy-engine\"\n").expect("no engine among what's built");
        let entry = &lock[at..lock[at..].find("\n\n").map_or(lock.len(), |end| at + end)];
        let said = engine_version();
        let (version, commit) = said.split_once(" (").expect("no commit said");
        assert!(entry.contains(&format!("version = \"{version}\"")), "{entry}");
        assert_eq!(version, broidy_engine::VERSION);
        // (With a `+`, of an engine changed since that commit.)
        let commit = commit.strip_suffix(')').expect("no commit said").trim_end_matches('+');
        assert!(commit.len() == 7 && commit.chars().all(|c| c.is_ascii_hexdigit()), "{said}");
        assert_eq!(commit, ENGINE_COMMIT.trim_end_matches('+'));
        if entry.contains("source = \"git+") {
            assert!(entry.contains(&format!("#{commit}")), "{entry}");
        }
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
        assert!(hex as f32 > 1.1 * out.len() as f32, "{hex} with the rows packed closer, {} before", out.len());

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

        // Written out, the engine reads the motif and how it's laid out;
        // and read back here, it's a motif fill still.
        let laid = StitchSettings { tile_w_mm: Some(5.0), tile_h_mm: Some(3.0), layout: Some(MotifLayout::Grid), ..set };
        let svg = export_svg("Motif".to_string(), 100.0, 100.0, vec![object("Leaf", pen_round(30.0, 10.0, -5.0, 0.0), laid.clone(), NAVY)], Vec::new());
        let design = read_design(&svg);
        let Stitch::Motif(kept) = &design.objects[0].stitch else {
            panic!("the engine reads it as a {}", design.objects[0].stitch.kind());
        };
        let figure: Vec<Vec<Point>> = kept.figure.iter().flat_map(|figure| figure.flatten(0.01)).map(|line| line.points).collect();
        assert_eq!(figure, vec![vec![pt(0.0, 2.0), pt(2.0, 0.0), pt(4.0, 2.0)]]);
        assert_eq!(kept.tile, Some((5.0, 3.0)));
        assert_eq!(kept.layout, Some(broidy_engine::model::MotifLayout::Grid));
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
        // Set as satin, its lines are thin columns: more stitches, a
        // column's width wider; and by hand, a stitch at each corner.
        let hershey = |kind: StitchKind| text_sewn(TextSettings { font: "Hershey Sans".to_string(), ..lettering("HI") }, kind, 0.0, 0.0, 0.0);
        let (thin, column, corners) = (hershey(StitchKind::Running), hershey(StitchKind::Satin), hershey(StitchKind::Manual));
        assert!(column.len() > 3 * thin.len(), "{} satin, {} run", column.len(), thin.len());
        let wider = boxed(&column).1.0 - boxed(&thin).1.0;
        assert!(wider > 0.6 && wider < 1.4, "{wider} mm wider");
        assert_eq!(corners.len(), 8, "an H's three lines and an I's one");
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
        assert!(flipped.0 > 20.0 && flipped.1 < -5.0, "{flipped:?}");
        // With room along the path, it's set in the room: to its start,
        // its middle or its end.
        let room = |align: TextAlign| {
            let text = TextSettings { align, path_start: 0.2, path_end: Some(0.8), ..along.clone() };
            boxed(&text_sewn(text, StitchKind::Fill, 0.0, 0.0, 0.0))
        };
        let (start, mid, end) = (room(TextAlign::Left), room(TextAlign::Center), room(TextAlign::Right));
        assert!(mid.0.1.abs() < 1.0, "{mid:?}");
        assert!(start.0.1 > 5.0 && end.0.1 < -5.0 && (start.0.1 + end.0.1).abs() < 1.0, "{start:?} and {end:?}");
        // (And no wider for it: it isn't spread out to fill the room.)
        assert!((mid.1.1 - size.1).abs() < 0.3 && (end.1.1 - size.1).abs() < 0.3, "{mid:?}, {end:?} from {size:?}");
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

        // Written out as a drawing, it's turned over for the engine too.
        let said = lettering("L");
        let text = ExportObject {
            sewn: stitch_text(said.clone(), plain(StitchKind::Fill), 12.0, -7.0, 0.0, true, NAVY),
            text: Some(said),
            x: 12.0,
            y: -7.0,
            mirrored: true,
            ..object("L", Vec::new(), plain(StitchKind::Fill), NAVY)
        };
        let svg = export_svg("L".to_string(), 100.0, 100.0, vec![text], Vec::new());
        let there = sewn_alone(&read_design(&svg), 0);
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
    fn a_text_turned_is_a_text_still_when_its_read_again() {
        for (turned, mirrored, arc_mm) in [(0.0, false, 0.0), (30.0, false, 0.0), (0.0, true, 0.0), (45.0, false, -40.0)] {
            let said = TextSettings { arc_mm, ..lettering("HEN") };
            let written = ExportObject {
                sewn: stitch_text(said.clone(), plain(StitchKind::Satin), 5.0, -7.0, turned, mirrored, NAVY),
                text: Some(said),
                x: 5.0,
                y: -7.0,
                turned,
                mirrored,
                ..object("Text 1", Vec::new(), plain(StitchKind::Satin), NAVY)
            };
            let opened = open_svg(export_svg("Text".to_string(), 130.0, 180.0, vec![written], Vec::new())).expect("what was written isn't read");
            assert_eq!(opened.objects.len(), 1, "turned {turned}");
            let read = &opened.objects[0];
            let text = read.text.as_ref().expect("its letters' shapes, not a text");
            assert!(text.text == "HEN" && text.font == "Oswald" && (text.size_mm - 8.0).abs() < 1e-6 && text.arc_mm == arc_mm, "{text:?}");
            assert_eq!(read.settings.kind, StitchKind::Satin);
            assert!((read.x - 5.0).abs() < 0.5 && (read.y + 7.0).abs() < 0.5, "at ({}, {})", read.x, read.y);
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
        let opened = open_svg(export_svg("Border".to_string(), 130.0, 180.0, vec![written], Vec::new())).expect("what was written isn't read");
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
        let svg = export_svg("Photo".to_string(), 130.0, 180.0, vec![written], Vec::new());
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
        assert_eq!((read.settings.reef, read.settings.maze, read.settings.detail), (None, None, None));

        // One sewn as Reef is read back as Reef, set as it was.
        let reef = StitchSettings {
            reef: Some(true),
            maze: Some(true),
            detail: Some(1.5),
            spacing_mm: Some(1.2),
            contrast: Some(25.0),
            ..plain(StitchKind::Photo)
        };
        let picture = halves();
        let sewn = stitch_photo(picture.clone(), corners(frame), reef.clone(), 0x1D2238);
        assert!(sewn.points.len() / 8 > 200);
        let samples: Vec<u8> =
            frame.iter().flat_map(|&(x, y)| [x, y, 1.0, 1.0]).flat_map(f32::to_le_bytes).collect();
        let written = ExportObject { photo: Some(picture), sewn, exact: true, ..object("Portrait", samples, reef, 0x1D2238) };
        let opened = open_svg(export_svg("Photo".to_string(), 130.0, 180.0, vec![written], Vec::new())).expect("read");
        let read = &opened.objects[0];
        assert_eq!(read.settings.kind, StitchKind::Photo);
        assert!(read.photo.is_some(), "a Reef photo isn't a photo any more");
        assert_eq!((read.settings.reef, read.settings.maze, read.settings.detail), (Some(true), Some(true), Some(1.5)));
        assert_eq!((read.settings.spacing_mm, read.settings.angle), (Some(1.2), None));
        assert_eq!(read.settings.contrast, Some(25.0));
    }

    #[test]
    fn pictures_drawn_over_are_written_under_a_design_and_read_back_as_they_were() {
        use crate::reference::tests::sketch;
        // A picture laid on the cloth, then moved, turned a little and
        // made paler; another over it, hidden and locked; and a round
        // drawn over them.
        let (sin, cos) = 20f64.to_radians().sin_cos();
        let under = KeptReference {
            place: vec![80.0 * cos, 80.0 * sin, -40.0 * sin, 40.0 * cos, -30.0, -12.0],
            strength: 0.35,
            ..lay_reference("Sketch".to_string(), sketch(), 130.0, 180.0).expect("a picture")
        };
        let logo = crate::photo::tests::png(4, 4, |_, y| [0, y as u8 * 60, 0, 255]);
        let over = KeptReference {
            hidden: true,
            locked: true,
            ..lay_reference("Logo".to_string(), logo, 130.0, 180.0).expect("a picture")
        };
        let round = object("Round", pen_round(30.0, 0.0, 0.0, 0.0), plain(StitchKind::Running), NAVY);
        let svg = export_svg("Traced".to_string(), 130.0, 180.0, vec![round.clone()], vec![under.clone(), over.clone()]);
        // In the drawing, they're under what's sewn, each as strongly as
        // it shows; and the one hidden is hidden there.
        let (first, second, drawn) = (svg.find(r#"<use id="reference-1""#), svg.find(r#"<use id="reference-2""#), svg.find("<path"));
        assert!(first.is_some() && first < second && second < drawn, "{first:?}, {second:?}, {drawn:?}");
        assert!(svg.contains(r#"opacity="0.35""#) && svg.contains(r#"opacity="0.5" visibility="hidden""#));
        // The engine opens it with them, and they aren't sewn: its
        // stitches are the round's and no more.
        let design = read_design(&svg);
        assert_eq!((design.references.len(), design.objects.len()), (2, 1));
        assert_eq!((design.references[0].strength, design.references[1].hidden, design.references[1].locked), (0.35, true, true));
        let stitches = plan::plan(&design).runs().map(|run| run.points.len()).sum::<usize>();
        assert_eq!(stitches, round.sewn.points.len() / 8);
        // Read here again, they're as they were: the same pictures, where
        // they lay (to the ten thousandth of a mm, as a drawing is kept).
        let opened = open_svg(svg).expect("what was written isn't read");
        assert_eq!((opened.objects.len(), opened.references.len()), (1, 2));
        for (read, was) in opened.references.iter().zip([&under, &over]) {
            assert_eq!((&read.name, &read.image, read.strength), (&was.name, &was.image, was.strength));
            assert_eq!((read.hidden, read.locked), (was.hidden, was.locked));
            assert_eq!(read.place.len(), 6);
            for (is, lay) in read.place.iter().zip(&was.place) {
                assert!((is - lay).abs() < 1e-3, "{:?}, not {:?}", read.place, was.place);
            }
        }
        // A design that's a picture to draw over and nothing else yet is
        // one to open, too; a machine's file has nothing of it.
        let bare = export_svg("Traced".to_string(), 130.0, 180.0, Vec::new(), vec![under.clone()]);
        let opened = open_svg(bare).expect("a picture to draw over isn't read");
        assert_eq!((opened.objects.len(), opened.references.len(), opened.hoop), (0, 1, Some(vec![130.0, 180.0])));
        assert!(export_machine("Traced".to_string(), Vec::new(), "dst".to_string()).is_empty());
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
        let read = read_dst(&dst);
        let back: usize = read.runs().map(|run| run.points.len()).sum();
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
            read_dst(&dst)
        };
        let sewn = |file: &plan::StitchPlan| -> usize { file.runs().map(|run| run.points.len()).sum() };
        // Cut: two runs of stitches, the thread cut before the second.
        let cut = read(AfterSewn::Trim);
        assert_eq!(cut.blocks.len(), 1);
        assert_eq!(cut.blocks[0].runs.len(), 2);
        // Carried there: two runs still, and no cut between them.
        let carried = read(AfterSewn::Jump);
        assert_eq!(carried.blocks[0].runs.len(), 2);
        let cuts = |after: AfterSewn| {
            use broidy_engine::formats::{Format, Op, read_stream};
            let dst = export_machine("Two".to_string(), lines(after), "dst".to_string());
            read_stream(&dst, Format::Dst).expect("the DST isn't one").count(Op::Trim)
        };
        assert_eq!(cuts(AfterSewn::Trim), cuts(AfterSewn::Jump) + 1);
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
            let svg = export_svg("Two".to_string(), 100.0, 100.0, lines(after), Vec::new());
            let opened = open_svg(svg).expect("what was written isn't read");
            assert_eq!(opened.objects[0].after, after);
            assert_eq!(opened.objects[1].after, AfterSewn::Trim);
        }
    }

    #[test]
    fn a_design_is_written_as_an_svg_the_engine_opens_and_sews_the_same() {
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
        let svg = export_svg("Rose".to_string(), 130.0, 180.0, objects.clone(), Vec::new());
        assert!(svg.starts_with("<svg") && svg.contains("130mm") && svg.contains("180mm"), "{}", &svg[..200.min(svg.len())]);
        // What's in it is where it is on the hoop, for any program that
        // reads it: the canvas's (0, 0) is the hoop's middle, the line
        // begins there, and nothing moves it from there.
        assert!(svg.contains("viewBox=\"-65 -90 130 180\""), "{}", &svg[..200.min(svg.len())]);
        let drawn_at = svg.find("<path").map(|at| &svg[at..svg[at..].find("/>").map_or(svg.len(), |end| at + end)]).unwrap_or("");
        assert!(drawn_at.contains("d=\"M 0 0 "), "{}", &drawn_at[..160.min(drawn_at.len())]);
        assert!(!drawn_at.contains("transform="), "{}", &drawn_at[..160.min(drawn_at.len())]);

        // The engine opens it: the same hoop, the same objects in the same
        // order, each sewn the same way.
        let design = read_design(&svg);
        assert_eq!((design.hoop.width, design.hoop.height), (130.0, 180.0));
        let read = &design.objects;
        let kinds: Vec<&str> = read.iter().map(|object| object.stitch.kind()).collect();
        assert_eq!(kinds, ["run", "satin", "fill", "fill"]);
        assert_eq!(thread_of(read[1].thread), 0xC8102E);
        let Stitch::Satin(satin) = &read[1].stitch else { unreachable!() };
        assert_eq!(satin.spacing, Some(0.4));
        let Stitch::Fill(rows) = &read[2].stitch else { unreachable!() };
        assert_eq!(rows.angle, 30.0);
        assert!(rows.guide.is_some(), "the fill's rows have no wave to follow");
        assert_eq!(read[3].lettering.as_ref().map(|said| said.text.as_str()), Some("Hi"));
        // (The hole is one still: an outline and one more inside it.)
        assert_eq!(read[2].area().rings().count(), 2);
        // Sewn there, each is about as many stitches as it is here, where
        // it is here.
        for (index, object) in objects.iter().enumerate() {
            let there = sewn_alone(&design, index);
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
        let svg = export_svg("Rose".to_string(), 130.0, 180.0, vec![line, column, fill, text], Vec::new());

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
            names[..6],
            ["Madeira Polyneon", "Sulky Rayon", "Brother", "Isacord Polyester", "Robison-Anton Rayon", "Janome"]
        );
        // After the six there were first, every other line the engine
        // has: eighteen more, each with threads of its own.
        assert_eq!(
            names[6..],
            [
                "Anchor",
                "Coats Alcazar",
                "Coats Sylko USA",
                "DMC",
                "Fil-Tec Glide",
                "Floriani Polyester",
                "Gunold Polyester",
                "Gütermann Creativ Dekor",
                "Hemingworth",
                "Madeira Burmilana",
                "Madeira Rayon",
                "Marathon Polyester",
                "Marathon Rayon",
                "Mettler Poly Sheen",
                "Robison-Anton Polyester",
                "Simthread Polyester",
                "Sulky Polyester",
                "WonderFil Polyester"
            ]
        );
        assert!(charts.iter().all(|chart| chart.threads.len() > 20), "{names:?}");
        // Madeira's, by number; the others by name and number.
        let madeira = &charts[0].threads;
        assert_eq!(madeira.len(), 428);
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

    #[test]
    fn a_designs_issues_are_found_and_said_of_the_object_theyre_in() {
        // A line, a satin and a fill, as they're drawn: nothing to say.
        let sound = || {
            vec![
                object("Run 1", pen(120, 60.0, |_| 1.0), plain(StitchKind::Running), NAVY),
                object("Satin 1", pen(120, 60.0, |t| 0.3 + 0.7 * t), plain(StitchKind::Satin), NAVY),
                object("Fill 1", pen_round(30.0, 0.0, 30.0, 0.0), plain(StitchKind::Fill), 0x2E8B57),
            ]
        };
        assert_eq!(design_issues("Sound".into(), 130.0, 180.0, sound()), vec![]);

        // In a hoop it's bigger than: said first, of the design.
        let found = design_issues("Big".into(), 50.0, 50.0, sound());
        let first = found.first().expect("nothing's said of a design bigger than its hoop");
        assert_eq!((first.level, first.kind, first.object), (IssueLevel::Error, IssueKind::TooBigForHoop, None));
        assert!(first.values.len() == 4 && first.values[0] > 50.0 && first.values[2] == 50.0, "{:?}", first.values);

        // Small letters in satin, after the others: too narrow, and said
        // of the object they are (the fourth).
        let said = lettering("Hen");
        let text = |kind: StitchKind| ExportObject {
            sewn: stitch_text(said.clone(), plain(kind), 0.0, -30.0, 0.0, false, NAVY),
            text: Some(said.clone()),
            y: -30.0,
            ..object("Text 1", Vec::new(), plain(kind), NAVY)
        };
        let mut objects = sound();
        objects.push(text(StitchKind::Satin));
        let found = design_issues("Small".into(), 130.0, 180.0, objects);
        assert_eq!(found.len(), 1, "{found:?}");
        assert_eq!((found[0].level, found[0].kind, found[0].object), (IssueLevel::Warning, IssueKind::NarrowSatin, Some(3)));
        assert!(found[0].values[0] > 0.3 && found[0].values[0] < 1.0, "{:?}", found[0].values);

        // Filled, they've pieces of thread too short to hold: said once,
        // however many there are.
        let found = design_issues("Filled".into(), 130.0, 180.0, vec![text(StitchKind::Fill)]);
        let short: Vec<_> = found.iter().filter(|issue| issue.kind == IssueKind::ShortRun).collect();
        assert_eq!(short.len(), 1, "{found:?}");
        assert!(short[0].object == Some(0) && short[0].places >= 2, "{:?}", short[0]);

        // Nothing drawn: nothing to say.
        assert_eq!(design_issues("None".into(), 130.0, 180.0, Vec::new()), vec![]);
    }

    #[test]
    fn the_catalog_of_shapes_is_read_from_the_repository() {
        // The catalog as the app downloads it: in the engine's repository,
        // beside this one.
        let index = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../broidy/shapes/index.json");
        let read = shape_catalog(std::fs::read(index).expect("no catalog beside the app")).expect("the catalog isn't read");
        assert!(read.shapes.len() >= 129, "{} shapes", read.shapes.len());
        assert_eq!(read.groups[0].id, "basic");
        let whale = read.shapes.iter().find(|shape| shape.id == "whale").expect("no whale");
        assert_eq!(whale.group, "animals");
        assert_eq!(catalog_title(whale.titles.clone(), "pt-BR".into()), "Baleia");
        // (In a language the catalog names it in, and in one it doesn't.)
        assert_eq!(catalog_title(whale.titles.clone(), "de".into()), "Wal");
        assert_eq!(catalog_title(whale.titles.clone(), "ja".into()), "Whale");
        assert!(whale.outline.split(' ').count() > 20);
        // The shapes for patches: a shield is a shape as any other; a
        // round badge, an emblem, isn't one the app adds yet.
        let shield = read.shapes.iter().find(|shape| shape.id == "shield-1").expect("no shield");
        assert_eq!(shield.group, "patches");
        assert!(read.groups.iter().any(|group| group.id == "patches"));
        assert!(read.shapes.iter().all(|shape| !shape.outline.is_empty() && !shape.id.starts_with("round-badge")));
        // What isn't a catalog is none.
        assert!(shape_catalog(b"<html>".to_vec()).is_none());
    }

    #[test]
    fn the_ready_shapes_are_the_engines() {
        let ready = ready_shapes();
        assert_eq!((ready.shapes.len(), ready.groups.len()), (119, 11));
        assert_eq!(ready.shapes.iter().filter(|shape| shape.usual).count(), 16);
        assert_eq!(ready.groups[0].id, "basic");
        assert_eq!(catalog_title(ready.groups[9].titles.clone(), "pt-BR".into()), "Manchas");
        // Each in a group there is, named, one line round in its box.
        for shape in &ready.shapes {
            assert!(ready.groups.iter().any(|group| group.id == shape.group), "{}", shape.id);
            assert!(shape.outline.len() >= 6 && shape.outline.len() % 2 == 0, "{}", shape.id);
            assert!(shape.outline.iter().all(|at| at.abs() <= 0.5 + 1e-6), "{}", shape.id);
        }
        let circle = &ready.shapes[0];
        assert!(circle.usual && circle.id == "circle" && circle.group == "basic");
        assert_eq!(catalog_title(circle.titles.clone(), "pt-BR".into()), "Círculo");
        let label = ready.shapes.iter().find(|shape| shape.id == "label-3").expect("no label 3");
        assert!(!label.usual);
        assert_eq!(catalog_title(label.titles.clone(), "en".into()), "Label 3");
        assert_eq!(catalog_title(label.titles.clone(), "pt-BR".into()), "Etiqueta 3");
    }

    #[test]
    fn the_shapes_in_a_file_are_found_by_the_engine() {
        // How much a shape found encloses, of its unit box.
        let area = |outline: &[f64]| {
            let points: Vec<(f64, f64)> = outline.chunks(2).map(|p| (p[0], p[1])).collect();
            let twice: f64 = (0..points.len())
                .map(|i| {
                    let (a, b) = (points[i], points[(i + 1) % points.len()]);
                    a.0 * b.1 - b.0 * a.1
                })
                .sum();
            twice.abs() / 2.0
        };
        // A drawing: a square, and a disc in another color, side by side.
        let drawing = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 200 100'>\
            <rect x='10' y='20' width='60' height='60'/>\
            <g transform='translate(100 0)'><path d='M50 20 a30 30 0 1 0 0.1 0 z' fill='#c22'/></g></svg>";
        let found = shapes_in_file(drawing.as_bytes().to_vec());
        assert_eq!(found.len(), 2);
        let (square, disc) = (&found[0], &found[1]);
        assert!((area(square) - 1.0).abs() < 0.01, "{}", area(square));
        assert!((area(disc) - std::f64::consts::FRAC_PI_4).abs() < 0.02, "{}", area(disc));
        assert!(found.iter().flatten().all(|at| at.abs() <= 0.5 + 1e-6));

        // A picture: a dark bar on white, as a BMP of 60 by 40.
        let (wide, tall) = (60u32, 40u32);
        let row = (wide * 3).div_ceil(4) * 4;
        let mut bmp = b"BM".to_vec();
        for n in [54 + row * tall, 0, 54, 40, wide, tall] {
            bmp.extend(n.to_le_bytes());
        }
        bmp.extend(1u16.to_le_bytes());
        bmp.extend(24u16.to_le_bytes());
        bmp.extend([0u8; 24]);
        for y in (0..tall).rev() {
            for x in 0..wide {
                let dark = (10..50).contains(&x) && (15..25).contains(&y);
                bmp.extend(if dark { [20, 20, 20] } else { [255, 255, 255] });
            }
            bmp.extend(vec![0u8; (row - wide * 3) as usize]);
        }
        let bar = shapes_in_file(bmp);
        assert_eq!(bar.len(), 1);
        assert!((area(&bar[0]) - 0.25).abs() < 0.03, "{}", area(&bar[0]));

        // What's neither: nothing.
        assert!(shapes_in_file(b"not a drawing".to_vec()).is_empty());
        assert!(shapes_in_file(b"<svg xmlns='http://www.w3.org/2000/svg'/>".to_vec()).is_empty());
    }
}
