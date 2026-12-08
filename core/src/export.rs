//! A design written out: as a machine's file, from the stitches as they
//! are; and as an SVG that ZigZag opens, each object in it drawn as it
//! was and named for how it's sewn (ZigZag's own way of keeping a design).

use crate::text::spec_of;
use crate::{Sewn, StitchSettings, UNITS, drawn, ladder_pairs, params_of, path_in, places_in, read_samples};
use zigzag::bezier::{Anchor, BezPath, SubPath};
use zigzag::design::{Block, Design, Run};
use zigzag::document::Document;
use zigzag::geom::{P, Polyline};
use zigzag::params::Params;
use zigzag::svg::Geometry;

/// What the thread does once an object is sewn, on its way to the next
/// (as ZigZag has it, said of the object).
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub enum AfterSewn {
    /// It's cut.
    Trim,
    /// It isn't cut: the needle is carried to the next object without
    /// sewing, a loose thread across the cloth to snip by hand.
    Jump,
    /// It isn't cut: it's sewn straight to the next object, with running
    /// stitches.
    Run,
    /// The machine stops there, though the next object is in the same
    /// thread: a color block of its own from the next on.
    Stop,
}

/// How long the stitches of a run to the next object are, units.
const RUN_TO_NEXT: f64 = 25.0;

/// The needle points of a run from one place to another, between them:
/// neither end.
pub(crate) fn run_between(from: P, to: P) -> Vec<P> {
    let far = from.dist(to);
    let steps = (far / RUN_TO_NEXT).round().max(1.0) as usize;
    (1..steps).map(|k| from + (to - from) * (k as f64 / steps as f64)).collect()
}

/// The needle points of a run sewn from the end of one object (`x0`,
/// `y0`, mm) to the start of the next (`x1`, `y1`), between the two: as
/// they're written to a machine's file where the first is sewn on to the
/// next ([`AfterSewn::Run`]). `f32` pairs, mm.
#[uniffi::export]
pub fn run_to_next(x0: f32, y0: f32, x1: f32, y1: f32) -> Vec<u8> {
    let (from, to) = (P::new(x0 as f64 * UNITS, y0 as f64 * UNITS), P::new(x1 as f64 * UNITS, y1 as f64 * UNITS));
    let mut out = Vec::new();
    for at in run_between(from, to) {
        out.extend_from_slice(&((at.x / UNITS) as f32).to_le_bytes());
        out.extend_from_slice(&((at.y / UNITS) as f32).to_le_bytes());
    }
    out
}

/// An object of a design, to write out: as it was made (a stroke, with
/// the holes in what it goes round; or a column's pairs of points; or a
/// text), how it's sewn, and its stitches as they are.
#[derive(uniffi::Record, Clone, Debug)]
pub struct ExportObject {
    pub name: String,
    /// Its thread, as 0xRRGGBB.
    pub thread: u32,
    pub settings: StitchSettings,
    /// The stroke ([`crate::stitch_stroke`]), where it's one.
    pub samples: Vec<u8>,
    pub exact: bool,
    pub holes: Vec<Vec<u8>>,
    /// A column's pairs of points ([`crate::stitch_column`]), where it's one.
    pub column: Option<Vec<u8>>,
    /// A text ([`crate::stitch_text`]), where it's one: the middle of its
    /// letters at (`x`, `y`) mm, turned `turned` degrees.
    pub text: Option<crate::TextSettings>,
    pub x: f32,
    pub y: f32,
    pub turned: f32,
    /// And turned over, left to right, before that: it reads as in a
    /// mirror.
    pub mirrored: bool,
    /// A photo's picture ([`crate::stitch_photo`]), where it's one:
    /// `samples` are then its frame's four corners.
    pub photo: Option<std::sync::Arc<crate::PhotoPicture>>,
    /// Its stitches.
    pub sewn: Sewn,
    /// What the thread does after it.
    pub after: AfterSewn,
}

/// The stitches of `objects`, in order, as the design a machine's file is
/// written from: a color block for each run of pieces in one thread (and
/// where the machine is to stop). Between the pieces of an object the
/// thread is cut; between one object and the next in its thread, it does
/// what's said of the first ([`AfterSewn`]).
fn design_of(name: &str, objects: &[ExportObject]) -> Design {
    let mut blocks: Vec<Block> = Vec::new();
    // What the object before said of the thread after it.
    let mut after: Option<AfterSewn> = None;
    for object in objects {
        let points = places_in(&object.sewn.points);
        let mut at = 0;
        let mut first = true;
        for piece in &object.sewn.pieces {
            let count = piece.points as usize;
            let Some(pts) = points.get(at..at + count) else { break };
            at += count;
            if count < 2 {
                continue;
            }
            let color = [(piece.thread >> 16) as u8, (piece.thread >> 8) as u8, piece.thread as u8];
            // (Only the first piece of an object is come to from another
            // object: the rest are its own, cut apart.)
            let came = if first { after.take() } else { None };
            first = false;
            let same = blocks.last().is_some_and(|block| block.color == color);
            if piece.stop || !same || came == Some(AfterSewn::Stop) {
                blocks.push(Block { color, runs: Vec::new() });
            }
            let Some(block) = blocks.last_mut() else { continue };
            match (came, block.runs.last_mut()) {
                // Sewn on to it: one run of stitches with what came before.
                (Some(AfterSewn::Run), Some(run)) => {
                    if let (Some(&from), Some(&to)) = (run.pts.last(), pts.first()) {
                        run.pts.extend(run_between(from, to));
                    }
                    run.pts.extend_from_slice(pts);
                }
                // Carried to it: a run of its own, the thread not cut.
                (Some(AfterSewn::Jump), Some(_)) => block.runs.push(Run { pts: pts.to_vec(), trim_before: false }),
                _ => block.runs.push(Run { pts: pts.to_vec(), trim_before: true }),
            }
        }
        if !first {
            after = Some(object.after);
        }
    }
    Design { name: name.to_string(), blocks, ..Design::default() }
}

