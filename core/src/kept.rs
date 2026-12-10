//! A design as it's kept between one opening of the app and the next:
//! everything of it, as it is, so it comes back as it was left (a text
//! still a text, a sashiko still a sashiko, what's sewn sewn the same).
//!
//! It's written as JSON, the long runs of numbers (a stroke's samples,
//! needle points, the lines round holes) as base64 of their bytes. What
//! a later version adds, an earlier file hasn't: it reads as not set. A
//! file a later version wrote in a way of its own isn't read at all.

use crate::{AfterSewn, KeptReference, StitchSettings, TextSettings};
use serde::{Deserialize, Deserializer, Serialize};

/// The way a design is written now. One written in a later way than this
/// isn't read: there'd be things in it there's no telling what to do with.
const VERSION: u32 = 1;

/// A number, where there may be none (JSON has no way to write one that
/// isn't finite): nothing, then.
pub(crate) fn number<'de, D: Deserializer<'de>>(from: D) -> Result<f64, D::Error> {
    Ok(Option::<f64>::deserialize(from)?.unwrap_or(0.0))
}

/// Bytes, written as base64.
pub(crate) mod bytes {
    use base64::Engine;
    use base64::engine::general_purpose::STANDARD;
    use serde::{Deserialize, Deserializer, Serializer};

    pub fn serialize<S: Serializer>(bytes: &[u8], to: S) -> Result<S::Ok, S::Error> {
        to.serialize_str(&STANDARD.encode(bytes))
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(from: D) -> Result<Vec<u8>, D::Error> {
        STANDARD.decode(String::deserialize(from)?).map_err(serde::de::Error::custom)
    }
}

/// Runs of bytes, each written as base64.
mod bytes_each {
    use base64::Engine;
    use base64::engine::general_purpose::STANDARD;
    use serde::ser::SerializeSeq;
    use serde::{Deserialize, Deserializer, Serializer};

    pub fn serialize<S: Serializer>(runs: &[Vec<u8>], to: S) -> Result<S::Ok, S::Error> {
        let mut each = to.serialize_seq(Some(runs.len()))?;
        for run in runs {
            each.serialize_element(&STANDARD.encode(run))?;
        }
        each.end()
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(from: D) -> Result<Vec<Vec<u8>>, D::Error> {
        Vec::<String>::deserialize(from)?
            .into_iter()
            .map(|run| STANDARD.decode(run).map_err(serde::de::Error::custom))
            .collect()
    }
}

/// A thread: what it's called, the chart it's of and its number there
/// (neither, of one of the app's own), and its color, 0xRRGGBB.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct KeptThread {
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub chart: String,
    #[serde(default)]
    pub code: String,
    pub rgb: u32,
}

/// A piece of thread: how many needle points are its, its color where
/// that isn't the object's own, and whether the machine stops before it.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct KeptPiece {
    pub count: u32,
    #[serde(default)]
    pub color: Option<u32>,
    #[serde(default)]
    pub stop: bool,
}

/// A point of a path: where it is, where the curve into it comes from and
/// where the curve out of it heads, mm; and whether those two go their
/// own ways.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct KeptPoint {
    #[serde(deserialize_with = "number")]
    pub x: f64,
    #[serde(deserialize_with = "number")]
    pub y: f64,
    #[serde(deserialize_with = "number")]
    pub in_x: f64,
    #[serde(deserialize_with = "number")]
    pub in_y: f64,
    #[serde(deserialize_with = "number")]
    pub out_x: f64,
    #[serde(deserialize_with = "number")]
    pub out_y: f64,
    #[serde(default)]
    pub split: bool,
}

/// A point of a satin column's ladder, mm, and whether it's a corner.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct KeptRung {
    #[serde(deserialize_with = "number")]
    pub x: f64,
    #[serde(deserialize_with = "number")]
    pub y: f64,
    #[serde(default)]
    pub corner: bool,
}

fn trim() -> AfterSewn {
    AfterSewn::Trim
}

