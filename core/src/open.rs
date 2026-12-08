//! A design read from an SVG: ZigZag's own way of keeping one (what
//! [`crate::export_svg`] writes), or any drawing. The engine's document
//! reads it; each thing it finds drawn is an object here, sewn as its
//! name says (or, of a plain drawing, as its kind of shape usually is).

use crate::{SatinLook, StitchKind, StitchSettings, TextAlign, TextSettings, UNITS, points_out, unset};
use zigzag::boolean;
use zigzag::document::{Align, Document};
use zigzag::geom::{P, Polyline, polyline_length};
use zigzag::params::{Kind, Params};
use zigzag::stitch::satin::SatinStyle;
use zigzag::svg::Geometry;

/// An object read from a drawing: what it's called, its thread, how it's
/// sewn, and what it is: a line (`f32` pairs, mm; back to its first where
/// `closed`, and then what it goes round has `holes` in it), a column
/// (pairs of points across it, as [`crate::stitch_column`] takes them:
/// `line` is then its middle), or a text, the middle of its letters at
/// (`x`, `y`) mm.
#[derive(uniffi::Record, Clone, Debug)]
pub struct OpenedObject {
    pub name: String,
    /// Its thread, as 0xRRGGBB.
    pub thread: u32,
    pub settings: StitchSettings,
    pub line: Vec<u8>,
    pub closed: bool,
    pub holes: Vec<Vec<u8>>,
    pub column: Option<Vec<u8>>,
    pub text: Option<TextSettings>,
    pub x: f32,
    pub y: f32,
    /// A photo's picture, where it's one ([`crate::stitch_photo`]):
    /// `line` is then its frame's four corners.
    pub photo: Option<std::sync::Arc<crate::PhotoPicture>>,
    /// What the thread does after it.
    pub after: crate::AfterSewn,
}

/// A design read from a drawing: its objects, in the order they're sewn;
/// and its hoop, mm, where the drawing says (ZigZag's own do).
#[derive(uniffi::Record, Clone, Debug)]
pub struct OpenedDesign {
    pub hoop: Option<Vec<f64>>,
    pub objects: Vec<OpenedObject>,
}

fn places(line: &[P], by: P) -> Vec<u8> {
    let mut out = Vec::with_capacity(line.len() * 8);
    for &place in line {
        let at = place + by;
        out.extend_from_slice(&((at.x / UNITS) as f32).to_le_bytes());
        out.extend_from_slice(&((at.y / UNITS) as f32).to_le_bytes());
    }
    out
}

/// How an object is sewn, from the engine's own settings for it.
fn settings_of(p: &Params, kind: StitchKind) -> StitchSettings {
    StitchSettings {
        kind,
        length_mm: p.len,
        // (To a hundredth of a mm: a drawing's own widths are in its units.)
        width_mm: p.width.map(|width| (width * 100.0).round() / 100.0),
        spacing_mm: p.spacing,
        angle: p.angle,
        fade: p.fade,
        pull_mm: p.pull,
        underlay: match kind {
            StitchKind::Satin => p.satin_underlay,
            StitchKind::Fill => p.fill_underlay,
            StitchKind::Applique => p.underlay.map(u8::from),
            _ => None,
        },
        inset_mm: p.underlay_inset,
        passes: p.repeats,
        spiral: p.spiral,
        look: p.style.map(|style| match style {
            SatinStyle::Plain => SatinLook::Plain,
            SatinStyle::SStitch => SatinLook::SStitch,
            SatinStyle::Zigzag => SatinLook::Zigzag,
        }),
        short_stitches: p.short_stitches,
        even: p.even,
        lean: p.lean,
        split_mm: p.split,
        cell_mm: p.cell,
        motif: p.motif.as_deref().filter(|_| kind == StitchKind::Motif).map(crate::motif_out),
        tile_w_mm: p.tile.filter(|_| kind == StitchKind::Motif).map(|tile| tile.0),
        tile_h_mm: p.tile.filter(|_| kind == StitchKind::Motif).map(|tile| tile.1),
        contrast: p.contrast.filter(|_| kind == StitchKind::Photo),
        dark_fabric: p.dark.filter(|_| kind == StitchKind::Photo),
        remove_background: p.no_background.filter(|_| kind == StitchKind::Photo),
        tolerance: p.tolerance.filter(|_| kind == StitchKind::Photo),
        layout: p.layout.filter(|_| kind == StitchKind::Motif).map(|layout| {
            use zigzag::stitch::motif::Layout;
            match layout {
                Layout::Grid => crate::MotifLayout::Grid,
                Layout::Brick => crate::MotifLayout::Brick,
                Layout::BrickColumn => crate::MotifLayout::BrickColumn,
                Layout::Hex => crate::MotifLayout::Hex,
                Layout::HexColumn => crate::MotifLayout::HexColumn,
            }
        }),
        ..unset()
    }
}