/// A design as a machine's file: `format` is its extension (`pes`, `dst`,
/// `exp`, `jef`, `vp3`, `pec`; or `inf`, the thread colors a BERNINA
/// reads beside an `exp`). Nothing, of a format there isn't, or of a
/// design with no stitches.
#[uniffi::export]
pub fn export_machine(name: String, objects: Vec<ExportObject>, format: String) -> Vec<u8> {
    let design = design_of(&name, &objects);
    if design.blocks.is_empty() {
        return Vec::new();
    }
    match format.to_ascii_lowercase().as_str() {
        "inf" => zigzag::formats::more::write_inf(&design),
        ext => zigzag::formats::write_format(&design, ext).unwrap_or_default(),
    }
}

/// Lines as a path of corners.
fn path_of(lines: &[(Polyline, bool)]) -> BezPath {
    lines
        .iter()
        .filter(|(line, _)| line.len() >= 2)
        .map(|(line, closed)| SubPath { anchors: line.iter().map(|&p| Anchor::corner(p)).collect(), closed: *closed })
        .collect()
}

/// Twice what a ring goes round, signed by which way round it goes.
fn turn(ring: &[P]) -> f64 {
    (0..ring.len()).map(|k| zigzag::geom::cross(ring[k], ring[(k + 1) % ring.len()])).sum()
}

/// What's asked of how an object is sewn, over what the document gave it
/// as it was added (its kind, a column's rails).
fn settle(was: &Params, asked: Params) -> Params {
    Params {
        kind: asked.kind.or(was.kind),
        len: asked.len.or(was.len),
        width: asked.width.or(was.width),
        spacing: asked.spacing.or(was.spacing),
        angle: asked.angle.or(was.angle),
        fade: asked.fade.or(was.fade),
        pull: asked.pull.or(was.pull),
        underlay_inset: asked.underlay_inset.or(was.underlay_inset),
        repeats: asked.repeats.or(was.repeats),
        spiral: asked.spiral.or(was.spiral),
        style: asked.style.or(was.style),
        short_stitches: asked.short_stitches.or(was.short_stitches),
        even: asked.even.or(was.even),
        lean: asked.lean.or(was.lean),
        split: asked.split.or(was.split),
        cell: asked.cell.or(was.cell),
        satin_underlay: asked.satin_underlay.or(was.satin_underlay),
        fill_underlay: asked.fill_underlay.or(was.fill_underlay),
        underlay: asked.underlay.or(was.underlay),
        rails: asked.rails.or(was.rails),
        motif: asked.motif.or(was.motif.clone()),
        tile: asked.tile.or(was.tile),
        layout: asked.layout.or(was.layout),
        contrast: asked.contrast.or(was.contrast),
        dark: asked.dark.or(was.dark),
        no_background: asked.no_background.or(was.no_background),
        tolerance: asked.tolerance.or(was.tolerance),
        ..was.clone()
    }
}

