//! A picture laid on the cloth to draw over: a sketch, a logo, a photo to
//! follow by hand. It isn't sewn, and no machine's file has it.
//!
//! It's the engine's own (`broidy_engine::model::Reference`): laid by it,
//! and written to a design's SVG and read from one as it keeps them, so a
//! design drawn over a picture here is one anywhere else of the engine's.

use broidy_engine::geom::Transform;
use broidy_engine::model::{Design, Hoop, Reference};
use serde::{Deserialize, Serialize};

fn usual_strength() -> f64 {
    Reference::USUAL_STRENGTH
}

/// A picture to draw over, as the app has it.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct KeptReference {
    /// What it's called, to show: what the engine calls it (the name
    /// it's been given or, until it has one, its file's).
    #[serde(default)]
    pub name: String,
    /// Its image file's bytes: a PNG or a JPEG.
    #[serde(with = "crate::kept::bytes")]
    pub image: Vec<u8>,
    /// Where it lies: the six numbers of what takes the picture as a
    /// square of one by one (its top left at nothing) to its place on the
    /// cloth, mm from the middle of the hoop (as an SVG's `matrix` has
    /// them).
    pub place: Vec<f64>,
    /// How strongly it shows: from 0, not at all, to 1, as it is.
    #[serde(default = "usual_strength", deserialize_with = "crate::kept::number")]
    pub strength: f64,
    #[serde(default)]
    pub hidden: bool,
    /// Not to be moved by hand.
    #[serde(default)]
    pub locked: bool,
    /// What its picture's file is called: what it goes by until it's
    /// called something of its own.
    #[serde(default)]
    pub file: String,
    /// The engine's own record of it, whole, as JSON. Whatever of it the
    /// app neither shows nor sets (the name it's been given elsewhere,
    /// how far it's been turned, what's added to it later) is kept by
    /// this through a save from here. Nothing, of one kept before this
    /// was.
    #[serde(default)]
    pub whole: String,
}

/// A reference of a design's, as the app has it. None, of one whose
/// picture isn't in the design.
fn kept_of(design: &Design, reference: &Reference) -> Option<KeptReference> {
    let image = design.image(reference.image)?;
    let place: [f64; 6] = reference.place.into();
    Some(KeptReference {
        name: design.reference_name(reference.id).to_string(),
        image: image.data().to_vec(),
        place: place.to_vec(),
        strength: reference.strength,
        hidden: reference.hidden,
        locked: reference.locked,
        file: image.name.clone(),
        whole: serde_json::to_string(reference).unwrap_or_default(),
    })
}

/// Where a reference lies, as the engine has it. None, of what isn't six
/// numbers.
fn place_of(kept: &KeptReference) -> Option<Transform> {
    let place: [f64; 6] = kept.place.as_slice().try_into().ok()?;
    place.iter().all(|v| v.is_finite()).then(|| place.into())
}

/// How far inside the hoop's sides a picture to draw over is laid, mm.
const SPARE: f64 = 5.0;

/// A picture (an image file's bytes) laid on the cloth to draw over, as
/// the engine lays one: in the middle of a hoop of `hoop_w` by `hoop_h`
/// mm, as large as goes whole in it with a little to spare at each side,
/// and pale enough to draw over. None, of what isn't a picture the engine
/// reads.
#[uniffi::export]
pub fn lay_reference(name: String, image: Vec<u8>, hoop_w: f64, hoop_h: f64) -> Option<KeptReference> {
    if !(hoop_w.is_finite() && hoop_h.is_finite() && hoop_w > 0.0 && hoop_h > 0.0) {
        return None;
    }
    let mut design = Design::new("");
    design.hoop = Hoop::new(hoop_w, hoop_h);
    let id = design.add_reference_in_hoop(name, image, SPARE).ok()?;
    kept_of(&design, design.reference(id)?)
}