/// The kind of stitch a line is sewn in, as it's named: a running stitch,
/// with nothing said; and what covers an area can't be sewn along a line.
fn line_kind(kind: Option<Kind>) -> StitchKind {
    match kind {
        Some(Kind::Satin) => StitchKind::Satin,
        Some(Kind::Blanket) => StitchKind::Blanket,
        Some(Kind::Manual) => StitchKind::Manual,
        _ => StitchKind::Running,
    }
}

/// And an area: a fill, with nothing said. (A satin across a shape of any
/// width is the engine's to work out a column for, which there's no
/// keeping here: it's filled.)
fn area_kind(kind: Option<Kind>) -> StitchKind {
    match kind {
        Some(Kind::Run) => StitchKind::Running,
        Some(Kind::Blanket) => StitchKind::Blanket,
        Some(Kind::Manual) => StitchKind::Manual,
        Some(Kind::Contour) => StitchKind::Contour,
        Some(Kind::Applique) => StitchKind::Applique,
        Some(Kind::Meander) => StitchKind::Meander,
        Some(Kind::Ripple) => StitchKind::Ripple,
        Some(Kind::Cross) => StitchKind::Cross,
        Some(Kind::Tartan) => StitchKind::Tartan,
        Some(Kind::Motif) => StitchKind::Motif,
        _ => StitchKind::Fill,
    }
}

/// So many places along a line, evenly, its ends among them.
fn along(line: &[P], count: usize) -> Vec<P> {
    let whole = polyline_length(line);
    if line.len() < 2 || whole <= 0.0 || count < 2 {
        return line.to_vec();
    }
    let mut out = Vec::with_capacity(count);
    let (mut k, mut gone) = (0, 0.0);
    for step in 0..count {
        let want = whole * step as f64 / (count - 1) as f64;
        while k + 2 < line.len() && gone + line[k].dist(line[k + 1]) < want {
            gone += line[k].dist(line[k + 1]);
            k += 1;
        }
        let stretch = line[k].dist(line[k + 1]);
        let t = if stretch > 0.0 { ((want - gone) / stretch).clamp(0.0, 1.0) } else { 0.0 };
        out.push(line[k] + (line[k + 1] - line[k]) * t);
    }
    out
}

/// The canvas of a drawing of ZigZag's own, mm: its width and height in
/// mm, and a `viewBox` as large with (0, 0) in its middle. None, of any
/// other drawing.
fn own_canvas(svg: &str) -> Option<(f64, f64)> {
    let root = &svg[svg.find("<svg")?..];
    let root = &root[..root.find('>')?];
    let said = |name: &str| -> Option<&str> {
        let from = root.find(&format!(" {name}=\""))? + name.len() + 3;
        Some(&root[from..from + root[from..].find('"')?])
    };
    let mm = |name: &str| -> Option<f64> { said(name)?.trim().strip_suffix("mm")?.parse().ok() };
    let (w, h) = (mm("width")?, mm("height")?);
    let view: Vec<f64> = said("viewBox")?.split([' ', ',']).filter(|t| !t.is_empty()).map(|t| t.parse().ok()).collect::<Option<_>>()?;
    let close = |a: f64, b: f64| (a - b).abs() < 1e-6;
    (view.len() == 4 && close(view[2], w) && close(view[3], h) && close(view[0], -w / 2.0) && close(view[1], -h / 2.0))
        .then_some((w, h))
}

