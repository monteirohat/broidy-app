//! The cloth a design is previewed on: the engine's weaves, for the app
//! to offer and to show. Only to look at: none changes a stitch.

use broidy_engine::model::Color;
use broidy_engine::weave::{Tile, Weave};
use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock};

/// A weave there is to choose: what it's kept as, and what it's called
/// (in English: the app's to translate).
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct PreviewFabric {
    pub key: String,
    pub name: String,
}

/// The largest tile there's any use asking for, places a side.
const LARGEST: u32 = 1024;

/// The weaves, in the order they're offered.
#[uniffi::export]
pub fn preview_fabrics() -> Vec<PreviewFabric> {
    Weave::ALL.into_iter().map(|weave| PreviewFabric { key: weave.key().into(), name: weave.name().into() }).collect()
}

/// How far it is from one repeat of a weave to the next, mm: what a tile
/// is across, whatever it's a tile of.
#[uniffi::export]
pub fn preview_fabric_repeat() -> f64 {
    broidy_engine::weave::REPEAT
}

/// A weave's tile in a cloth's color (0xRRGGBB): `side` × `side` places
/// from the top left, a row at a time, four bytes each (red, green, blue
/// and 255). Laid side by side, tiles show no seam. Nothing, for a weave
/// there isn't or a tile of no size.
///
/// A tile takes a moment to work out the first time, and none to color
/// again: it's kept, without a color, for as long as the app runs.
#[uniffi::export]
pub fn preview_fabric_tile(key: String, rgb: u32, side: u32) -> Vec<u8> {
    let Some(weave) = Weave::of(&key) else { return Vec::new() };
    if side == 0 {
        return Vec::new();
    }
    let side = side.min(LARGEST) as usize;
    static MADE: OnceLock<Mutex<HashMap<(Weave, usize), Arc<Tile>>>> = OnceLock::new();
    let made = MADE.get_or_init(Default::default);
    let kept = made.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).get(&(weave, side)).cloned();
    // (Worked out with nothing held: another tile isn't kept waiting.)
    let tile = kept.unwrap_or_else(|| {
        let tile = Arc::new(weave.tile(side));
        made.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).insert((weave, side), tile.clone());
        tile
    });
    tile.colored(Color::rgb((rgb >> 16) as u8, (rgb >> 8) as u8, rgb as u8))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_weave_offered_has_a_tile_in_any_color() {
        let offered = preview_fabrics();
        assert_eq!(offered.len(), 17);
        assert_eq!((offered[0].key.as_str(), offered[0].name.as_str()), ("jersey", "T-shirt"));
        assert_eq!(preview_fabric_repeat(), 8.0);
        let red = preview_fabric_tile("canvas".into(), 0xC0_30_28, 16);
        assert_eq!(red.len(), 16 * 16 * 4);
        // The same tile again, in another color: as many places, not
        // the same ones.
        let blue = preview_fabric_tile("canvas".into(), 0x28_30_C0, 16);
        assert_eq!(blue.len(), red.len());
        assert!(red[0] > red[2] && blue[2] > blue[0], "{:?} {:?}", &red[..4], &blue[..4]);
        assert_eq!(preview_fabric_tile("canvas".into(), 0xC0_30_28, 16), red);
        // None, of a weave there isn't, or of no size.
        assert!(preview_fabric_tile("tartan".into(), 0, 16).is_empty());
        assert!(preview_fabric_tile("canvas".into(), 0, 0).is_empty());
    }
}
