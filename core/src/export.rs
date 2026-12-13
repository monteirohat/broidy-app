//! A design written out: as a machine's file, from the stitches as they
//! are; and as an SVG, the engine's own way of keeping a design, each
//! object in it drawn as it was and saying how it's sewn.

use crate::curve::{places_in, places_out};
use crate::text::{lettered, placed};
use crate::{KeptReference, Sewn, StitchKind, StitchSettings, color_of, column, drawn, holes_in, ladder_pairs, planned, read_samples};
use broidy_engine::formats::{self, Format};
use broidy_engine::geom::{Path, Point, Subpath, pt};
use broidy_engine::model::{Carry, Design, Hoop, Lock, Object, ObjectId, Stitch};
use broidy_engine::plan::{ColorBlock, Run, Span, StitchPlan};
use broidy_engine::stitch::Layer;

/// What the thread does once an object is sewn, on its way to the next
/// (said of the object).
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

/// How long the stitches of a run to the next object are, mm.
const RUN_TO_NEXT: f64 = 2.5;

/// The needle points of a run from one place to another, between them:
/// neither end.
pub(crate) fn run_between(from: Point, to: Point) -> Vec<Point> {
    let far = from.distance(to);
    let steps = (far / RUN_TO_NEXT).round().max(1.0) as usize;
    (1..steps).map(|k| from + (to - from) * (k as f64 / steps as f64)).collect()
}

