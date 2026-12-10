//! A design read from an SVG: the engine's own way of keeping one (what
//! [`crate::export_svg`] writes), or any drawing. The engine reads it;
//! each thing it finds drawn is an object here, sewn as the drawing says
//! (or, of a plain drawing, as its kind of shape usually is).

use crate::curve::{knots_of, knots_out, places_out, put};
use crate::text::{capitals, fonts};
use crate::{
    AfterSewn, KeptReference, MotifLayout, SashikoPattern, SatinLook, StitchKind, StitchSettings, TextAlign, TextKern, TextSettings, motif_out,
    thread_of, unset,
};
use broidy_engine::geom::polyline::{self, Measured};
use broidy_engine::geom::{FLATTEN_TOLERANCE, Point, Segment};
use broidy_engine::io::svg::{SvgOptions, import_svg};
use broidy_engine::model::{
    Align, Baseline, Carry, Image, Lettering, Object, PhotoStyle, ReefLine, SatinColumn, SatinStyle, Stitch,
};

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
/// its hoop, mm, where the drawing says (a design kept as one does); and
/// the pictures laid on its cloth to draw over, which aren't sewn (a
/// design kept as a drawing may have them: no other drawing does).
#[derive(uniffi::Record, Clone, Debug)]
pub struct OpenedDesign {
    pub hoop: Option<Vec<f64>>,
    pub objects: Vec<OpenedObject>,
    pub references: Vec<KeptReference>,
}

/// To a hundredth of a mm: a drawing's own widths are in its units.
fn hundredth(mm: f64) -> f64 {
    (mm * 100.0).round() / 100.0
}

/// A number worked out, without the last bits the working left in it.
fn tidy(v: f64) -> f64 {
    (v * 1e6).round() / 1e6
}