/// A design as an SVG that ZigZag opens: its hoop `hoop_w` by `hoop_h`
/// mm, and each object drawn as it was made (its outline, its line, its
/// column, its text) and named for how it's sewn, so it's sewn there as
/// it is here. In the order they're sewn. Nothing, where it can't be
/// written.
#[uniffi::export]
pub fn export_svg(name: String, hoop_w: f64, hoop_h: f64, objects: Vec<ExportObject>) -> String {
    let (w, h) = (hoop_w.clamp(10.0, 2000.0), hoop_h.clamp(10.0, 2000.0));
    let blank = format!(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"{w}mm\" height=\"{h}mm\" viewBox=\"{} {} {w} {h}\">\n</svg>\n",
        -w / 2.0,
        -h / 2.0
    );
    let Ok(mut document) = Document::from_svg(&blank, &name, None) else {
        return String::new();
    };
    document.settings.hoop = (w, h);
    // The middle of the hoop is the canvas's (0, 0), where its viewBox
    // puts it (as in a new document of ZigZag's): what's on the hoop is
    // written where any other program shows it on the canvas too.
    document.offset = P::new((w / 2.0 * UNITS).round(), (h / 2.0 * UNITS).round());
    for object in &objects {
        let color = [(object.thread >> 16) as u8, (object.thread >> 8) as u8, object.thread as u8];
        let asked = params_of(&object.settings);
        let kind = asked.kind.unwrap_or(zigzag::params::Kind::Run);
        let added = if let Some(text) = &object.text {
            // A text: set where it is, turned over about its middle if
            // it is, and turned about it.
            let (spec, middle) = spec_of(text, kind, P::new(object.x as f64, object.y as f64), object.mirrored, color);
            document.add_lettering(&spec, (middle.x, middle.y)).ok().inspect(|&index| {
                let turned = if text.path.is_none() { (object.turned as f64).to_radians() } else { 0.0 };
                if object.mirrored || turned.abs() > 1e-6 {
                    let (sin, cos) = turned.sin_cos();
                    let (cx, cy) = (middle.x * UNITS, middle.y * UNITS);
                    // (Across first, then round: x' = a x + c y + e.)
                    let over = if object.mirrored { -1.0 } else { 1.0 };
                    let (a, b, c, d) = (cos * over, sin * over, -sin, cos);
                    let about = [a, b, c, d, cx - a * cx - c * cy, cy - b * cx - d * cy];
                    let _ = document.transform(&[index], about);
                }
            })
        } else if let Some(picture) = &object.photo {
            // A photo: its frame as large as it is, about the middle, and
            // then put where its corners are (moved, turned, stretched or
            // turned over).
            match read_samples(&object.samples).iter().map(|sample| sample.p).collect::<Vec<P>>()[..] {
                [corner, across, _, down] => {
                    let (top, left) = (across - corner, down - corner);
                    let (w, h) = (top.len(), left.len());
                    document.add_photo(picture.source(), (w / UNITS, h / UNITS), (0.0, 0.0), &asked, color).ok().and_then(|index| {
                        let middle = corner + (top + left) * 0.5;
                        let to = [top.x / w, top.y / w, left.x / h, left.y / h, middle.x, middle.y];
                        document.transform(&[index], to).ok().map(|()| index)
                    })
                }
                _ => None,
            }
        } else if let Some(pairs) = object.column.as_deref().filter(|_| object.settings.kind == crate::StitchKind::Satin) {
            document.add_column(&ladder_pairs(pairs), color).ok()
        } else {
            let holes: Vec<Polyline> = object.holes.iter().map(|hole| places_in(hole)).filter(|hole| hole.len() >= 3).collect();
            drawn(&read_samples(&object.samples), &object.settings, object.exact, &holes).and_then(|(geometry, _, _)| {
                let (path, across) = match geometry {
                    Geometry::Fill { mut rings, .. } => {
                        // (Each hole the other way round from the outline:
                        // not filled, however the SVG is read.)
                        let way = rings.first().map_or(0.0, |ring| turn(ring));
                        for hole in rings.iter_mut().skip(1) {
                            if turn(hole) * way > 0.0 {
                                hole.reverse();
                            }
                        }
                        (path_of(&rings.into_iter().map(|ring| (ring, true)).collect::<Vec<_>>()), 0.5)
                    }
                    Geometry::Stroke { lines, width } => (path_of(&lines), width / UNITS),
                };
                document.add_drawing_stroke(&path, color, kind, across).ok()
            })
        };
        // The same object again, wherever it is in the document now.
        let Some(uid) = added.and_then(|index| document.shapes.get(index)).map(|shape| shape.uid) else {
            continue;
        };
        let Some(index) = document.shapes.iter().position(|shape| shape.uid == uid) else {
            continue;
        };
        let mut params = settle(&document.shapes[index].params, asked);
        params.guide = document.shapes[index].params.guide.clone();
        document.shapes[index].params = params;
        // A fill's direction line, where it is on the cloth; its angle as
        // it's set.
        if let Some(line) = object.settings.guide.as_deref().filter(|line| line.len() >= 48 && object.text.is_none()) {
            let angle = document.shapes[index].params.angle;
            zigzag::design::set_fill_line(&mut document.shapes[index], Some(&path_in(line, false)));
            document.shapes[index].params.angle = angle;
        }
        // What the thread does after it, as ZigZag says it of an object.
        let said = &mut document.shapes[index].params;
        (said.trim, said.join, said.stop) = match object.after {
            AfterSewn::Trim => (Some(true), None, None),
            AfterSewn::Jump => (None, Some(zigzag::params::Join::Jump), None),
            AfterSewn::Run => (None, Some(zigzag::params::Join::Run), None),
            AfterSewn::Stop => (None, None, Some(true)),
        };
        document.shapes[index].color = color;
        // (A name that says how it's sewn isn't one the document takes:
        // it keeps the one it gave it.)
        let _ = document.rename(index, &object.name);
    }
    document.to_svg().unwrap_or_default()
}