/// Lays the app's references in a design of the engine's, in their order
/// (the first under the others), their pictures kept in it: each as the
/// engine had it, whole, but for what the app sets of it. One whose
/// picture the engine doesn't read, or that lies nowhere, is left out.
pub(crate) fn lay(references: &[KeptReference], design: &mut Design) {
    for kept in references {
        let Some(place) = place_of(kept) else { continue };
        let file = if kept.file.is_empty() { &kept.name } else { &kept.file };
        let Ok(id) = design.add_reference(file.clone(), kept.image.clone(), 1.0) else { continue };
        let Some(laid) = design.reference_mut(id) else { continue };
        // (The engine's own record of it, which of this design's
        // references and pictures it is aside.)
        if let Ok(whole) = serde_json::from_str::<Reference>(&kept.whole) {
            *laid = Reference { id: laid.id, image: laid.image, ..whole };
        }
        laid.place = place;
        laid.set_strength(kept.strength);
        laid.hidden = kept.hidden;
        laid.locked = kept.locked;
        // (And called what it was, whatever its picture's file is: two
        // laid from one file are both that file's.)
        if !kept.name.is_empty() && design.reference_name(id) != kept.name {
            design.rename_reference(id, &kept.name);
        }
    }
}

/// The references of a design of the engine's, as the app has them. One
/// whose picture isn't in the design is left out.
pub(crate) fn laid(design: &Design) -> Vec<KeptReference> {
    design.references.iter().filter_map(|reference| kept_of(design, reference)).collect()
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::photo::tests::png;

    /// A picture twice as wide as it's tall.
    pub(crate) fn sketch() -> Vec<u8> {
        png(8, 4, |x, _| [x as u8 * 30, 0, 0, 255])
    }

    /// The corners a reference lies between, from its picture's top left,
    /// clockwise, mm.
    fn corners(kept: &KeptReference) -> Vec<(f64, f64)> {
        let place = place_of(kept).expect("it lies somewhere");
        [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
            .iter()
            .map(|&(x, y)| place.apply(broidy_engine::geom::pt(x, y)))
            .map(|at| ((at.x * 1e6).round() / 1e6, (at.y * 1e6).round() / 1e6))
            .collect()
    }

    #[test]
    fn a_reference_is_laid_in_the_middle_of_the_hoop_as_large_as_fits() {
        // On a hoop taller than the picture is for its width: as wide as
        // it, but for what's spared at each side.
        let laid = lay_reference("Sketch".to_string(), sketch(), 100.0, 130.0).expect("a picture");
        assert_eq!(corners(&laid), [(-45.0, -22.5), (45.0, -22.5), (45.0, 22.5), (-45.0, 22.5)]);
        assert_eq!((laid.name.as_str(), laid.strength, laid.hidden, laid.locked), ("Sketch", 0.5, false, false));
        assert_eq!(laid.image, sketch());
        // On one wider than that: as tall as it.
        let laid = lay_reference(String::new(), sketch(), 300.0, 40.0).expect("a picture");
        assert_eq!(corners(&laid), [(-30.0, -15.0), (30.0, -15.0), (30.0, 15.0), (-30.0, 15.0)]);
        // What isn't a picture isn't laid, nor is one on no hoop.
        assert!(lay_reference(String::new(), b"not a picture".to_vec(), 100.0, 100.0).is_none());
        assert!(lay_reference(String::new(), Vec::new(), 100.0, 100.0).is_none());
        assert!(lay_reference(String::new(), sketch(), 0.0, 100.0).is_none());
        assert!(lay_reference(String::new(), sketch(), 100.0, f64::NAN).is_none());
    }

    #[test]
    fn references_go_into_a_design_of_the_engines_and_come_back_as_they_were() {
        let under = KeptReference {
            // (Moved off the middle and turned a quarter.)
            place: vec![0.0, 60.0, -30.0, 0.0, 20.0, -35.0],
            strength: 0.25,
            hidden: true,
            locked: true,
            ..lay_reference("Sketch".to_string(), sketch(), 100.0, 100.0).unwrap()
        };
        let over = lay_reference("Logo".to_string(), png(4, 4, |_, y| [0, y as u8 * 60, 0, 255]), 100.0, 100.0).unwrap();
        // One that lies nowhere, and one that's no picture, are left out.
        let nowhere = KeptReference { place: vec![1.0, 0.0, 0.0], ..over.clone() };
        let nothing = KeptReference { image: b"not a picture".to_vec(), ..over.clone() };
        let mut design = Design::new("Traced");
        lay(&[under.clone(), nowhere, over.clone(), nothing], &mut design);
        assert_eq!((design.references.len(), design.images.len()), (2, 2));
        // They aren't sewn, and aren't objects.
        assert!(design.objects.is_empty() && design.bounds().is_empty());
        let back = laid(&design);
        for (is, was) in back.iter().zip([&under, &over]) {
            // (The engine's record of each is of it as it is now.)
            assert_eq!(KeptReference { whole: String::new(), ..is.clone() }, KeptReference { whole: String::new(), ..was.clone() });
        }
        // And from there, as often as they're kept and laid again.
        let mut again = Design::new("Traced");
        lay(&back, &mut again);
        assert_eq!((laid(&again), &again.references), (back, &design.references));
        // (Shown more strongly than as it is, it's shown as it is.)
        let strong = KeptReference { strength: 3.0, ..laid(&design)[1].clone() };
        let mut design = Design::new("Traced");
        lay(&[strong], &mut design);
        assert_eq!(laid(&design)[0].strength, 1.0);
    }

    #[test]
    fn what_the_engine_has_of_a_reference_and_the_app_doesnt_set_is_kept_through_a_save() {
        // One made elsewhere: laid from a file, called something of its
        // own, turned, moved and made paler; and another from the same
        // file, left as it was laid.
        let mut design = Design::new("Traced");
        design.hoop = Hoop::new(100.0, 100.0);
        let named = design.add_reference_in_hoop("IMG_0012", sketch(), 5.0).unwrap();
        assert!(design.rename_reference(named, "Logo"));
        let turned = design.reference_mut(named).unwrap();
        turned.transform(Transform::rotate(30f64.to_radians()));
        turned.transform(Transform::translate(broidy_engine::geom::pt(12.0, -7.0)));
        turned.set_strength(0.8);
        let plain = design.add_reference_in_hoop("IMG_0012", sketch(), 5.0).unwrap();
        assert!(design.reference(named).unwrap().angle.abs() > 1.0);
        // Here it's called what it's called there: its own name, or its
        // file's.
        let had = laid(&design);
        assert_eq!((had[0].name.as_str(), had[0].file.as_str()), ("Logo", "IMG_0012"));
        assert_eq!((had[1].name.as_str(), had[1].file.as_str()), ("IMG_0012", "IMG_0012"));
        // Kept by the app as it keeps a design, hidden and made paler
        // here, and written again: the engine has it as it had it, but
        // for what was set here.
        let file = serde_json::to_string(&had).unwrap();
        let mut kept: Vec<KeptReference> = serde_json::from_str(&file).unwrap();
        assert_eq!(kept, had);
        kept[0].hidden = true;
        kept[0].strength = 0.25;
        let mut saved = Design::new("Traced");
        lay(&kept, &mut saved);
        let was = design.reference(named).unwrap();
        let is = &saved.references[0];
        assert_eq!((is.name.as_str(), is.angle, is.place, is.locked), ("Logo", was.angle, was.place, was.locked));
        assert_eq!((is.hidden, is.strength), (true, 0.25));
        assert_eq!(saved.reference_name(is.id), "Logo");
        assert_eq!(saved.image(is.image).map(|image| image.name.as_str()), Some("IMG_0012"));
        // The one with no name of its own still has none, and goes by
        // its file's; and the file's kept once for the two.
        assert_eq!(saved.references[1], Reference { id: saved.references[1].id, ..design.reference(plain).unwrap().clone() });
        assert_eq!((saved.references[1].name.as_str(), saved.reference_name(saved.references[1].id)), ("", "IMG_0012"));
        assert_eq!(saved.images.len(), 1);
        // One kept before the engine's record was, by what the app has
        // of it: called what it was.
        let old = KeptReference { file: String::new(), whole: String::new(), ..had[0].clone() };
        let mut saved = Design::new("Traced");
        lay(&[old], &mut saved);
        assert_eq!(saved.reference_name(saved.references[0].id), "Logo");
        assert_eq!((saved.references[0].place, saved.references[0].strength), (was.place, 0.8));
    }
}