/// How an object is sewn, from the engine's own settings for it.
fn settings_of(stitch: &Stitch) -> StitchSettings {
    let said = |v: f64| (v != 0.0).then_some(v);
    match stitch {
        Stitch::Run(run) => StitchSettings {
            kind: StitchKind::Running,
            length_mm: run.length,
            passes: (run.passes != 1).then_some(run.passes),
            ..unset()
        },
        Stitch::Satin(satin) => StitchSettings {
            kind: StitchKind::Satin,
            width_mm: (satin.column == SatinColumn::Centerline).then(|| hundredth(satin.width)),
            spacing_mm: satin.spacing,
            look: match satin.style {
                SatinStyle::Satin => None,
                SatinStyle::SStitch => Some(SatinLook::SStitch),
                SatinStyle::Zigzag => Some(SatinLook::Zigzag),
            },
            underlay: satin
                .underlay
                .map(|under| u8::from(under.center) | u8::from(under.edge) << 1 | u8::from(under.zigzag) << 2),
            inset_mm: satin.underlay_inset,
            pull_mm: satin.pull,
            split_mm: satin.split,
            short_stitches: satin.short_stitches,
            lean: said(satin.lean),
            even: satin.square.then_some(false),
            ..unset()
        },
        Stitch::Fill(fill) => StitchSettings {
            kind: StitchKind::Fill,
            angle: said(fill.angle),
            spacing_mm: fill.spacing,
            length_mm: fill.length,
            underlay: fill.underlay.map(|under| u8::from(under.edge) | u8::from(under.rows) << 1),
            inset_mm: fill.underlay_inset,
            pull_mm: fill.pull,
            fade: said(fill.fade),
            guide: fill
                .guide
                .as_ref()
                .and_then(|guide| guide.subpaths.first())
                .map(|line| knots_out(&knots_of(line))),
            ..unset()
        },
        Stitch::Contour(contour) => StitchSettings {
            kind: StitchKind::Contour,
            spacing_mm: contour.spacing,
            length_mm: contour.length,
            spiral: contour.spiral.then_some(true),
            ..unset()
        },
        Stitch::Ripple(ripple) => StitchSettings {
            kind: StitchKind::Ripple,
            spacing_mm: ripple.spacing,
            length_mm: ripple.length,
            spiral: ripple.spiral.then_some(true),
            ..unset()
        },
        Stitch::Meander(meander) => StitchSettings {
            kind: StitchKind::Meander,
            spacing_mm: meander.spacing,
            length_mm: meander.length,
            ..unset()
        },
        Stitch::Cross(cross) => StitchSettings { kind: StitchKind::Cross, cell_mm: cross.cell, ..unset() },
        Stitch::Applique(applique) => StitchSettings {
            kind: StitchKind::Applique,
            width_mm: applique.width,
            spacing_mm: applique.spacing,
            underlay: applique.underlay.map(u8::from),
            ..unset()
        },
        Stitch::Tartan(tartan) => StitchSettings {
            kind: StitchKind::Tartan,
            angle: said(tartan.angle),
            spacing_mm: tartan.spacing,
            length_mm: tartan.length,
            ..unset()
        },
        Stitch::Motif(motif) => {
            let lines: Vec<Vec<Point>> = motif
                .figure
                .iter()
                .flat_map(|figure| figure.flatten(FLATTEN_TOLERANCE))
                .map(|line| if line.closed { polyline::closed(&line.points) } else { line.points })
                .filter(|line| line.len() >= 2)
                .collect();
            StitchSettings {
                kind: StitchKind::Motif,
                angle: said(motif.angle),
                length_mm: motif.length,
                motif: (!lines.is_empty()).then(|| motif_out(&lines)),
                tile_w_mm: motif.tile.map(|tile| tile.0),
                tile_h_mm: motif.tile.map(|tile| tile.1),
                layout: motif.layout.map(MotifLayout::of),
                ..unset()
            }
        }
        Stitch::Blanket(blanket) => StitchSettings {
            kind: StitchKind::Blanket,
            spacing_mm: blanket.spacing,
            width_mm: blanket.width,
            ..unset()
        },
        Stitch::Border(border) => StitchSettings {
            kind: StitchKind::Border,
            length_mm: border.length,
            passes: Some(border.passes),
            ..unset()
        },
        Stitch::Sashiko(sashiko) => StitchSettings {
            kind: StitchKind::Sashiko,
            sashiko: Some(SashikoPattern::of(sashiko.pattern)),
            cell_mm: sashiko.size,
            length_mm: sashiko.length,
            angle: said(sashiko.angle),
            passes: (sashiko.bean > 1).then_some(sashiko.bean),
            ..unset()
        },
        Stitch::Photo(photo) => {
            // (A Reef line nearer a maze than coral is a maze.)
            let (angle, spacing, reef) = match &photo.style {
                PhotoStyle::Flash(rows) => (Some(rows.angle), Some(rows.spacing), None),
                PhotoStyle::Reef(line) => {
                    let maze = line.winding > (ReefLine::CORAL + ReefLine::MAZE) / 2.0;
                    (None, Some(line.spacing), Some((maze, line.detail)))
                }
            };
            StitchSettings {
                kind: StitchKind::Photo,
                angle,
                spacing_mm: spacing,
                reef: reef.map(|_| true),
                maze: reef.and_then(|(maze, _)| maze.then_some(true)),
                detail: reef.map(|(_, detail)| detail),
                contrast: Some(photo.contrast),
                dark_fabric: Some(photo.dark_cloth),
                remove_background: photo.background.map(|_| true),
                tolerance: photo.background,
                ..unset()
            }
        }
        Stitch::Manual => StitchSettings { kind: StitchKind::Manual, ..unset() },
    }
}

/// So many places along a line, evenly, its ends among them.
fn along(line: &[Point], count: usize) -> Vec<Point> {
    let measured = Measured::new(line);
    let whole = measured.length();
    if line.len() < 2 || whole <= 0.0 || count < 2 {
        return line.to_vec();
    }
    (0..count).map(|step| measured.at(whole * step as f64 / (count - 1) as f64)).collect()
}