/// One thing of a design, as the app has it.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct KeptObject {
    pub name: String,
    /// The stroke it's sewn of: 16 bytes a reading of the pen (`f32` x mm,
    /// y mm, pressure, width), as a stroke crosses the bridge to be sewn.
    #[serde(with = "bytes")]
    pub samples: Vec<u8>,
    pub settings: StitchSettings,
    pub thread: KeptThread,
    /// Its needle points: `f64` pairs (x mm, y mm), in sewing order.
    #[serde(with = "bytes")]
    pub stitches: Vec<u8>,
    pub pieces: Vec<KeptPiece>,
    #[serde(default)]
    pub hidden: bool,
    #[serde(default)]
    pub locked: bool,
    /// How far it's been turned, degrees.
    #[serde(default, deserialize_with = "number")]
    pub angle: f64,
    /// Its line is sewn as it is, not smoothed.
    #[serde(default)]
    pub exact: bool,
    /// The points it was placed by, and whether it goes back to the first.
    #[serde(default)]
    pub path: Option<Vec<KeptPoint>>,
    #[serde(default)]
    pub closed: bool,
    /// The ladder it was placed by, a satin column.
    #[serde(default)]
    pub column: Option<Vec<KeptRung>>,
    /// The text it is, lettering; the middle of its letters, mm; and
    /// whether it's turned over, left to right or top to bottom.
    #[serde(default)]
    pub text: Option<TextSettings>,
    #[serde(default, deserialize_with = "number")]
    pub text_x: f64,
    #[serde(default, deserialize_with = "number")]
    pub text_y: f64,
    #[serde(default)]
    pub mirrored_across: bool,
    #[serde(default)]
    pub mirrored_down: bool,
    /// The picture it's sewn from, a photo, as the engine keeps one
    /// ([`crate::PhotoPicture::kept_as`]); and whether the picture is
    /// shown beside its stitches.
    #[serde(default)]
    pub photo: Option<String>,
    #[serde(default)]
    pub photo_shown: bool,
    /// What the thread does once it's sewn.
    #[serde(default = "trim")]
    pub after: AfterSewn,
    /// The lines round the holes in it, each `f64` pairs (x mm, y mm).
    #[serde(default, with = "bytes_each")]
    pub holes: Vec<Vec<u8>>,
}

/// A design, as the app has it.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct KeptDesign {
    pub name: String,
    /// Its hoop, mm.
    #[serde(deserialize_with = "number")]
    pub hoop_w: f64,
    #[serde(deserialize_with = "number")]
    pub hoop_h: f64,
    /// The unit its sizes are shown in, the grid ruled on its cloth and
    /// the color of the cloth, each as the app calls it.
    #[serde(default)]
    pub unit: String,
    #[serde(default)]
    pub grid: Option<i32>,
    #[serde(default)]
    pub cloth: String,
    /// The weave it's previewed on, as the engine calls it. None: a
    /// cloth of its color and nothing more.
    #[serde(default)]
    pub weave: String,
    #[serde(default)]
    pub author: String,
    #[serde(default)]
    pub notes: String,
    /// When it was last changed: seconds since the start of 1970.
    #[serde(default, deserialize_with = "number")]
    pub edited: f64,
    /// What's in it, in the order it's sewn.
    #[serde(default)]
    pub objects: Vec<KeptObject>,
    /// The pictures laid on its cloth to draw over, the first under the
    /// others: not sewn.
    #[serde(default)]
    pub references: Vec<KeptReference>,
}

/// A design in a file: the way it's written, and the design.
#[derive(Serialize, Deserialize)]
struct File {
    version: u32,
    #[serde(flatten)]
    design: KeptDesign,
}

/// A design as it's written to be kept: the bytes of its file.
#[uniffi::export]
pub fn design_kept(design: KeptDesign) -> Vec<u8> {
    serde_json::to_vec(&File { version: VERSION, design }).unwrap_or_default()
}

