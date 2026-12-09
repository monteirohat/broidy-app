//! Lettering: text set in a font and sewn. The engine sets it (straight,
//! on an arc or along a path), and its letters are sewn as any shape's
//! are.

use crate::curve::{knots_in, path_in, places_out, subpath_of};
use crate::{Piece, StitchKind, StitchSettings, area_stitch, color_of, planned, run_of, satin_of, sewn_of};
use broidy_engine::geom::{FLATTEN_TOLERANCE, FillRule, Path, Point, Rect, Transform, polyline, pt};
use broidy_engine::model::{
    Align, Baseline, BlanketStitch, BorderStitch, Color, Kern, Lettering, Object, RunStitch, SatinColumn, SatinStitch,
    Stitch,
};
use broidy_engine::text::{self, Fonts};
use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};

/// Where the lines of a text line up.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum TextAlign {
    Left,
    Center,
    Right,
}

/// More or less room before one character of a text than its font gives
/// it: the character (counted from the first, newlines too) and the room,
/// mm.
#[derive(uniffi::Record, Clone, Copy, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct TextKern {
    pub at: u32,
    #[serde(deserialize_with = "crate::kept::number")]
    pub mm: f64,
}

/// A text and how it's set.
#[derive(uniffi::Record, Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct TextSettings {
    /// The text; newlines make lines.
    pub text: String,
    /// The font's family.
    pub font: String,
    /// The height of capital letters, mm.
    #[serde(deserialize_with = "crate::kept::number")]
    pub size_mm: f64,
    /// More room between letters, mm (less, below none).
    #[serde(deserialize_with = "crate::kept::number")]
    pub spacing_mm: f64,
    pub bold: bool,
    pub italic: bool,
    /// How far apart lines are, as so many times the letters' height.
    #[serde(deserialize_with = "crate::kept::number")]
    pub leading: f64,
    pub align: TextAlign,
    /// How wide and how tall the letters are stretched, percent.
    #[serde(deserialize_with = "crate::kept::number")]
    pub h_scale: f64,
    #[serde(deserialize_with = "crate::kept::number")]
    pub v_scale: f64,
    /// The radius of the arc the text is on, mm: over the top of it, more
    /// than none; under the bottom, less; none, straight.
    #[serde(deserialize_with = "crate::kept::number")]
    pub arc_mm: f64,
    /// The path the text is on instead, as a path's points
    /// ([`crate::fit_path`]) where they are on the cloth, and whether it
    /// goes back to its first.
    pub path: Option<Vec<u8>>,
    pub path_closed: bool,
    /// Where along the path the text's room starts and ends, 0 to 1 (no
    /// end: it's where the text is aligned to), and whether the letters
    /// are on the other side of it.
    #[serde(deserialize_with = "crate::kept::number")]
    pub path_start: f64,
    pub path_end: Option<f64>,
    pub path_flip: bool,
    pub kern: Vec<TextKern>,
}

/// The fonts there are to set text in: the system's, and the ones given
/// with [`use_text_fonts`]. (Found once: finding the system's takes a
/// moment.)
fn shelf() -> &'static Mutex<Fonts> {
    static FONTS: OnceLock<Mutex<Fonts>> = OnceLock::new();
    FONTS.get_or_init(|| {
        let mut fonts = Fonts::new();
        fonts.add_system();
        Mutex::new(fonts)
    })
}

/// The fonts, as they are now.
pub(crate) fn fonts() -> Fonts {
    shelf().lock().unwrap_or_else(|e| e.into_inner()).clone()
}

/// The families of the fonts there are to set text in, in order: the
/// system's, and the ones given with [`use_text_fonts`].
#[uniffi::export]
pub fn text_fonts() -> Vec<String> {
    let mut families = fonts().families();
    families.sort_by_key(|family| family.to_lowercase());
    families.dedup();
    families
}

/// The plain fonts liked for lettering, the best first.
const LIKED: [&str; 7] = ["Poppins", "Inter", "Arial", "Helvetica", "Liberation Sans", "DejaVu Sans", "FreeSans"];

