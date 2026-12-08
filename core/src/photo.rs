//! A photo, sewn by its light and dark (ZigZag's Photo): one thread in
//! rows across the picture, wide where it's dark and a single line where
//! it's light.
//!
//! The picture is handed over once ([`photo_picture`]) and kept on this
//! side of the bridge; what crosses it each time the photo is sewn is its
//! frame, the four corners the picture lies between, and how it's set.

use crate::{Sewn, StitchKind, StitchSettings, keep, params_of, pieces_of, places_in};
use base64::Engine;
use std::sync::Arc;
use zigzag::document::Document;
use zigzag::params::{Kind, Params};
use zigzag::svg::{Geometry, Shape};

/// A picture to sew as a photo.
#[derive(uniffi::Object)]
pub struct PhotoPicture {
    /// As the engine keeps a design's pictures: `data:image/…;base64,`.
    source: Arc<str>,
    /// A frame of the engine's with this picture in it: what's sewn, with
    /// its corners wherever the photo's are.
    frame: Shape,
    /// How tall it is for its width.
    aspect: f64,
}

impl std::fmt::Debug for PhotoPicture {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "PhotoPicture({} bytes, {} tall a wide)", self.source.len(), self.aspect)
    }
}

impl PhotoPicture {
    /// The picture a photo's frame keeps, as a design read has it. None,
    /// of a frame with no picture or one that can't be read.
    pub(crate) fn kept(frame: &Shape) -> Option<PhotoPicture> {
        let source = frame.photo.as_ref()?;
        let aspect = zigzag::photo::picture(source).ok()?.aspect();
        (aspect.is_finite() && aspect > 0.0).then(|| PhotoPicture { source: source.source.clone(), frame: frame.clone(), aspect })
    }

    /// Its picture, as a design keeps it.
    pub(crate) fn source(&self) -> Arc<str> {
        self.source.clone()
    }

    /// The picture a design keeps as `source` (`data:image/…;base64,`).
    /// None, of what isn't a picture or can't be read.
    fn of(source: Arc<str>) -> Option<PhotoPicture> {
        // (The engine makes a photo's frame in a document: one of its own,
        // for the frame alone.)
        let mut document = Document::empty();
        let index = document.add_photo(source, (40.0, 40.0), (0.0, 0.0), &Params::default(), [0, 0, 0]).ok()?;
        PhotoPicture::kept(document.shapes.get(index)?)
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
    let kind = match image.as_slice() {
        [0x89, b'P', b'N', b'G', ..] => "png",
        [0xff, 0xd8, ..] => "jpeg",
        [b'G', b'I', b'F', b'8', ..] => "gif",
        [b'R', b'I', b'F', b'F', _, _, _, _, b'W', b'E', b'B', b'P', ..] => "webp",
        _ => return None,
    };
    let source: Arc<str> =
        format!("data:image/{kind};base64,{}", base64::engine::general_purpose::STANDARD.encode(&image)).into();
    PhotoPicture::of(source).map(Arc::new)
}

/// The picture a design was kept with ([`PhotoPicture::kept_as`]), to sew
/// as a photo again. None, of anything else.
#[uniffi::export]
pub fn photo_picture_kept(source: String) -> Option<Arc<PhotoPicture>> {
    PhotoPicture::of(source.into()).map(Arc::new)
}

/// A photo's needle points: `picture` sewn in rows over its frame, in
/// `thread` (0xRRGGBB).
///
/// `corners`: the frame, four places (`f32` pairs, mm) from the
/// picture's top left, clockwise: wherever it's been moved, turned,
/// stretched or turned over to. The rows are sewn anew at the size it is.
/// `settings`: which way the rows run from the frame's top edge (`angle`),
/// how far apart they are (`spacing_mm`, 0.8 to 4), and `contrast`,
/// `dark_fabric`, `remove_background` and `tolerance`.
///
/// Nothing, where it can't be sewn: a frame under 5 mm or over a metre
/// across, more stitches than a photo may have, or nothing of the picture
/// left once its background is gone.
#[uniffi::export]
pub fn stitch_photo(picture: Arc<PhotoPicture>, corners: Vec<u8>, settings: StitchSettings, thread: u32) -> Sewn {
    let mut sewn = Sewn { points: Vec::new(), pieces: Vec::new() };
    let ring = places_in(&corners);
    if ring.len() != 4 || ring.iter().any(|p| !(p.x.is_finite() && p.y.is_finite())) {
        return sewn;
    }
    let rgb = [(thread >> 16) as u8, (thread >> 8) as u8, thread as u8];
    let mut shape = picture.frame.clone();
    let rule = match &shape.geometry {
        Geometry::Fill { rule, .. } => *rule,
        Geometry::Stroke { .. } => zigzag::geom::FillRule::NonZero,
    };
    shape.origin = ring[0];
    shape.geometry = Geometry::Fill { rings: vec![ring], rule };
    shape.params = params_of(&StitchSettings { kind: StitchKind::Photo, ..settings });
    shape.params.kind = Some(Kind::Photo);
    (shape.color, shape.paint) = (rgb, rgb);
    shape.stitches = None;
    for piece in pieces_of(&[shape]) {
        keep(&mut sewn, piece);
    }
    sewn
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::unset;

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
