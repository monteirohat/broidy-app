//! A photo, sewn by its light and dark in one thread: as Flash, in rows
//! across the picture, wide where it's dark and a single line where it's
//! light; or as Reef, one line of running stitch wandering over it, its
//! loops close where it's dark.
//!
//! The picture is handed over once ([`photo_picture`]) and kept on this
//! side of the bridge; what crosses it each time the photo is sewn is its
//! frame, the four corners the picture lies between, and how it's set.

use crate::curve::places_in;
use crate::{Sewn, StitchSettings, color_of, pieces_of, sewn_of};
use base64::Engine;
use broidy_engine::geom::{Path, Point};
use broidy_engine::model::{
    Color, Design, FlashRows, Image, ImageId, Object, PhotoStitch, PhotoStyle, ReefLine, Stitch,
};
use broidy_engine::stitch::photo::reef;
use std::sync::Arc;

/// How far apart a photo's rows can be, mm: never closer than they can
/// be sewn, or further apart than still reads as a picture.
const SPACING_MM: (f64, f64) = (0.8, 4.0);

/// A picture to sew as a photo.
#[derive(uniffi::Object)]
pub struct PhotoPicture {
    /// As a design keeps its pictures: `data:image/…;base64,`.
    source: Arc<str>,
    /// The picture, as the engine keeps one (and reads it once).
    image: Image,
    /// How tall it is for its width.
    aspect: f64,
}

impl std::fmt::Debug for PhotoPicture {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "PhotoPicture({} bytes, {} tall a wide)", self.source.len(), self.aspect)
    }
}

/// Which kind of picture a file is, as a design names it: one of the
/// kinds a photo is sewn from. None, of anything else.
fn kind_of(file: &[u8]) -> Option<&'static str> {
    match file {
        [0x89, b'P', b'N', b'G', ..] => Some("png"),
        [0xff, 0xd8, ..] => Some("jpeg"),
        [b'G', b'I', b'F', b'8', ..] => Some("gif"),
        [b'R', b'I', b'F', b'F', _, _, _, _, b'W', b'E', b'B', b'P', ..] => Some("webp"),
        _ => None,
    }
}

/// A WebP picture as a PNG of the same pixels: the engine reads the one
/// and not the other. None, of one that can't be read.
fn png_of_webp(file: &[u8]) -> Option<Vec<u8>> {
    let mut decoder = image_webp::WebPDecoder::new(std::io::Cursor::new(file)).ok()?;
    let (width, height) = decoder.dimensions();
    let mut pixels = vec![0u8; decoder.output_buffer_size()?];
    decoder.read_image(&mut pixels).ok()?;
    let mut out = Vec::new();
    let mut encoder = png::Encoder::new(&mut out, width, height);
    encoder.set_color(if decoder.has_alpha() { png::ColorType::Rgba } else { png::ColorType::Rgb });
    encoder.set_depth(png::BitDepth::Eight);
    let mut writer = encoder.write_header().ok()?;
    writer.write_image_data(&pixels).ok()?;
    writer.finish().ok()?;
    Some(out)
}

impl PhotoPicture {
    /// The picture of an image file. None, of what isn't a picture or
    /// can't be read.
    pub(crate) fn of_file(file: Vec<u8>) -> Option<PhotoPicture> {
        let file = match kind_of(&file)? {
            "webp" => png_of_webp(&file)?,
            _ => file,
        };
        let kind = kind_of(&file)?;
        let source: Arc<str> =
            format!("data:image/{kind};base64,{}", base64::engine::general_purpose::STANDARD.encode(&file)).into();
        let image = Image::new("", file);
        let aspect = image.picture().ok()?.aspect();
        (aspect.is_finite() && aspect > 0.0).then_some(PhotoPicture { source, image, aspect })
    }

    /// The picture a design keeps as `source` (`data:image/…;base64,`).
    /// None, of what isn't a picture or can't be read.
    fn of(source: &str) -> Option<PhotoPicture> {
        let kept = source.strip_prefix("data:image/")?;
        let (_, file) = kept.split_once(";base64,")?;
        PhotoPicture::of_file(base64::engine::general_purpose::STANDARD.decode(file.trim()).ok()?)
    }

    /// Its picture's file.
    pub(crate) fn file(&self) -> &[u8] {
        self.image.data()
    }