/// A plain font for lettering, whatever fonts there are.
#[uniffi::export]
pub fn text_font() -> String {
    let families = text_fonts();
    LIKED
        .into_iter()
        .find_map(|liked| families.iter().find(|family| family.eq_ignore_ascii_case(liked)).cloned())
        .or_else(|| families.into_iter().next())
        .unwrap_or_else(|| "sans-serif".to_string())
}

/// Has lettering use the font files in `folder` too (the ones the app
/// comes with), with the system's.
#[uniffi::export]
pub fn use_text_fonts(folder: String) {
    shelf().lock().unwrap_or_else(|e| e.into_inner()).add_folder(folder);
}

/// The font a text is set in: the one it names, as the fonts have it;
/// or, where there's none by that name (or none named), the plain one.
fn family_of(named: &str, fonts: &Fonts) -> String {
    fonts
        .families()
        .into_iter()
        .find(|family| family.eq_ignore_ascii_case(named))
        .unwrap_or_else(text_font)
}

/// How tall a font's capital letters are for its size: a text is set by
/// the height of its capitals, and the engine by the size of its font.
pub(crate) fn capitals(family: &str, fonts: &Fonts) -> f64 {
    /// What most fonts' are, for one with no capital H to measure.
    const USUAL: f64 = 0.7;
    static KNOWN: OnceLock<Mutex<HashMap<String, f64>>> = OnceLock::new();
    let known = KNOWN.get_or_init(Default::default);
    if let Some(&tall) = known.lock().unwrap_or_else(|e| e.into_inner()).get(family) {
        return tall;
    }
    let tall = text::outline(&Lettering::new("H", family, 100.0), fonts)
        .ok()
        .map(|outline| outline.tight_bounds())
        .filter(|bounds| !bounds.is_empty() && bounds.height() > 1.0)
        .map_or(USUAL, |bounds| bounds.height() / 100.0);
    known.lock().unwrap_or_else(|e| e.into_inner()).insert(family.to_string(), tall);
    tall
}

/// A text sewn in `thread`, the middle of its letters at (`x`, `y`) mm
/// and turned `turned` degrees about there (the way a clock's hands go);
/// on a path, where the path is. `mirrored`: turned over, left to right,
/// before it's turned, so it reads as in a mirror (on a path, it's the
/// path's own middle it's turned over about: the path given is the one
/// the mirrored text lies on). `settings`: how its letters are sewn, as
/// a stroke's are ([`crate::stitch_stroke`]). Nothing, of no text, or of
/// a font with none of its letters.
#[uniffi::export]
pub fn stitch_text(
    text: TextSettings,
    settings: StitchSettings,
    x: f32,
    y: f32,
    turned: f32,
    mirrored: bool,
    thread: u32,
) -> crate::Sewn {
    sewn_of(set(&text, &settings, pt(x as f64, y as f64), turned as f64, mirrored, color_of(thread)))
}

/// The letters of a text as they're drawn, not sewn: their outlines, or
/// (of a font drawn in single lines) their lines.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct TextOutline {
    /// Each a line of places, `f32` pairs (x mm, y mm): the outlines go
    /// back to their first.
    pub lines: Vec<Vec<u8>>,
    /// They're outlines, of what's filled between them; not, lines.
    pub filled: bool,
    /// Filled where a line from there crosses them an odd number of
    /// times; not, where they wind round.
    pub even_odd: bool,
}