/// The needle points of a run sewn from the end of one object (`x0`,
/// `y0`, mm) to the start of the next (`x1`, `y1`), between the two: as
/// they're written to a machine's file where the first is sewn on to the
/// next ([`AfterSewn::Run`]). `f32` pairs, mm.
#[uniffi::export]
pub fn run_to_next(x0: f32, y0: f32, x1: f32, y1: f32) -> Vec<u8> {
    places_out(&run_between(pt(x0 as f64, y0 as f64), pt(x1 as f64, y1 as f64)))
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

/// The stitches of `objects`, in order, as what a machine's file is
/// written from: a color block for each run of pieces in one thread (and
/// where the machine is to stop). Between the pieces of an object the
/// thread is cut; between one object and the next in its thread, it does
/// what's said of the first ([`AfterSewn`]).
fn plan_of(name: &str, objects: &[ExportObject]) -> StitchPlan {
    plan_with(name, objects, &|index| ObjectId(index as u64 + 1))
}

/// [`plan_of`], with what each object (by where it comes among them) is
/// called in it.
pub(crate) fn plan_with(name: &str, objects: &[ExportObject], id: &dyn Fn(usize) -> ObjectId) -> StitchPlan {
    let mut blocks: Vec<ColorBlock> = Vec::new();
    // What the object before said of the thread after it.
    let mut after: Option<AfterSewn> = None;
    for (index, object) in objects.iter().enumerate() {
        let points = places_in(&object.sewn.points);
        let whose = |start: usize| Span { start, object: id(index), layer: Layer::Top };
        let mut at = 0;
        let mut first = true;
        for piece in &object.sewn.pieces {
            let count = piece.points as usize;
            let Some(pts) = points.get(at..at + count) else { break };
            at += count;
            if count < 2 {
                continue;
            }
            let color = color_of(piece.thread);
            // (Only the first piece of an object is come to from another
            // object: the rest are its own, cut apart.)
            let came = if first { after.take() } else { None };
            first = false;
            let same = blocks.last().is_some_and(|block| block.color == color);
            if piece.stop || !same || came == Some(AfterSewn::Stop) {
                // (In the same thread, the machine is stopped for it.)
                // (And asked for, it's a stop before another thread too.)
                let stop_asked = !blocks.is_empty() && (piece.stop || came == Some(AfterSewn::Stop));
                blocks.push(ColorBlock { color, spool: None, stop_before: same, stop_asked, runs: Vec::new() });
            }
            let Some(block) = blocks.last_mut() else { continue };
            match (came, block.runs.last_mut()) {
                // Sewn on to it: one run of stitches with what came before.
                (Some(AfterSewn::Run), Some(run)) => {
                    if let (Some(&from), Some(&to)) = (run.points.last(), pts.first()) {
                        run.points.extend(run_between(from, to));
                    }
                    run.spans.push(whose(run.points.len()));
                    run.points.extend_from_slice(pts);
                }
                // Carried to it: a run of its own, the thread not cut.
                (Some(AfterSewn::Jump), Some(_)) => {
                    block.runs.push(Run { points: pts.to_vec(), spans: vec![whose(0)], carried: true });
                }
                _ => block.runs.push(Run { points: pts.to_vec(), spans: vec![whose(0)], carried: false }),
            }
        }
        if !first {
            after = Some(object.after);
        }
    }
    StitchPlan { name: name.to_string(), blocks, notes: Vec::new() }
}

/// A design as a machine's file: `format` is its extension (`pes`, `dst`,
/// `exp`, `jef`, `vp3`, `pec`; or `inf`, the thread colors a BERNINA
/// reads beside an `exp`). Nothing, of a format there isn't, of a
/// design with no stitches, or of one the format can't hold (more
/// threads than its file lists).
#[uniffi::export]
pub fn export_machine(name: String, objects: Vec<ExportObject>, format: String) -> Vec<u8> {
    let plan = plan_of(&name, &objects);
    if plan.blocks.is_empty() {
        return Vec::new();
    }
    match format.to_ascii_lowercase().as_str() {
        "inf" => formats::inf::write(&formats::inf::threads(&plan, None)),
        "pes" | "dst" | "exp" | "jef" | "vp3" | "pec" => match Format::from_extension(&format) {
            Some(format) => formats::write(&plan, format, Lock::default()).unwrap_or_default(),
            None => Vec::new(),
        },
        _ => Vec::new(),
    }
}

/// An object of a design as the engine keeps one: drawn as it was made
/// (its outline, its line, its column, its text, its photo's frame) and
/// sewn as it's set. A photo's picture goes into `design` with it. None,
/// of nothing drawn.
fn object_of(object: &ExportObject, design: &mut Design) -> Option<Object> {
    let thread = color_of(object.thread);
    if let Some(text) = &object.text {
        // A text: set where it is, turned over about its middle if it
        // is, and turned about it.
        let (mut lettered, middle) = lettered(text, &object.settings, pt(object.x as f64, object.y as f64), object.mirrored, thread)?;
        lettered.transform(placed(text, middle, object.turned as f64, object.mirrored));
        return Some(lettered);
    }
    if let Some(picture) = &object.photo {
        // A photo: its picture, and its frame where its corners are.
        let corners: Vec<Point> = read_samples(&object.samples).iter().map(|sample| sample.p).collect();
        let (_, mut photo) = picture.framed(&corners, &object.settings, thread)?;
        let id = design.add_image(object.name.clone(), picture.file().to_vec());
        if let Stitch::Photo(of) = &mut photo.stitch {
            of.image = id;
        }
        return Some(photo);
    }
    if object.settings.kind == StitchKind::Satin
        && let Some(pairs) = object.column.as_deref()
    {
        return column(&ladder_pairs(pairs), &object.settings, thread);
    }
    let drawn = drawn(&read_samples(&object.samples), &object.settings, object.exact, &holes_in(&object.holes), thread)?;
    if matches!(object.settings.kind, StitchKind::Border | StitchKind::Sashiko) {
        // Its needle points, put where they are: sewn by hand, each
        // where it is, whatever reads the drawing.
        let mut lines = Path::new();
        for piece in planned(drawn) {
            lines.subpaths.extend(Subpath::polyline(&piece.pts, false));
        }
        return (!lines.is_empty()).then(|| Object::new(lines, Stitch::Manual, thread));
    }
    Some(drawn)
}

/// A design as an SVG, the engine's own way of keeping one: its hoop
/// `hoop_w` by `hoop_h` mm, and each object drawn as it was made (its
/// outline, its line, its column, its text) and saying how it's sewn, so
/// it's sewn from the drawing as it is here. In the order they're sewn.
/// Under them, `references`: the pictures laid on its cloth to draw over,
/// which aren't sewn. Nothing, where it can't be written.
#[uniffi::export]
pub fn export_svg(name: String, hoop_w: f64, hoop_h: f64, objects: Vec<ExportObject>, references: Vec<KeptReference>) -> String {
    let (w, h) = (hoop_w.clamp(10.0, 2000.0), hoop_h.clamp(10.0, 2000.0));
    let mut design = Design::new(name);
    design.hoop = Hoop::new(w, h);
    crate::reference::lay(&references, &mut design);
    for object in &objects {
        if let Some(drawn) = kept_object(object, &mut design) {
            design.add(drawn);
        }
    }
    broidy_engine::io::design_to_svg(&design)
}

/// An object as a design of the engine's keeps it: drawn as it was made,
/// called what it's called, in its thread, and saying what the thread
/// does after it. (A photo's picture goes into `design` with it.) None,
/// of nothing drawn.
pub(crate) fn kept_object(object: &ExportObject, design: &mut Design) -> Option<Object> {
    let mut drawn = object_of(object, design)?;
    drawn.name = object.name.clone();
    drawn.thread = color_of(object.thread);
    // (Where it's sewn from is the planner's to say, of a design.)
    drawn.start = None;
    // What the thread does after it.
    match object.after {
        AfterSewn::Trim => drawn.trim_after = true,
        AfterSewn::Jump => drawn.carry_after = Some(Carry::Jump),
        AfterSewn::Run => drawn.carry_after = Some(Carry::Run),
        AfterSewn::Stop => drawn.stop_after = true,
    }
    Some(drawn)
}