    /// The photo as the engine sews it, with its picture in a design of
    /// its own: `corners`, its frame, four places from the picture's top
    /// left, clockwise. None, of a frame that isn't four places.
    pub(crate) fn framed(&self, corners: &[Point], s: &StitchSettings, thread: Color) -> Option<(Design, Object)> {
        if corners.len() != 4 || corners.iter().any(|at| !at.is_finite()) {
            return None;
        }
        let mut design = Design::new("");
        let id = ImageId(1);
        let mut image: Image = self.image.clone();
        image.id = id;
        design.images.push(image);
        let style = if s.reef == Some(true) {
            let usual = ReefLine::default();
            PhotoStyle::Reef(ReefLine {
                spacing: s.spacing_mm.map_or(usual.spacing, |v| v.clamp(*reef::SPACING.start(), *reef::SPACING.end())),
                detail: s.detail.map_or(usual.detail, |v| v.clamp(*reef::DETAIL.start(), *reef::DETAIL.end())),
                winding: if s.maze == Some(true) { ReefLine::MAZE } else { ReefLine::CORAL },
                ..usual
            })
        } else {
            PhotoStyle::Flash(FlashRows {
                angle: s.angle.map_or(0.0, |v| v.clamp(-90.0, 90.0)),
                spacing: s.spacing_mm.map_or(FlashRows::default().spacing, |v| v.clamp(SPACING_MM.0, SPACING_MM.1)),
                ..FlashRows::default()
            })
        };
        let photo = PhotoStitch {
            style,
            contrast: s.contrast.map_or(0.0, |v| v.clamp(-100.0, 100.0)),
            dark_cloth: s.dark_fabric.unwrap_or(false),
            background: (s.remove_background == Some(true))
                .then(|| s.tolerance.map_or(PhotoStitch::BACKGROUND_TOLERANCE, |v| v.clamp(0.0, 1.0))),
            ..PhotoStitch::of(id)
        };
        Some((design, Object::new(Path::polyline(corners, true), Stitch::Photo(photo), thread)))
    }
}

#[uniffi::export]
impl PhotoPicture {
    /// How tall the picture is for its width: its height over its width.
    pub fn aspect(&self) -> f64 {
        self.aspect
    }

    /// The picture as text, for a design kept to have it in:
    /// [`photo_picture_kept`] makes the picture of it again.
    pub fn kept_as(&self) -> String {
        self.source.to_string()
    }
}

/// A picture to sew as a photo, from an image file's bytes (a PNG, a
/// JPEG, a GIF or a WebP). None, of anything else or of one that can't be
/// read.
#[uniffi::export]
pub fn photo_picture(image: Vec<u8>) -> Option<Arc<PhotoPicture>> {
    PhotoPicture::of_file(image).map(Arc::new)
}

/// The picture a design was kept with ([`PhotoPicture::kept_as`]), to sew
/// as a photo again. None, of anything else.
#[uniffi::export]
pub fn photo_picture_kept(source: String) -> Option<Arc<PhotoPicture>> {
    PhotoPicture::of(&source).map(Arc::new)
}