/// The lettering of an object as a text here: set straight or on an arc.
/// (Turned or turned over since, it's a text still, set upright where
/// its middle is. On a path, it's kept as its letters' shapes, which are
/// where they were.)
fn text_of(lettering: &Lettering) -> Option<TextSettings> {
    let arc_mm = match lettering.baseline {
        Baseline::Level => 0.0,
        Baseline::Arc { radius } => radius,
        Baseline::Along { .. } => return None,
    };
    let tall = capitals(&lettering.font, &fonts());
    Some(TextSettings {
        text: lettering.text.clone(),
        font: lettering.font.clone(),
        size_mm: tidy(lettering.size * tall),
        spacing_mm: lettering.letter_spacing,
        bold: lettering.bold,
        italic: lettering.italic,
        leading: tidy(lettering.line_spacing / tall),
        align: match lettering.align {
            Align::Start => TextAlign::Left,
            Align::Middle => TextAlign::Center,
            Align::End => TextAlign::Right,
        },
        h_scale: tidy(lettering.stretch.0 * 100.0),
        v_scale: tidy(lettering.stretch.1 * 100.0),
        arc_mm,
        path: None,
        path_closed: false,
        path_start: 0.0,
        path_end: None,
        path_flip: false,
        kern: lettering.kerning.iter().map(|kern| TextKern { at: kern.at as u32, mm: kern.by }).collect(),
    })
}

