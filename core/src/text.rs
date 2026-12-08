//! Lettering: text set in a font and sewn. The engine sets it as ZigZag
//! does a lettering object of one of its documents (straight, on an arc
//! or along a path), and its letters are sewn as any shape's are.

use crate::{Piece, StitchSettings, UNITS, params_of, path_in, pieces_of};
use zigzag::document::{Align, Document, TextSpec};
use zigzag::geom::P;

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

/// The families of the fonts there are to set text in, in order: the
/// system's, and the ones given with [`use_text_fonts`].
#[uniffi::export]
pub fn text_fonts() -> Vec<String> {
    zigzag::document::font_families()
}

/// A plain font for lettering, whatever fonts there are.
#[uniffi::export]
pub fn text_font() -> String {
    zigzag::document::default_font()
}

/// Has lettering use the font files in `folder` too (the ones the app
/// comes with), with the system's.
#[uniffi::export]
pub fn use_text_fonts(folder: String) {
    zigzag::svg::use_fonts(zigzag::svg::font_files(std::path::Path::new(&folder)));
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
    let rgb = [(thread >> 16) as u8, (thread >> 8) as u8, thread as u8];
    let mut sewn = crate::Sewn { points: Vec::new(), pieces: Vec::new() };
    for piece in set(&text, &settings, P::new(x as f64, y as f64), turned as f64, mirrored, rgb) {
        crate::keep(&mut sewn, piece);
    }
    sewn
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
    let none = TextOutline { lines: Vec::new(), filled: true, even_odd: false };
    let at = P::new(x as f64, y as f64);
    let plain = StitchSettings { kind: crate::StitchKind::Fill, ..crate::unset() };
    let Some((shape, middle)) = shape_of(&text, &plain, at, mirrored, [0, 0, 0]) else {
        return none;
    };
    let about = P::new(middle.x * UNITS, middle.y * UNITS);
    let (sin, cos) = if text.path.is_none() { (turned as f64).to_radians().sin_cos() } else { (0.0, 1.0) };
    let out = |line: &Vec<P>| {
        let mut bytes = Vec::with_capacity(line.len() * 8);
        for q in line {
            let mut d = *q - about;
            if mirrored {
                d.x = -d.x;
            }
            let q = about + P::new(d.x * cos - d.y * sin, d.x * sin + d.y * cos);
            bytes.extend_from_slice(&((q.x / UNITS) as f32).to_le_bytes());
            bytes.extend_from_slice(&((q.y / UNITS) as f32).to_le_bytes());
        }
        bytes
    };
    match &shape.geometry {
        zigzag::svg::Geometry::Fill { rings, rule } => TextOutline {
            lines: rings.iter().map(out).collect(),
            filled: true,
            even_odd: *rule == zigzag::geom::FillRule::EvenOdd,
        },
        zigzag::svg::Geometry::Stroke { lines, .. } => TextOutline {
            lines: lines.iter().map(|(line, _)| out(line)).collect(),
            filled: false,
            even_odd: false,
        },
        #[allow(unreachable_patterns)]
        _ => none,
    }
}

fn set(text: &TextSettings, s: &StitchSettings, at: P, turned: f64, mirrored: bool, thread: [u8; 3]) -> Vec<Piece> {
    let Some((shape, middle)) = shape_of(text, s, at, mirrored, thread) else {
        return Vec::new();
    };
    let mut pieces = pieces_of(&[shape]);
    let turned = if text.path.is_none() { turned } else { 0.0 };
    if mirrored || turned.abs() > 1e-6 {
        // Turned over about its middle first, then turned about it.
        let about = P::new(middle.x * UNITS, middle.y * UNITS);
        let (sin, cos) = turned.to_radians().sin_cos();
        for piece in &mut pieces {
            for q in &mut piece.pts {
                let mut d = *q - about;
                if mirrored {
                    d.x = -d.x;
                }
                *q = about + P::new(d.x * cos - d.y * sin, d.x * sin + d.y * cos);
            }
        }
    }
    pieces
}

