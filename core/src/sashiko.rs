//! Sashiko: the engine's patterns, as the bridge names them, and a
//! picture of one to choose it by.

use crate::curve::places_out;


/// The patterns.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub enum SashikoPattern {
    /// Hemp leaf: six-pointed stars of triangles, each with lines from
    /// its middle to its corners.
    Asanoha,
    /// Scales: triangles.
    Uroko,
    /// Tortoise shell: hexagons.
    Kikko,
    /// Well curb: pairs of lines across and down.
    Igeta,
    /// Linked manji: a key fret, on the slant.
    Sayagata,
    /// Blue ocean waves: arcs, each on the tops of the two under it.
    Seigaiha,
    /// Fishing net: waves that touch.
    Amime,
    /// Seven treasures: circles, each over a quarter of the next.
    Shippo,
    /// Arrow feathers: lines with slants between them, one way and the
    /// other by turns.
    Yabane,
    /// Rising steam: waves that swell apart and draw together.
    Tatewaku,
}

impl SashikoPattern {
    pub(crate) fn engines(self) -> broidy_engine::model::SashikoPattern {
        use broidy_engine::model::SashikoPattern as Engines;
        match self {
            SashikoPattern::Asanoha => Engines::Asanoha,
            SashikoPattern::Uroko => Engines::Uroko,
            SashikoPattern::Kikko => Engines::Kikko,
            SashikoPattern::Igeta => Engines::Igeta,
            SashikoPattern::Sayagata => Engines::Sayagata,
            SashikoPattern::Seigaiha => Engines::Seigaiha,
            SashikoPattern::Amime => Engines::Amime,
            SashikoPattern::Shippo => Engines::Shippo,
            SashikoPattern::Yabane => Engines::Yabane,
            SashikoPattern::Tatewaku => Engines::Tatewaku,
        }
    }

    pub(crate) fn of(pattern: broidy_engine::model::SashikoPattern) -> SashikoPattern {
        use broidy_engine::model::SashikoPattern as Engines;
        match pattern {
            Engines::Asanoha => SashikoPattern::Asanoha,
            Engines::Uroko => SashikoPattern::Uroko,
            Engines::Kikko => SashikoPattern::Kikko,
            Engines::Igeta => SashikoPattern::Igeta,
            Engines::Sayagata => SashikoPattern::Sayagata,
            Engines::Seigaiha => SashikoPattern::Seigaiha,
            Engines::Amime => SashikoPattern::Amime,
            Engines::Shippo => SashikoPattern::Shippo,
            Engines::Yabane => SashikoPattern::Yabane,
            Engines::Tatewaku => SashikoPattern::Tatewaku,
        }
    }
}

/// A pattern `scale` mm large as it's drawn over a box `width` by
/// `height` mm, laid out from its middle: its lines, each `f32` pairs
/// (x mm, y mm) from the box's top left corner. For a picture of the
/// pattern to choose it by.
#[uniffi::export]
pub fn sashiko_preview(pattern: SashikoPattern, width: f32, height: f32, scale: f32) -> Vec<Vec<u8>> {
    let (w, h) = ((width as f64).clamp(1.0, 500.0), (height as f64).clamp(1.0, 500.0));
    let scale = (scale as f64).clamp(1.0, 200.0);
    broidy_engine::stitch::sashiko::drawn_over(pattern.engines(), w, h, scale)
        .iter()
        .map(|line| places_out(line))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    const ALL: [SashikoPattern; 10] = [
        SashikoPattern::Asanoha,
        SashikoPattern::Uroko,
        SashikoPattern::Kikko,
        SashikoPattern::Igeta,
        SashikoPattern::Sayagata,
        SashikoPattern::Seigaiha,
        SashikoPattern::Amime,
        SashikoPattern::Shippo,
        SashikoPattern::Yabane,
        SashikoPattern::Tatewaku,
    ];

    #[test]
    fn an_area_is_sewn_as_a_sashiko_and_bordered_as_one() {
        use crate::{StitchKind, StitchSettings};
        // A disc 40 mm across, drawn by hand.
        let pen: Vec<u8> = (0..=360)
            .map(|d| (d as f32).to_radians())
            .flat_map(|t| [20.0 * t.cos(), 20.0 * t.sin(), 1.0, 1.0])
            .flat_map(f32::to_le_bytes)
            .collect();
        let of = |pattern: Option<SashikoPattern>| StitchSettings { kind: StitchKind::Sashiko, sashiko: pattern, ..crate::unset() };
        // The hemp leaf, until another's said; in one piece of thread.
        let leaf = crate::stitch_stroke(pen.clone(), of(None), 0x1D2F5F, false);
        assert_eq!(leaf.points, crate::stitch_stroke(pen.clone(), of(Some(SashikoPattern::Asanoha)), 0x1D2F5F, false).points);
        assert_eq!(leaf.pieces.len(), 1);
        assert!(leaf.points.len() / 8 > 300, "{} stitches", leaf.points.len() / 8);
        // Triangles alone are fewer stitches than triangles with leaves.
        let scales = crate::stitch_stroke(pen.clone(), of(Some(SashikoPattern::Uroko)), 0x1D2F5F, false);
        assert!(scales.points.len() * 3 < leaf.points.len() * 2);
        // Larger, fewer still; and every stitch three times, three times as many.
        let large = StitchSettings { cell_mm: Some(16.0), ..of(Some(SashikoPattern::Uroko)) };
        assert!(crate::stitch_stroke(pen.clone(), large, 0x1D2F5F, false).points.len() * 3 < scales.points.len() * 2);
        let bean = StitchSettings { passes: Some(3), ..of(Some(SashikoPattern::Uroko)) };
        assert_eq!(crate::stitch_stroke(pen.clone(), bean, 0x1D2F5F, false).points.len() / 8, 3 * (scales.points.len() / 8 - 1) + 1);
        // A border goes round what it's sewn over, as round a fill sewn
        // with no pull: a sashiko's stitches keep within its outline.
        let round = crate::border_lines(pen.clone(), Vec::new(), None, of(None), false);
        assert_eq!(round.len(), 1);
        let fill = StitchSettings { kind: StitchKind::Fill, pull_mm: Some(0.0), ..crate::unset() };
        assert_eq!(round, crate::border_lines(pen, Vec::new(), None, fill, false));
    }

    #[test]
    fn a_pattern_is_drawn_over_a_box_to_choose_it_by() {
        for pattern in ALL {
            let lines = sashiko_preview(pattern, 30.0, 24.0, 8.0);
            assert!(lines.len() >= 12, "{pattern:?}: {} lines", lines.len());
            for line in &lines {
                for pair in line.chunks_exact(8) {
                    let x = f32::from_le_bytes(pair[0..4].try_into().unwrap());
                    let y = f32::from_le_bytes(pair[4..8].try_into().unwrap());
                    assert!((-0.01..=30.01).contains(&x) && (-0.01..=24.01).contains(&y), "{pattern:?}: ({x}, {y})");
                }
            }
        }
    }
}