/// The letters of a text set as [`stitch_text`] sets it, as shapes.
#[uniffi::export]
pub fn text_outline(text: TextSettings, x: f32, y: f32, turned: f32, mirrored: bool) -> TextOutline {
    let plain = StitchSettings { kind: StitchKind::Fill, ..crate::unset() };
    let Some((object, middle)) = lettered(&text, &plain, pt(x as f64, y as f64), mirrored, Color::BLACK) else {
        return TextOutline { lines: Vec::new(), filled: true, even_odd: false };
    };
    let put = placed(&text, middle, turned as f64, mirrored);
    let lines = object.path.flatten(FLATTEN_TOLERANCE);
    // (A font drawn in single lines is sewn along them: nothing's filled.)
    let filled = !matches!(object.stitch, Stitch::Run(_));
    TextOutline {
        lines: lines
            .iter()
            .map(|line| {
                let whole = if line.closed && !filled { polyline::closed(&line.points) } else { line.points.clone() };
                places_out(&whole.iter().map(|&at| put.apply(at)).collect::<Vec<Point>>())
            })
            .collect(),
        filled,
        even_odd: filled && object.fill_rule == FillRule::EvenOdd,
    }
}

/// How a text set about `middle` is put where it is: turned over, left to
/// right, about its middle first (`mirrored`), then turned about it. (On
/// a path it isn't turned: it's where the path is.)
pub(crate) fn placed(text: &TextSettings, middle: Point, turned: f64, mirrored: bool) -> Transform {
    let turned = if text.path.is_none() { turned } else { 0.0 };
    let over = if mirrored { Transform::scale(-1.0, 1.0) } else { Transform::IDENTITY };
    over.then(Transform::rotate(turned.to_radians())).about(middle)
}

fn set(text: &TextSettings, s: &StitchSettings, at: Point, turned: f64, mirrored: bool, thread: Color) -> Vec<Piece> {
    let Some((object, middle)) = lettered(text, s, at, mirrored, thread) else {
        return Vec::new();
    };
    // Sewn as it's set, and its stitches put where it is: turned over,
    // it's the same text stitch for stitch across its middle.
    let mut pieces = planned(object);
    let put = placed(text, middle, turned, mirrored);
    if put != Transform::IDENTITY {
        for piece in &mut pieces {
            for q in &mut piece.pts {
                *q = put.apply(*q);
            }
        }
    }
    pieces
}

/// How wide the satin along a single-line font's lines is, mm: as thin
/// as a satin is sewn.
const LINE_SATIN_MM: f64 = crate::MIN_SATIN_MM;

/// How the letters of a text are sewn, as `s` says: `lines`, they're a
/// font's single lines, sewn along as a stroke is (and what sews an area
/// is a running stitch along them).
fn letters_stitch(s: &StitchSettings, lines: Option<&RunStitch>, thread: Color) -> Option<Stitch> {
    if let Some(run) = lines {
        let asked = run_of(s);
        return Some(match s.kind {
            StitchKind::Satin => Stitch::Satin(satin_of(s, LINE_SATIN_MM)),
            StitchKind::Blanket => Stitch::Blanket(BlanketStitch {
                spacing: s.spacing_mm.map(|v| v.clamp(0.15, 12.0)),
                width: s.width_mm.map(|v| v.clamp(0.5, crate::MAX_SATIN_MM)),
                flip: false,
            }),
            // A stitch at each corner of each line.
            StitchKind::Manual | StitchKind::Border => Stitch::Manual,
            StitchKind::Photo => return None,
            _ => Stitch::Run(RunStitch {
                length: asked.length,
                passes: asked.passes,
                ..run.clone()
            }),
        });
    }
    Some(match s.kind {
        StitchKind::Running => Stitch::Run(run_of(s)),
        // Across each stroke of a letter, however wide it is there.
        StitchKind::Satin => Stitch::Satin(SatinStitch {
            column: SatinColumn::Auto,
            ..satin_of(s, crate::SATIN_MM)
        }),
        StitchKind::Blanket => Stitch::Blanket(BlanketStitch {
            spacing: s.spacing_mm.map(|v| v.clamp(0.15, 12.0)),
            width: s.width_mm.map(|v| v.clamp(0.5, crate::MAX_SATIN_MM)),
            flip: false,
        }),
        StitchKind::Manual => Stitch::Manual,
        StitchKind::Border => Stitch::Border(BorderStitch {
            length: s.length_mm,
            passes: s.passes.unwrap_or(BorderStitch::default().passes),
        }),
        StitchKind::Photo => return None,
        _ => area_stitch(s, thread),
    })
}