/// The design a file has. None, of what isn't one, or of one written in
/// a later way than this reads.
#[uniffi::export]
pub fn design_of_kept(file: Vec<u8>) -> Option<KeptDesign> {
    let file: File = serde_json::from_slice(&file).ok()?;
    (file.version <= VERSION).then_some(file.design)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{SashikoPattern, StitchKind, TextAlign, TextKern, unset};

    fn bytes_of(numbers: &[f64]) -> Vec<u8> {
        numbers.iter().flat_map(|n| n.to_le_bytes()).collect()
    }

    /// A design with something of everything there is to keep.
    fn design() -> KeptDesign {
        let line = KeptObject {
            name: "Sashiko 1".into(),
            samples: (0..32).collect(),
            settings: StitchSettings {
                kind: StitchKind::Sashiko,
                sashiko: Some(SashikoPattern::Shippo),
                cell_mm: Some(6.5),
                passes: Some(3),
                guide: Some(vec![1, 2, 3]),
                motif: Some(vec![vec![4, 5], vec![]]),
                pressure_width: true,
                ..unset()
            },
            thread: KeptThread { name: "Red".into(), chart: "Madeira Polyneon".into(), code: "1624".into(), rgb: 0xc8102e },
            stitches: bytes_of(&[0.0, 0.5, -12.25, 1e-9, 3.0, 4.0]),
            pieces: vec![KeptPiece { count: 2, color: None, stop: false }, KeptPiece { count: 1, color: Some(0x102030), stop: true }],
            hidden: true,
            locked: true,
            angle: -37.5,
            exact: true,
            path: Some(vec![KeptPoint { x: 1.0, y: 2.0, in_x: 0.5, in_y: 2.0, out_x: 1.5, out_y: 2.0, split: true }]),
            closed: true,
            column: Some(vec![KeptRung { x: 3.0, y: 4.0, corner: true }, KeptRung { x: 5.0, y: 6.0, corner: false }]),
            text: None,
            text_x: 0.0,
            text_y: 0.0,
            mirrored_across: false,
            mirrored_down: false,
            photo: None,
            photo_shown: false,
            after: AfterSewn::Run,
            holes: vec![bytes_of(&[1.0, 1.0, 2.0, 2.0]), Vec::new()],
        };
        let text = KeptObject {
            name: "Olá, \"mundo\"\n".into(),
            settings: StitchSettings { kind: StitchKind::Satin, ..unset() },
            text: Some(TextSettings {
                text: "Olá\nmundo".into(),
                font: "Bebas Neue".into(),
                size_mm: 12.0,
                spacing_mm: -0.5,
                bold: true,
                italic: false,
                leading: 1.2,
                align: TextAlign::Right,
                h_scale: 110.0,
                v_scale: 90.0,
                arc_mm: -40.0,
                path: Some(vec![9, 8, 7]),
                path_closed: true,
                path_start: 0.25,
                path_end: Some(0.75),
                path_flip: true,
                kern: vec![TextKern { at: 2, mm: 0.3 }],
            }),
            text_x: 10.0,
            text_y: -20.0,
            mirrored_across: true,
            mirrored_down: true,
            photo: Some("data:image/png;base64,AAAA".into()),
            photo_shown: true,
            path: None,
            column: None,
            holes: Vec::new(),
            ..line.clone()
        };
        KeptDesign {
            name: "Rosa".into(),
            hoop_w: 130.0,
            hoop_h: 180.0,
            unit: "inch".into(),
            grid: Some(2),
            cloth: "blue".into(),
            weave: "denim".into(),
            author: "Someone".into(),
            notes: "Two lines\nof notes".into(),
            edited: 1_796_000_000.25,
            objects: vec![line, text],
            references: vec![KeptReference {
                name: "Sketch".into(),
                image: vec![0x89, b'P', b'N', b'G', 250, 251],
                place: vec![80.0, 0.0, 0.0, 40.0, -40.0, -20.0],
                strength: 0.35,
                hidden: true,
                locked: true,
                file: "sketch".into(),
                whole: r#"{"id":3,"angle":20.0}"#.into(),
            }],
        }
    }

    #[test]
    fn a_design_kept_is_read_back_as_it_was() {
        let design = design();
        let file = design_kept(design.clone());
        assert_eq!(design_of_kept(file.clone()), Some(design));
        // (Long runs of numbers are written as base64, not number by number.)
        let written = String::from_utf8(file).unwrap();
        assert!(written.contains(r#""version":1"#), "{written}");
        assert!(written.contains(r#""samples":"AAECAwQF"#), "{written}");
        // (And a picture to draw over as its file's.)
        assert!(written.contains(r#""image":"iVBOR/r7""#), "{written}");
        // A design with nothing in it, too.
        let empty = KeptDesign { objects: Vec::new(), references: Vec::new(), ..self::design() };
        assert_eq!(design_of_kept(design_kept(empty.clone())), Some(empty));
    }

    #[test]
    fn what_a_file_hasnt_is_read_as_not_set() {
        // As little as a file can say: what an earlier version might have
        // written, before there was more to an object or to a design.
        let file = br#"{"version": 1, "name": "Old", "hoop_w": 100, "hoop_h": 100, "objects": [{
            "name": "Run 1", "samples": "", "settings": {"kind": "Running"},
            "thread": {"rgb": 255}, "stitches": "", "pieces": []
        }], "something_new": [1, 2, 3]}"#;
        let design = design_of_kept(file.to_vec()).expect("it reads");
        assert_eq!((design.name.as_str(), design.hoop_w, design.grid, design.unit.as_str()), ("Old", 100.0, None, ""));
        assert_eq!((design.cloth.as_str(), design.weave.as_str()), ("", ""));
        assert!(design.references.is_empty());
        let object = &design.objects[0];
        assert_eq!(object.settings, unset());
        assert_eq!(object.after, AfterSewn::Trim);
        assert_eq!((object.hidden, object.angle, object.path.is_none(), object.holes.len()), (false, 0.0, true, 0));
        // A number that couldn't be written (JSON has none that isn't
        // finite) is none.
        let mut odd = self::design();
        odd.objects[0].angle = f64::NAN;
        odd.hoop_w = f64::INFINITY;
        let read = design_of_kept(design_kept(odd)).expect("it still reads");
        assert_eq!((read.objects[0].angle, read.hoop_w), (0.0, 0.0));
    }

    #[test]
    fn what_isnt_a_design_or_is_a_later_ones_isnt_read() {
        assert_eq!(design_of_kept(Vec::new()), None);
        assert_eq!(design_of_kept(b"<svg/>".to_vec()), None);
        assert_eq!(design_of_kept(br#"{"version": 1}"#.to_vec()), None);
        let later = String::from_utf8(design_kept(design())).unwrap().replacen(r#""version":1"#, r#""version":2"#, 1);
        assert_eq!(design_of_kept(later.into_bytes()), None);
    }
}