/// The text as the shape the engine sews: set about `at` (mm), neither
/// turned nor turned over yet; and the middle it's set about, mm, which
/// is what it's turned and turned over about.
fn shape_of(
    text: &TextSettings,
    s: &StitchSettings,
    at: P,
    mirrored: bool,
    thread: [u8; 3],
) -> Option<(zigzag::svg::Shape, P)> {
    if text.text.trim().is_empty() {
        return None;
    }
    let mut params = params_of(s);
    let (spec, middle) = spec_of(text, params.kind.unwrap_or(zigzag::params::Kind::Satin), at, mirrored, thread);
    let mut document = Document::empty();
    let index = document.add_lettering(&spec, (middle.x, middle.y)).ok()?;
    let mut shape = document.shapes[index].clone();
    // (What the engine set for the letters stays, where nothing else is
    // asked for.)
    let was = &shape.params;
    params.kind = params.kind.or(was.kind);
    shape.params = zigzag::params::Params {
        kind: params.kind,
        len: params.len.or(was.len),
        spacing: params.spacing.or(was.spacing),
        angle: params.angle.or(was.angle),
        fade: params.fade.or(was.fade),
        pull: params.pull.or(was.pull),
        underlay_inset: params.underlay_inset.or(was.underlay_inset),
        repeats: params.repeats.or(was.repeats),
        spiral: params.spiral.or(was.spiral),
        style: params.style.or(was.style),
        short_stitches: params.short_stitches.or(was.short_stitches),
        even: params.even.or(was.even),
        lean: params.lean.or(was.lean),
        split: params.split.or(was.split),
        cell: params.cell.or(was.cell),
        satin_underlay: params.satin_underlay.or(was.satin_underlay),
        fill_underlay: params.fill_underlay.or(was.fill_underlay),
        underlay: params.underlay.or(was.underlay),
        ..was.clone()
    };
    shape.color = thread;
    shape.paint = thread;
    Some((shape, middle))
}

/// A text as the engine's own settings for one, sewn in `kind` and
/// `thread`; and where it's set about, mm: `at`, or, on a path, the
/// middle of the path. `mirrored`: what's set is to be turned over, left
/// to right, about there; so a path is turned over the same way here,
/// and the text turned over lies on the path as it was given.
pub(crate) fn spec_of(
    text: &TextSettings,
    kind: zigzag::params::Kind,
    at: P,
    mirrored: bool,
    thread: [u8; 3],
) -> (TextSpec, P) {
    let mut spec = TextSpec {
        text: text.text.clone(),
        font: text.font.clone(),
        size_mm: text.size_mm.clamp(1.0, 200.0),
        spacing_mm: text.spacing_mm.clamp(-5.0, 20.0),
        arc_mm: text.arc_mm,
        bold: text.bold,
        italic: text.italic,
        color: thread,
        kind,
        leading: text.leading.clamp(0.5, 5.0),
        align: match text.align {
            TextAlign::Left => Align::Left,
            TextAlign::Center => Align::Center,
            TextAlign::Right => Align::Right,
        },
        h_scale: text.h_scale.clamp(10.0, 1000.0),
        v_scale: text.v_scale.clamp(10.0, 1000.0),
        ..TextSpec::default()
    };
    for kern in &text.kern {
        spec.set_kern(kern.at as usize, kern.mm);
    }
    // On a path, the text is where the path is: the path's middle is what
    // it's set about.
    let mut middle = at;
    if let Some(points) = text.path.as_deref().filter(|points| points.len() >= 48) {
        let mut path = path_in(points, text.path_closed);
        let center = zigzag::bezier::bounds(&vec![path.clone()]).center();
        for anchor in &mut path.anchors {
            anchor.p = anchor.p - center;
            anchor.h_in = anchor.h_in - center;
            anchor.h_out = anchor.h_out - center;
            if mirrored {
                anchor.p.x = -anchor.p.x;
                anchor.h_in.x = -anchor.h_in.x;
                anchor.h_out.x = -anchor.h_out.x;
            }
        }
        middle = P::new(center.x / UNITS, center.y / UNITS);
        spec.path = Some(vec![path]);
        spec.arc_mm = 0.0;
        spec.path_offset = text.path_start.clamp(0.0, 1.0);
        spec.path_end = text.path_end;
        spec.path_flip = text.path_flip;
    }
    (spec, middle)
}