/// A photo's needle points: `picture` sewn over its frame, in `thread`
/// (0xRRGGBB): in rows, or with `reef` as one wandering line.
///
/// `corners`: the frame, four places (`f32` pairs, mm) from the
/// picture's top left, clockwise: wherever it's been moved, turned,
/// stretched or turned over to. The rows are sewn anew at the size it is.
/// `settings`: which way the rows run from the frame's top edge (`angle`),
/// how far apart they are (`spacing_mm`, 0.8 to 4); or, with `reef`, how
/// the line goes (`maze`), how far apart its loops are where the picture
/// is darkest (`spacing_mm`, 0.6 to 3) and how its features stand out
/// (`detail`, 0 to 2); and `contrast`, `dark_fabric`, `remove_background`
/// and `tolerance`.
///
/// Nothing, where it can't be sewn: a frame under 5 mm or over a metre
/// across, more stitches than a photo may have, or nothing of the picture
/// left once its background is gone.
#[uniffi::export]
pub fn stitch_photo(picture: Arc<PhotoPicture>, corners: Vec<u8>, settings: StitchSettings, thread: u32) -> Sewn {
    let pieces = match picture.framed(&places_in(&corners), &settings, color_of(thread)) {
        Some((mut design, photo)) => {
            design.add(photo);
            pieces_of(&design)
        }
        None => Vec::new(),
    };
    sewn_of(pieces)
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::{StitchKind, unset};

    /// A PNG of `w` by `h` pixels, each as `pixel` says (RGBA): nothing
    /// squeezed, as plain as the format allows.
    pub(crate) fn png(w: u32, h: u32, pixel: impl Fn(u32, u32) -> [u8; 4]) -> Vec<u8> {
        fn crc(bytes: &[u8]) -> u32 {
            let mut crc = !0u32;
            for &byte in bytes {
                crc ^= byte as u32;
                for _ in 0..8 {
                    crc = if crc & 1 == 1 { (crc >> 1) ^ 0xedb8_8320 } else { crc >> 1 };
                }
            }
            !crc
        }
        fn chunk(out: &mut Vec<u8>, name: &[u8; 4], data: &[u8]) {
            out.extend_from_slice(&(data.len() as u32).to_be_bytes());
            let mut named = name.to_vec();
            named.extend_from_slice(data);
            out.extend_from_slice(&named);
            out.extend_from_slice(&crc(&named).to_be_bytes());
        }
        let mut raw = Vec::new();
        for y in 0..h {
            raw.push(0);
            for x in 0..w {
                raw.extend_from_slice(&pixel(x, y));
            }
        }
        // (Stored, not squeezed: blocks of up to 65535 bytes.)
        let mut packed = vec![0x78, 0x01];
        let blocks: Vec<&[u8]> = raw.chunks(65535).collect();
        for (k, block) in blocks.iter().enumerate() {
            packed.push(u8::from(k + 1 == blocks.len()));
            packed.extend_from_slice(&(block.len() as u16).to_le_bytes());
            packed.extend_from_slice(&(!(block.len() as u16)).to_le_bytes());
            packed.extend_from_slice(block);
        }
        let (mut a, mut b) = (1u32, 0u32);
        for &byte in &raw {
            a = (a + byte as u32) % 65521;
            b = (b + a) % 65521;
        }
        packed.extend_from_slice(&((b << 16) | a).to_be_bytes());
        let mut out = vec![0x89, b'P', b'N', b'G', 0x0d, 0x0a, 0x1a, 0x0a];
        let mut head = Vec::new();
        head.extend_from_slice(&w.to_be_bytes());
        head.extend_from_slice(&h.to_be_bytes());
        head.extend_from_slice(&[8, 6, 0, 0, 0]);
        chunk(&mut out, b"IHDR", &head);
        chunk(&mut out, b"IDAT", &packed);
        chunk(&mut out, b"IEND", &[]);
        out
    }

    /// A picture dark on its left half and light on its right, 120 by 80.
    pub(crate) fn halves() -> Arc<PhotoPicture> {
        photo_picture(png(120, 80, |x, _| if x < 60 { [20, 20, 20, 255] } else { [240, 240, 240, 255] })).expect("a picture")
    }

    /// A frame's corners as they cross the bridge, mm.
    pub(crate) fn corners(of: [(f32, f32); 4]) -> Vec<u8> {
        of.iter().flat_map(|&(x, y)| x.to_le_bytes().into_iter().chain(y.to_le_bytes())).collect()
    }

    /// The needle points of what's sewn, mm.
    fn points(sewn: &Sewn) -> Vec<(f32, f32)> {
        sewn.points
            .chunks_exact(8)
            .map(|c| (f32::from_le_bytes([c[0], c[1], c[2], c[3]]), f32::from_le_bytes([c[4], c[5], c[6], c[7]])))
            .collect()
    }

    fn photo() -> StitchSettings {
        StitchSettings { kind: StitchKind::Photo, ..unset() }
    }

    #[test]
    fn a_picture_is_read_or_it_isnt() {
        let picture = halves();
        assert!((picture.aspect() - 80.0 / 120.0).abs() < 1e-9);
        assert!(photo_picture(b"not a picture".to_vec()).is_none());
        assert!(photo_picture(vec![0x89, b'P', b'N', b'G', 1, 2, 3]).is_none());
        assert!(photo_picture(Vec::new()).is_none());
    }

    #[test]
    fn a_picture_kept_as_text_is_the_same_picture_again() {
        let picture = halves();
        let kept = picture.kept_as();
        assert!(kept.starts_with("data:image/png;base64,"), "{}", &kept[..30]);
        let again = photo_picture_kept(kept.clone()).expect("it's a picture");
        assert_eq!((again.aspect(), again.kept_as()), (picture.aspect(), kept));
        // Sewn the same, over the same frame.
        let frame = corners([(-30.0, -20.0), (30.0, -20.0), (30.0, 20.0), (-30.0, 20.0)]);
        let (one, other) = (stitch_photo(picture, frame.clone(), photo(), 7), stitch_photo(again, frame, photo(), 7));
        assert!(one.points.len() > 1000);
        assert_eq!(one.points, other.points);
        // What isn't a picture kept isn't one.
        assert!(photo_picture_kept(String::new()).is_none());
        assert!(photo_picture_kept("data:image/png;base64,AAAA".into()).is_none());
        assert!(photo_picture_kept("https://example.com/picture.png".into()).is_none());
    }

    #[test]
    fn a_photo_is_sewn_in_rows_over_its_frame_with_more_thread_where_its_dark() {
        // 60 by 40 mm, about the middle of the hoop.
        let frame = corners([(-30.0, -20.0), (30.0, -20.0), (30.0, 20.0), (-30.0, 20.0)]);
        let sewn = stitch_photo(halves(), frame.clone(), photo(), 0x1d2238);
        let at = points(&sewn);
        assert!(at.len() > 500, "{} stitches", at.len());
        // One line of sewing, no thread cut, in the thread asked for.
        assert_eq!(sewn.pieces.len(), 1);
        assert_eq!(sewn.pieces[0].thread, 0x1d2238);
        // Inside its frame…
        assert!(at.iter().all(|&(x, y)| x.abs() <= 30.05 && y.abs() <= 20.05));
        // …and across all of it.
        let far = |f: fn(&(f32, f32)) -> f32| at.iter().map(f).fold(f32::MIN, f32::max);
        assert!(far(|p| p.0) > 27.0 && far(|p| -p.0) > 27.0 && far(|p| p.1) > 17.0 && far(|p| -p.1) > 17.0);
        // The dark half takes most of the stitches.
        let dark = at.iter().filter(|p| p.0 < 0.0).count();
        assert!(dark > (at.len() - dark) * 3, "{dark} of {} on the dark side", at.len());

        // Rows closer together: more stitches.
        let closer = stitch_photo(halves(), frame.clone(), StitchSettings { spacing_mm: Some(0.8), ..photo() }, 0);
        assert!(points(&closer).len() > at.len() * 3 / 2);
        // On dark cloth the thread is the picture's light: the other half.
        let light = points(&stitch_photo(halves(), frame, StitchSettings { dark_fabric: Some(true), ..photo() }, 0));
        let lit = light.iter().filter(|p| p.0 > 0.0).count();
        assert!(lit > (light.len() - lit) * 3, "{lit} of {} on the light side", light.len());
    }

    #[test]
    fn a_photo_goes_where_its_frame_does() {
        // Moved, and turned a quarter: its top left at the top right.
        let turned = corners([(60.0, 10.0), (60.0, 70.0), (20.0, 70.0), (20.0, 10.0)]);
        let at = points(&stitch_photo(halves(), turned, photo(), 0));
        assert!(at.len() > 500);
        assert!(at.iter().all(|&(x, y)| (19.95..=60.05).contains(&x) && (9.95..=70.05).contains(&y)));
        // The picture's dark left is at the top now.
        let dark = at.iter().filter(|p| p.1 < 40.0).count();
        assert!(dark > (at.len() - dark) * 3);
        // Turned over, left to right: the dark is on the right.
        let over = corners([(30.0, -20.0), (-30.0, -20.0), (-30.0, 20.0), (30.0, 20.0)]);
        let at = points(&stitch_photo(halves(), over, photo(), 0));
        let dark = at.iter().filter(|p| p.0 > 0.0).count();
        assert!(dark > (at.len() - dark) * 3);
    }

    #[test]
    fn a_photo_is_sewn_as_reef_in_one_wandering_line_with_its_loops_close_where_its_dark() {
        let frame = corners([(-30.0, -20.0), (30.0, -20.0), (30.0, 20.0), (-30.0, 20.0)]);
        let reef = StitchSettings { reef: Some(true), ..photo() };
        let rows = points(&stitch_photo(halves(), frame.clone(), photo(), 0x1d2238));
        let sewn = stitch_photo(halves(), frame.clone(), reef.clone(), 0x1d2238);
        let at = points(&sewn);
        // One line of running stitch, no thread cut: another sewing than
        // the rows, inside the frame, with most of it on the dark half.
        assert!(at.len() > 300 && at.len() != rows.len(), "{} stitches, {} in rows", at.len(), rows.len());
        assert_eq!(sewn.pieces.len(), 1);
        assert!(at.iter().all(|&(x, y)| x.abs() <= 30.05 && y.abs() <= 20.05));
        let dark = at.iter().filter(|p| p.0 < 0.0).count();
        assert!(dark > (at.len() - dark) * 2, "{dark} of {} on the dark side", at.len());
        // The same settings, the same line.
        assert_eq!(points(&stitch_photo(halves(), frame.clone(), reef.clone(), 0)), at);
        // Its loops further apart: fewer stitches. (And no further apart,
        // or closer, than a line can be.)
        let open = points(&stitch_photo(halves(), frame.clone(), StitchSettings { spacing_mm: Some(2.0), ..reef.clone() }, 0));
        assert!(open.len() < at.len() * 3 / 4, "{} of {}", open.len(), at.len());
        let closest = stitch_photo(halves(), frame.clone(), StitchSettings { spacing_mm: Some(0.6), ..reef.clone() }, 0);
        let closer = stitch_photo(halves(), frame.clone(), StitchSettings { spacing_mm: Some(0.1), ..reef.clone() }, 0);
        assert_eq!(closer.points, closest.points);
        // As a maze, and with its features made more of, it's another line.
        let maze = points(&stitch_photo(halves(), frame.clone(), StitchSettings { maze: Some(true), ..reef.clone() }, 0));
        assert!(maze.len() > 300 && maze != at);
        // (Of a picture with shading to stand out of: a soft dark spot
        // on a ground that lightens across.)
        let shaded = photo_picture(png(120, 80, |x, y| {
            let (dx, dy) = (x as f64 - 60.0, y as f64 - 40.0);
            let spot = 90.0 * (-(dx * dx + dy * dy) / 400.0).exp();
            let tone = (90.0 + x as f64 - spot).clamp(0.0, 255.0) as u8;
            [tone, tone, tone, 255]
        }))
        .expect("a picture");
        let plain = points(&stitch_photo(shaded.clone(), frame.clone(), StitchSettings { detail: Some(0.0), ..reef.clone() }, 0));
        let detailed = points(&stitch_photo(shaded, frame.clone(), StitchSettings { detail: Some(2.0), ..reef.clone() }, 0));
        assert!(plain.len() > 300 && detailed.len() > 300 && detailed != plain);
        // (What's Reef's is nothing to rows, and an angle nothing to Reef.)
        let said = StitchSettings { maze: Some(true), detail: Some(2.0), ..photo() };
        assert_eq!(points(&stitch_photo(halves(), frame.clone(), said, 0x1d2238)), rows);
        let turned = StitchSettings { angle: Some(45.0), ..reef };
        assert_eq!(points(&stitch_photo(halves(), frame, turned, 0)), at);
    }

    #[test]
    fn a_photo_too_small_or_with_no_frame_isnt_sewn() {
        let tiny = corners([(0.0, 0.0), (3.0, 0.0), (3.0, 2.0), (0.0, 2.0)]);
        assert!(stitch_photo(halves(), tiny, photo(), 0).points.is_empty());
        assert!(stitch_photo(halves(), Vec::new(), photo(), 0).points.is_empty());
        let three = corners([(0.0, 0.0), (30.0, 0.0), (30.0, 20.0), (0.0, 20.0)])[..24].to_vec();
        assert!(stitch_photo(halves(), three, photo(), 0).points.is_empty());
    }

    #[test]
    fn a_photos_background_is_left_bare() {
        // A dark disc on a plain light ground.
        let disc = photo_picture(png(120, 120, |x, y| {
            let (dx, dy) = (x as f64 - 60.0, y as f64 - 60.0);
            if (dx * dx + dy * dy).sqrt() < 30.0 { [30, 30, 30, 255] } else { [200, 200, 200, 255] }
        }))
        .expect("a picture");
        let frame = corners([(-30.0, -30.0), (30.0, -30.0), (30.0, 30.0), (-30.0, 30.0)]);
        let whole = points(&stitch_photo(disc.clone(), frame.clone(), photo(), 0));
        let bare = StitchSettings { remove_background: Some(true), tolerance: Some(0.3), ..photo() };
        let subject = points(&stitch_photo(disc, frame, bare, 0));
        assert!(subject.len() > 100);
        // Only the disc is sewn: nothing out at the frame's corners.
        let reach = subject.iter().map(|p| (p.0 * p.0 + p.1 * p.1).sqrt()).fold(0.0f32, f32::max);
        assert!(reach < 20.0, "{reach} mm from the middle");
        let out = whole.iter().map(|p| (p.0 * p.0 + p.1 * p.1).sqrt()).fold(0.0f32, f32::max);
        assert!(out > 35.0);
    }
}