/// What's read of one object of the drawing: an object here, or several
/// (each part of what a fill covers, each line of a path).
pub(crate) fn read(object: &Object, images: &[Image], out: &mut Vec<OpenedObject>) {
    let made = |settings: StitchSettings, line: Vec<u8>, closed: bool| OpenedObject {
        name: object.name.clone(),
        thread: thread_of(object.thread),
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
        after: if object.stop_after {
            AfterSewn::Stop
        } else {
            match object.carry_after {
                Some(Carry::Jump) => AfterSewn::Jump,
                Some(Carry::Run | Carry::Along(_)) => AfterSewn::Run,
                None => AfterSewn::Trim,
            }
        },
    };
    let flat = object.path.flatten(FLATTEN_TOLERANCE);
    // Lettering, on a line of its own or an arc: a text still.
    if let Some(text) = object.lettering.as_ref().and_then(text_of) {
        let middle = object.path.tight_bounds().center();
        let mut settings = settings_of(&object.stitch);
        (settings.width_mm, settings.guide) = (None, None);
        out.push(OpenedObject {
            text: Some(text),
            x: middle.x as f32,
            y: middle.y as f32,
            ..made(settings, Vec::new(), false)
        });
        return;
    }
    match &object.stitch {
        // A photo, in its frame of four corners: a photo still, sewn in
        // rows or as one wandering line as it was. (One whose picture
        // isn't there, or can't be read, or whose frame is some other
        // shape now, is filled: there's no sewing it here.)
        Stitch::Photo(photo) => {
            let picture = images
                .iter()
                .find(|image| image.id == photo.image)
                .and_then(|image| crate::PhotoPicture::of_file(image.data().to_vec()));
            if let ([frame], Some(picture)) = (&flat[..], picture)
                && frame.points.len() == 4
            {
                out.push(OpenedObject {
                    photo: Some(std::sync::Arc::new(picture)),
                    ..made(settings_of(&object.stitch), places_out(&frame.points), true)
                });
                return;
            }
        }
        // A column drawn as its two edges (and rungs across): a pair of
        // points across it every few mm.
        Stitch::Satin(satin) if satin.column == SatinColumn::Rails => {
            if let [one, other, ..] = &flat[..]
                && one.points.len() >= 2
                && other.points.len() >= 2
            {
                let (one, mut other) = (one.points.clone(), other.points.clone());
                // (Both the same way along.)
                if one[0].distance(other[0]) > one[0].distance(other[other.len() - 1]) {
                    other.reverse();
                }
                let pairs = ((polyline::length(&one) / 3.0).ceil() as usize + 1).clamp(2, 120);
                let (one, other) = (along(&one, pairs), along(&other, pairs));
                let mut column = Vec::with_capacity(pairs * 24);
                let mut middle = Vec::with_capacity(pairs);
                for (&here, &there) in one.iter().zip(&other) {
                    for side in [here, there] {
                        put(&mut column, side);
                        column.extend_from_slice(&0.0f32.to_le_bytes());
                    }
                    middle.push(here.midpoint(there));
                }
                out.push(OpenedObject {
                    column: Some(column),
                    ..made(settings_of(&object.stitch), places_out(&middle), false)
                });
            }
            return;
        }
        // Along its lines: each a line here.
        Stitch::Run(_) | Stitch::Satin(_) | Stitch::Blanket(_) | Stitch::Manual
            if !matches!(&object.stitch, Stitch::Satin(satin) if satin.column == SatinColumn::Auto) =>
        {
            let lines: Vec<Vec<Point>> = if object.stitch == Stitch::Manual {
                // (Stitches put where they are: the path's own points.)
                object
                    .path
                    .subpaths
                    .iter()
                    .map(|line| {
                        let mut points = vec![line.start];
                        points.extend(line.segments.iter().map(Segment::end));
                        if line.closed {
                            points.push(line.start);
                        }
                        points
                    })
                    .collect()
            } else {
                flat.iter()
                    .map(|line| if line.closed { polyline::closed(&line.points) } else { line.points.clone() })
                    .collect()
            };
            for line in lines.iter().filter(|line| line.len() >= 2) {
                let mut settings = settings_of(&object.stitch);
                if let Some(width) = settings.width_mm
                    && settings.kind == StitchKind::Satin
                {
                    settings.width_mm = Some(width.clamp(1.0, 12.0));
                }
                out.push(made(settings, places_out(line), false));
            }
            return;
        }
        // A border: its line, and the others it has.
        Stitch::Border(_) => {
            let mut lines = flat
                .iter()
                .map(|line| if line.closed { polyline::closed(&line.points) } else { line.points.clone() })
                .filter(|line| line.len() >= 2);
            if let Some(line) = lines.next() {
                out.push(OpenedObject {
                    holes: lines.map(|line| places_out(&line)).collect(),
                    ..made(settings_of(&object.stitch), places_out(&line), false)
                });
            }
            return;
        }
        _ => {}
    }
    // What covers an area: each part of it an object, what it goes round
    // and the holes in that. (A satin across a shape of any width is the
    // engine's to work out a column for, which there's no keeping here,
    // and so is a photo without its picture: they're filled.)
    let settings = match &object.stitch {
        Stitch::Satin(_) | Stitch::Photo(_) => StitchSettings { kind: StitchKind::Fill, ..unset() },
        stitch => settings_of(stitch),
    };
    for part in &object.area().polygons {
        if part.outer.len() < 3 {
            continue;
        }
        out.push(OpenedObject {
            holes: part.holes.iter().filter(|ring| ring.len() >= 3).map(|ring| places_out(ring)).collect(),
            ..made(settings.clone(), places_out(&part.outer), true)
        });
    }
}

/// Reads a design from an SVG. Of one kept as a drawing (written here,
/// or by anything else of the engine's), each object is where it was on
/// its hoop, sewn as it was; any other drawing is put in the middle, its
/// filled shapes filled and its lines sewn along. A design kept as a
/// drawing has the pictures it was drawn over, too. None, where it isn't
/// an SVG, or there's nothing drawn in it and no picture to draw over.
#[uniffi::export]
pub fn open_svg(svg: String) -> Option<OpenedDesign> {
    let options = SvgOptions { fonts: fonts(), ..SvgOptions::default() };
    let imported = import_svg(svg.as_bytes(), &options).ok()?;
    let hoop = imported.hoop.map(|(w, h)| vec![w, h]);
    let mut objects = Vec::new();
    let mut references = Vec::new();
    match &imported.design {
        Some(design) => {
            for object in design.objects.iter().filter(|object| !object.hidden) {
                read(object, &design.images, &mut objects);
            }
            references = crate::reference::laid(design);
        }
        None => {
            for object in imported.objects.iter().filter(|object| !object.hidden) {
                read(object, &[], &mut objects);
            }
        }
    }
    if objects.is_empty() && references.is_empty() {
        return None;
    }
    Some(OpenedDesign { hoop, objects, references })
}