/// Reads a design from an SVG. Of one of ZigZag's own (or written here),
/// each object is where it was on its hoop, sewn as it was; any other
/// drawing is put in the middle, its filled shapes filled and its lines
/// sewn along. None, where it isn't an SVG, or there's nothing drawn in it.
#[uniffi::export]
pub fn open_svg(svg: String) -> Option<OpenedDesign> {
    let document = Document::from_svg(&svg, "", None).ok()?;
    // The engine reads a design to the middle of its hoop. One of its own
    // says where on the hoop each thing was: back to there.
    let canvas = own_canvas(&svg);
    let by = match canvas {
        Some((w, h)) => document.offset - P::new(w / 2.0 * UNITS, h / 2.0 * UNITS),
        None => P::new(0.0, 0.0),
    };
    let mut objects = Vec::new();
    for (index, shape) in document.shapes.iter().enumerate() {
        let p = &shape.params;
        if p.kind == Some(Kind::Skip) || p.hidden() {
            continue;
        }
        let thread = ((shape.color[0] as u32) << 16) | ((shape.color[1] as u32) << 8) | shape.color[2] as u32;
        let name = zigzag::svg::name_words(&shape.id).join(" ");
        let object = |settings: StitchSettings, line: Vec<u8>, closed: bool| OpenedObject {
            name: name.clone(),
            thread,
            settings,
            line,
            closed,
            holes: Vec::new(),
            column: None,
            text: None,
            x: 0.0,
            y: 0.0,
            photo: None,
            // (Cut, with nothing else said: it's what's done here.)
            after: match (p.stop, p.join) {
                (Some(true), _) => crate::AfterSewn::Stop,
                (_, Some(zigzag::params::Join::Jump)) => crate::AfterSewn::Jump,
                (_, Some(zigzag::params::Join::Run)) => crate::AfterSewn::Run,
                _ => crate::AfterSewn::Trim,
            },
        };
        // Lettering, on a line of its own or an arc: a text still. (On a
        // path, it's its letters' shapes that are kept.)
        if let Some(spec) = document.lettering(index).filter(|spec| spec.path.is_none()) {
            let middle = zigzag::svg::shapes_bounds(std::slice::from_ref(shape)).center() + by;
            let kind = match p.kind.unwrap_or(spec.kind) {
                Kind::Run => StitchKind::Running,
                Kind::Fill => StitchKind::Fill,
                _ => StitchKind::Satin,
            };
            objects.push(OpenedObject {
                text: Some(TextSettings {
                    text: spec.text.clone(),
                    font: spec.font.clone(),
                    size_mm: spec.size_mm,
                    spacing_mm: spec.spacing_mm,
                    bold: spec.bold,
                    italic: spec.italic,
                    leading: spec.leading,
                    align: match spec.align {
                        Align::Left => TextAlign::Left,
                        Align::Center => TextAlign::Center,
                        Align::Right => TextAlign::Right,
                    },
                    h_scale: spec.h_scale,
                    v_scale: spec.v_scale,
                    arc_mm: spec.arc_mm,
                    path: None,
                    path_closed: false,
                    path_start: 0.0,
                    path_end: None,
                    path_flip: false,
                    kern: spec.kern.iter().map(|&(at, mm)| crate::TextKern { at: at as u32, mm }).collect(),
                }),
                x: (middle.x / UNITS) as f32,
                y: (middle.y / UNITS) as f32,
                ..object(settings_of(p, kind), Vec::new(), false)
            });
            continue;
        }
        // A photo, in its frame of four corners: a photo still. (One
        // whose picture isn't there, or can't be read, or whose frame is
        // some other shape now, is filled: there's no sewing it here.)
        if p.kind == Some(Kind::Photo)
            && let Geometry::Fill { rings, .. } = &shape.geometry
            && let [frame] = rings.as_slice()
            && frame.len() == 4
            && let Some(picture) = crate::PhotoPicture::kept(shape)
        {
            objects.push(OpenedObject {
                photo: Some(std::sync::Arc::new(picture)),
                ..object(settings_of(p, StitchKind::Photo), places(frame, by), true)
            });
            continue;
        }
        match &shape.geometry {
            Geometry::Fill { rings, rule } => {
                let kind = area_kind(p.kind);
                // Each part of it an object: what it goes round, and the
                // holes in that.
                for part in boolean::parts(rings, *rule) {
                    let Some(outline) = part.first().filter(|ring| ring.len() >= 3) else { continue };
                    let mut settings = settings_of(p, kind);
                    if kind == StitchKind::Fill
                        && let Some(line) = zigzag::design::fill_line_path(shape)
                    {
                        let moved: Vec<_> = line
                            .anchors
                            .iter()
                            .map(|a| zigzag::bezier::Anchor { p: a.p + by, h_in: a.h_in + by, h_out: a.h_out + by })
                            .collect();
                        settings.guide = Some(points_out(&moved));
                    }
                    objects.push(OpenedObject {
                        holes: part.iter().skip(1).filter(|ring| ring.len() >= 3).map(|ring| places(ring, by)).collect(),
                        ..object(settings, places(outline, by), true)
                    });
                }
            }
            Geometry::Stroke { lines, width } => {
                // A column drawn as its two edges (and rungs across): a
                // pair of points across it every few mm.
                if let Some((a, b)) = p.rails
                    && let (Some((one, _)), Some((other, _))) = (lines.get(a as usize - 1), lines.get(b as usize - 1))
                    && one.len() >= 2
                    && other.len() >= 2
                {
                    let pairs = ((polyline_length(one) / (3.0 * UNITS)).ceil() as usize + 1).clamp(2, 120);
                    let (one, other) = (along(one, pairs), along(other, pairs));
                    let mut column = Vec::with_capacity(pairs * 24);
                    let mut middle = Vec::with_capacity(pairs);
                    for (&here, &there) in one.iter().zip(&other) {
                        for side in [here, there] {
                            let at = side + by;
                            for v in [(at.x / UNITS) as f32, (at.y / UNITS) as f32, 0.0] {
                                column.extend_from_slice(&v.to_le_bytes());
                            }
                        }
                        middle.push((here + there) * 0.5);
                    }
                    let mut settings = settings_of(p, StitchKind::Satin);
                    settings.width_mm = None;
                    objects.push(OpenedObject { column: Some(column), ..object(settings, places(&middle, by), false) });
                    continue;
                }
                let kind = line_kind(p.kind);
                for (line, closed) in lines.iter().filter(|(line, _)| line.len() >= 2) {
                    let mut settings = settings_of(p, kind);
                    if kind == StitchKind::Satin && settings.width_mm.is_none() {
                        settings.width_mm = Some(((width / UNITS * 100.0).round() / 100.0).clamp(1.0, 12.0));
                    }
                    let whole: Polyline = if *closed { line.iter().copied().chain(line.first().copied()).collect() } else { line.clone() };
                    objects.push(object(settings, places(&whole, by), false));
                }
            }
        }
    }
    if objects.is_empty() {
        return None;
    }
    let hoop = svg.contains("data-zigzag").then(|| vec![document.settings.hoop.0, document.settings.hoop.1]);
    Some(OpenedDesign { hoop, objects })
}