/// The text as the object the engine sews: set about `at` (mm), neither
/// turned nor turned over yet; and the middle it's set about, mm, which
/// is what it's turned and turned over about: `at`, or, on a path, the
/// middle of the path. `mirrored`: what's set is to be turned over, left
/// to right, about there; so a path is turned over the same way here,
/// and the text turned over lies on the path as it was given.
pub(crate) fn lettered(text: &TextSettings, s: &StitchSettings, at: Point, mirrored: bool, thread: Color) -> Option<(Object, Point)> {
    if text.text.trim().is_empty() {
        return None;
    }
    let fonts = fonts();
    let family = family_of(&text.font, &fonts);
    let tall = capitals(&family, &fonts);
    let mut lettering = Lettering::new(text.text.clone(), family, text.size_mm.clamp(1.0, 200.0) / tall);
    lettering.letter_spacing = text.spacing_mm.clamp(-5.0, 20.0);
    lettering.line_spacing = text.leading.clamp(0.5, 5.0) * tall;
    lettering.align = match text.align {
        TextAlign::Left => Align::Start,
        TextAlign::Center => Align::Middle,
        TextAlign::Right => Align::End,
    };
    (lettering.bold, lettering.italic) = (text.bold, text.italic);
    lettering.stretch = (text.h_scale.clamp(10.0, 1000.0) / 100.0, text.v_scale.clamp(10.0, 1000.0) / 100.0);
    lettering.kerning = text.kern.iter().map(|kern| Kern { at: kern.at as usize, by: kern.mm }).collect();
    // On a path, the text is where the path is: the path's middle is
    // what it's set about.
    let mut middle = None;
    if let Some(points) = text.path.as_deref().filter(|points| points.len() >= 48) {
        let mut knots = knots_in(points);
        let center = path_in(points, text.path_closed).map(|path| Path { subpaths: vec![path] }.tight_bounds().center())?;
        if mirrored {
            let over = |q: Point| pt(2.0 * center.x - q.x, q.y);
            for knot in &mut knots {
                (knot.p, knot.h_in, knot.h_out) = (over(knot.p), over(knot.h_in), over(knot.h_out));
            }
        }
        // The room along the path the text is aligned in: from its
        // start to its end (round a closed path, on past where it
        // closes); with no end (or, on an open path, one that isn't
        // past the start), the start is where it's aligned to.
        let from = text.path_start.clamp(0.0, 1.0);
        let room = text.path_end.map(|end| end.clamp(0.0, 1.0) - from).map_or(0.0, |room| {
            if text.path_closed { room.rem_euclid(1.0) } else { room.max(0.0) }
        });
        let to = match text.align {
            TextAlign::Left => from,
            TextAlign::Center => from + room / 2.0,
            TextAlign::Right => from + room,
        };
        let to = if text.path_closed { to.rem_euclid(1.0) } else { to };
        // (The other side of the path is the path gone along the other
        // way: the engine measures from where it was drawn from.)
        lettering.baseline = Baseline::Along {
            line: Path { subpaths: vec![subpath_of(&knots, text.path_closed)?] },
            start: if text.path_flip { 1.0 - to } else { to },
            end: None,
            flip: text.path_flip,
        };
        middle = Some(center);
    } else if text.arc_mm.abs() > 1e-9 {
        lettering.baseline = Baseline::Arc { radius: text.arc_mm };
    }
    let mut object = text::object(lettering, &fonts, thread).ok()?;
    let bounds: Rect = object.path.tight_bounds();
    if object.path.is_empty() || bounds.is_empty() {
        return None;
    }
    // Off a path, the middle of its letters is where it's put.
    let middle = match middle {
        Some(middle) => middle,
        None => {
            object.transform(Transform::translate(at - bounds.center()));
            at
        }
    };
    let lines = match &object.stitch {
        Stitch::Run(run) => Some(run.clone()),
        _ => None,
    };
    object.stitch = letters_stitch(s, lines.as_ref(), thread)?;
    Some((object, middle))
}
