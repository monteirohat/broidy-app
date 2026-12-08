//! A border: the outline of a shape sewn as a running stitch twice over
//! the same holes, the way a hand digitiser's outline is.
//!
//! The rule is measured on a design whose outline its maker calls perfect
//! (the "Urso-Rei" pattern): stitches as long as they're let be on the
//! straight (2.4 mm there), shorter round a curve so that none strays more
//! than a twenty-fifth of a millimetre from it, never under a millimetre,
//! and a hole in every corner. The line is gone over twice through the
//! same holes; and it never ends in the hole it began in, where the needle
//! would go down a third time on top of the lock stitches.

use crate::{StitchKind, StitchSettings, UNITS};
use zigzag::boolean;
use zigzag::geom::{FillRule, P, Polyline};
use zigzag::svg::Geometry;

/// How long a border's stitches are on the straight until it's said, mm,
/// and how many times it goes over its line.
pub(crate) const STEP_MM: f64 = 2.4;
pub(crate) const PASSES: u32 = 2;
/// The shortest a stitch is made round a curve, mm.
const LEAST_MM: f64 = 1.0;
/// How far a stitch may pass from the curve it's sewn along, mm.
const GAP_MM: f64 = 0.04;
/// A turn of this much or more is a corner: a hole goes in it. Degrees.
const CORNER: f64 = 30.0;
/// The line is read at points this far apart, mm.
const SAMPLE_MM: f64 = 0.1;

type At = (f64, f64);

fn apart(a: At, b: At) -> f64 {
    ((a.0 - b.0).powi(2) + (a.1 - b.1).powi(2)).sqrt()
}

/// The value at `x` of what's `ys` at `xs` (which go up), straight
/// between them.
fn between(x: f64, xs: &[f64], ys: &[f64]) -> f64 {
    let k = xs.partition_point(|&v| v < x).clamp(1, xs.len() - 1);
    let span = xs[k] - xs[k - 1];
    let t = if span > 1e-12 { ((x - xs[k - 1]) / span).clamp(0.0, 1.0) } else { 1.0 };
    ys[k - 1] + (ys[k] - ys[k - 1]) * t
}

/// A line at points evenly spaced along it, about [`SAMPLE_MM`] apart, and
/// how far along it each is.
fn sampled(line: &[At]) -> (Vec<At>, Vec<f64>) {
    let mut along = vec![0.0];
    for w in line.windows(2) {
        along.push(along[along.len() - 1] + apart(w[0], w[1]));
    }
    let whole = along[along.len() - 1];
    if whole < 1e-9 {
        return (vec![line[0]], vec![0.0]);
    }
    let count = ((whole / SAMPLE_MM).ceil() as usize + 1).max(2);
    let (xs, ys): (Vec<f64>, Vec<f64>) = line.iter().copied().unzip();
    let s: Vec<f64> = (0..count).map(|k| whole * k as f64 / (count - 1) as f64).collect();
    (s.iter().map(|&at| (between(at, &along, &xs), between(at, &along, &ys))).collect(), s)
}

/// Where the needle goes down along an open line (mm), its ends among
/// them: the stitches no longer than `most`, and which of the holes are
/// in corners.
fn holes(line: &[At], most: f64) -> Vec<(At, bool)> {
    let least = LEAST_MM.min(most);
    let (p, s) = sampled(line);
    let n = p.len();
    if n < 2 {
        return vec![(line[0], false), (line[line.len() - 1], false)];
    }
    // Which way the line goes from each point to the next, never jumping
    // a whole turn from one to the next.
    let mut ang: Vec<f64> = Vec::with_capacity(n - 1);
    for w in p.windows(2) {
        let mut a = (w[1].1 - w[0].1).atan2(w[1].0 - w[0].0);
        if let Some(&before) = ang.last() {
            while a - before > std::f64::consts::PI {
                a -= std::f64::consts::TAU;
            }
            while a - before < -std::f64::consts::PI {
                a += std::f64::consts::TAU;
            }
        }
        ang.push(a);
    }
    let last_ang = ang.len() - 1;
    // How far it turns about each point, over 0.4 mm either side.
    let k = (0.4 / SAMPLE_MM).round().max(1.0) as usize;
    let mut turn = vec![0.0; n];
    for i in 1..n - 1 {
        let (a0, a1) = (ang[i.saturating_sub(k)], ang[(i + k - 1).min(last_ang)]);
        turn[i] = (a1 - a0).to_degrees().abs();
    }
    // The corners: where a run of points that turn enough breaks most.
    let mut corners = vec![0usize];
    let mut i = 1;
    while i < n - 1 {
        if turn[i] > CORNER {
            let mut j = i;
            while j + 1 < n - 1 && turn[j + 1] > CORNER {
                j += 1;
            }
            let breaks = |x: usize| (ang[x.min(last_ang)] - ang[x - 1]).abs();
            let m = (i..=j).fold(i, |best, x| if breaks(x) > breaks(best) { x } else { best });
            let before = corners[corners.len() - 1];
            if s[m] - s[before] >= least {
                corners.push(m);
            } else if corners.len() > 1 && turn[m] > turn[before] {
                // (Two corners on top of each other: the sharper one.)
                let at = corners.len() - 1;
                corners[at] = m;
            }
            i = j + 1;
        } else {
            i += 1;
        }
    }
    if s[n - 1] - s[corners[corners.len() - 1]] >= least || corners.len() == 1 {
        corners.push(n - 1);
    } else {
        let at = corners.len() - 1;
        corners[at] = n - 1;
    }
    // How tightly it curves at each point (one over the radius), over
    // half a mm either side.
    let w = (0.5 / SAMPLE_MM).round().max(1.0) as usize;
    let mut curve = vec![0.0; n];
    for (i, bent) in curve.iter_mut().enumerate() {
        let (a, b) = (i.saturating_sub(w), (i + w - 1).min(last_ang));
        if b > a {
            *bent = (ang[b] - ang[a]).abs() / (s[(b + 1).min(n - 1)] - s[a]).max(1e-6);
        }
    }
    let at = |along: f64| -> At {
        let (xs, ys): (Vec<f64>, Vec<f64>) = p.iter().copied().unzip();
        (between(along, &s, &xs), between(along, &s, &ys))
    };
    let mut out = vec![(p[0], false)];
    for pair in corners.windows(2) {
        let (a, b) = (pair[0], pair[1]);
        let stretch = &s[a..=b];
        let mut bent = curve[a..=b].to_vec();
        // (Near a corner, the corner's own turn isn't a curve.)
        let edge = (0.5 / SAMPLE_MM).round() as usize;
        if bent.len() > 2 * edge + 2 {
            let (first, last) = (bent[edge], bent[bent.len() - edge - 1]);
            let len = bent.len();
            bent[..edge].fill(first);
            bent[len - edge..].fill(last);
        }
        let step: Vec<f64> = bent.iter().map(|&c| (8.0 * GAP_MM / c.max(1e-6)).sqrt().clamp(least, most)).collect();
        // A stitch ahead and one behind: the shortest step there is near.
        let near = (1.0 / SAMPLE_MM).round() as usize;
        let step: Vec<f64> = (0..step.len())
            .map(|i| step[i.saturating_sub(near)..(i + near + 1).min(step.len())].iter().copied().fold(f64::MAX, f64::min))
            .collect();
        // How many stitches along the stretch each point is.
        let mut count = vec![0.0];
        for (k, w) in stretch.windows(2).enumerate() {
            count.push(count[count.len() - 1] + (w[1] - w[0]) / step[k]);
        }
        let whole = count[count.len() - 1];
        let placed = |stitches: usize| -> Vec<f64> {
            (1..=stitches).map(|k| between(whole * k as f64 / stitches as f64, &count, stretch)).collect()
        };
        let spans = |places: &[f64]| -> (f64, f64) {
            let mut from = stretch[0];
            let (mut short, mut long) = (f64::MAX, 0.0f64);
            for &to in places {
                (short, long) = (short.min(to - from), long.max(to - from));
                from = to;
            }
            (short, long)
        };
        // Rounding up leaves short stitches (2.1 steps would be three of
        // seven tenths): one fewer at a time while the shortest is under
        // the least, unless that makes one too long.
        let mut stitches = ((whole - 1e-9).ceil() as usize).max(1);
        while stitches > 1 {
            if spans(&placed(stitches)).0 >= 0.95 * least || spans(&placed(stitches - 1)).1 > 1.02 * most {
                break;
            }
            stitches -= 1;
        }
        out.extend(placed(stitches).into_iter().map(|along| (at(along), false)));
        // The stretch ends in its corner (or the line's end), exactly.
        let end = out.len() - 1;
        out[end] = (p[b], b + 1 < n);
    }
    out
}

/// How much a closed line turns at each of its points, degrees.
fn turning(ring: &[At], i: usize) -> f64 {
    let n = ring.len();
    let (a, b, c) = (ring[(i + n - 1) % n], ring[i], ring[(i + 1) % n]);
    let (from, to) = ((b.1 - a.1).atan2(b.0 - a.0), (c.1 - b.1).atan2(c.0 - b.0));
    let mut turn = (to - from).to_degrees().abs();
    if turn > 180.0 {
        turn = 360.0 - turn;
    }
    turn
}

/// A border's needle points, in the order they're sewn (engine units):
/// along `path`, which is a shape's outline where it ends where it began,
/// `passes` times over the same holes, the stitches no longer than `most`
/// mm.
///
/// A shape's outline is gone round as many times, from a hole away from
/// its corners, and (gone round more than once) stops one hole short of
/// where it began; a line is gone along and back, and stops one short of
/// its start where it would end there.
pub(crate) fn sewn(path: &[P], most: f64, passes: u32, closes: f64) -> Polyline {
    let passes = passes.clamp(1, 5) as usize;
    let most = if most.is_finite() { most.clamp(0.5, 12.0) } else { STEP_MM };
    let mut line: Vec<At> = Vec::with_capacity(path.len());
    for q in path {
        let at = (q.x / UNITS, q.y / UNITS);
        if at.0.is_finite() && at.1.is_finite() && line.last().is_none_or(|&last| apart(last, at) > 1e-6) {
            line.push(at);
        }
    }
    if line.len() < 2 {
        return Vec::new();
    }
    let out = |holes: Vec<At>| -> Polyline { holes.into_iter().map(|(x, y)| P::new(x * UNITS, y * UNITS)).collect() };
    let round = line.len() > 3 && apart(line[0], line[line.len() - 1]) < closes / UNITS;
    if !round {
        let there: Vec<At> = holes(&line, most).into_iter().map(|(at, _)| at).collect();
        let mut all = there.clone();
        for pass in 1..passes {
            if pass % 2 == 1 {
                all.extend(there.iter().rev().skip(1));
            } else {
                all.extend(there.iter().skip(1));
            }
        }
        // (Back where it began, it stops a hole short of it.)
        if passes % 2 == 0 && all.len() > 2 {
            all.pop();
        }
        return out(all);
    }
    // A shape's outline: from its sharpest corner, if it has one, so the
    // place the reading of it begins and ends is a hole anyway.
    line.pop();
    let sharpest = (0..line.len()).fold(0, |best, i| if turning(&line, i) > turning(&line, best) { i } else { best });
    if turning(&line, sharpest) > CORNER {
        line.rotate_left(sharpest);
    }
    line.push(line[0]);
    let mut ring = holes(&line, most);
    ring.pop();
    if ring.len() < 3 {
        return Vec::new();
    }
    // It's begun in the hole furthest from a corner (and from where the
    // reading began): in the middle of a straight or a curve.
    let count = ring.len();
    let marks: Vec<usize> = (0..count).filter(|&i| i == 0 || ring[i].1).collect();
    let far = |i: usize| marks.iter().map(|&m| (i + count - m).min(m + count - i) % count).map(|d| d.min(count - d)).min().unwrap_or(0);
    let start = (0..count).fold(0, |best, i| if far(i) > far(best) { i } else { best });
    let once: Vec<At> = (0..count).map(|k| ring[(start + k) % count].0).collect();
    let mut all = Vec::with_capacity(count * passes + 1);
    for _ in 0..passes {
        all.extend(once.iter().copied());
    }
    if passes == 1 {
        // (Once round, it's closed.)
        all.push(once[0]);
    }
    out(all)
}

/// The least there is of an outline for a border to go round it, engine
/// units: less, and its few stitches would only be a knot.
const LEAST_ROUND: f64 = 40.0;

/// The outlines of what `rings` cover, tidied (where they cross
/// themselves or each other, the outside of it all), each back to its
/// first point, as places cross the bridge: a part's outside, then the
/// lines round the holes in it, then the next part's.
fn rounds(rings: &[Polyline], rule: FillRule) -> Vec<Vec<u8>> {
    let mut out = Vec::new();
    for ring in boolean::parts(rings, rule).into_iter().flatten() {
        let round: f64 = (0..ring.len()).map(|i| ring[i].dist(ring[(i + 1) % ring.len()])).sum();
        if ring.len() < 3 || round < LEAST_ROUND {
            continue;
        }
        let mut bytes = Vec::with_capacity((ring.len() + 1) * 8);
        for q in ring.iter().chain(ring.first()) {
            bytes.extend_from_slice(&((q.x / UNITS) as f32).to_le_bytes());
            bytes.extend_from_slice(&((q.y / UNITS) as f32).to_le_bytes());
        }
        out.push(bytes);
    }
    out
}

/// The lines a border goes along round something drawn, as it's sewn
/// ([`crate::stitch_area`]'s `samples`, `holes`, `settings` and `exact`;
/// `column`, [`crate::stitch_column`]'s pairs, of a satin placed as one):
/// round what a fill covers and round each hole in it, round a satin's
/// column from edge to edge. Each `f32` pairs (x mm, y mm), back to its
/// first point: a [`StitchKind::Border`]'s line, and the others it has.
/// None, of what's a line itself (a running stitch has no outline).
#[uniffi::export]
pub fn border_lines(samples: Vec<u8>, holes: Vec<Vec<u8>>, column: Option<Vec<u8>>, settings: StitchSettings, exact: bool) -> Vec<Vec<u8>> {
    // A column's two edges, as the outline of what's between them.
    let between = |a: &Polyline, b: &Polyline| -> Vec<Vec<u8>> {
        let ring: Polyline = a.iter().chain(b.iter().rev()).copied().collect();
        rounds(&[ring], FillRule::NonZero)
    };
    if settings.kind == StitchKind::Satin
        && let Some(pairs) = column.as_deref()
    {
        return match &crate::ladder(&crate::ladder_pairs(pairs))[..] {
            [(a, _), (b, _), ..] => between(a, b),
            _ => Vec::new(),
        };
    }
    if !settings.kind.area() && settings.kind != StitchKind::Satin {
        return Vec::new();
    }
    let holes: Vec<Polyline> = holes.iter().map(|hole| crate::places_in(hole)).filter(|hole| hole.len() >= 3).collect();
    // (A sashiko's outline is the outline of what it's sewn over.)
    let settings = if settings.kind == StitchKind::Sashiko { StitchSettings { kind: StitchKind::Fill, ..settings } } else { settings };
    match crate::drawn(&crate::read_samples(&samples), &settings, exact, &holes) {
        Some((Geometry::Fill { rings, rule }, _, _)) => rounds(&rings, rule),
        // A satin with a width of its own at each point: its two sides
        // are its first two lines.
        Some((Geometry::Stroke { lines, .. }, params, _)) if params.rails.is_some() => match &lines[..] {
            [(a, _), (b, _), ..] => between(a, b),
            _ => Vec::new(),
        },
        // One as wide all along: so far either side of its line.
        Some((Geometry::Stroke { lines, width }, _, _)) => match lines.first() {
            Some((line, _)) => {
                let rails = crate::rails_of_widths(line, &vec![width; line.len()]);
                between(&rails.a, &rails.b)
            }
            None => Vec::new(),
        },
        None => Vec::new(),
    }
}

/// [`border_lines`], of outlines as they are (each `f32` pairs, mm): the
/// letters of a text ([`crate::text_outline`]'s lines, and whether what's
/// between them is filled where a line from there crosses them an odd
/// number of times), a photo's frame.
#[uniffi::export]
pub fn border_lines_round(outlines: Vec<Vec<u8>>, even_odd: bool) -> Vec<Vec<u8>> {
    let rings: Vec<Polyline> = outlines.iter().map(|ring| crate::places_in(ring)).filter(|ring| ring.len() >= 3).collect();
    rounds(&rings, if even_odd { FillRule::EvenOdd } else { FillRule::NonZero })
}

/// The thread a border is sewn in round something sewn in `rgb`
/// (0xRRGGBB): a dark tone of the same color, not black (round a caramel
/// bear, a dark brown). As dark as a third of the way from black to white
/// is to the eye, and darker than that round what's dark already, so it
/// shows.
#[uniffi::export]
pub fn border_thread(rgb: u32) -> u32 {
    let channel = |shift: u32| ((rgb >> shift) & 0xff) as f64 / 255.0;
    let linear = |c: f64| if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) };
    let (r, g, b) = (linear(channel(16)), linear(channel(8)), linear(channel(0)));
    let x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047;
    let y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    let z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883;
    let f = |t: f64| if t > 0.008856 { t.cbrt() } else { 7.787 * t + 16.0 / 116.0 };
    let (light, a, bb) = (116.0 * f(y) - 16.0, 500.0 * (f(x) - f(y)), 200.0 * (f(y) - f(z)));
    // Lightness 32 of 100, its color nine tenths as strong; three fifths
    // as light as it was, where that's darker still.
    let (light, a, bb) = (light.mul_add(0.6, 0.0).min(32.0), a * 0.9, bb * 0.9);
    let fy = (light + 16.0) / 116.0;
    let (fx, fz) = (fy + a / 500.0, fy - bb / 200.0);
    let back = |t: f64| if t.powi(3) > 0.008856 { t.powi(3) } else { (t - 16.0 / 116.0) / 7.787 };
    let (x, y, z) = (back(fx) * 0.95047, back(fy), back(fz) * 1.08883);
    let shown = |c: f64| {
        let c = c.clamp(0.0, 1.0);
        let c = if c <= 0.0031308 { 12.92 * c } else { 1.055 * c.powf(1.0 / 2.4) - 0.055 };
        (c * 255.0).round() as u32
    };
    (shown(3.2406 * x - 1.5372 * y - 0.4986 * z) << 16)
        | (shown(-0.9689 * x + 1.8758 * y + 0.0415 * z) << 8)
        | shown(0.0557 * x - 0.2040 * y + 1.0570 * z)
}

#[cfg(test)]
mod tests {
    use super::*;

    const CLOSES: f64 = 5.0;

    fn units(line: &[At]) -> Polyline {
        line.iter().map(|&(x, y)| P::new(x * UNITS, y * UNITS)).collect()
    }

    /// The lengths of the stitches between needle points, mm.
    fn stitches(sewn: &[P]) -> Vec<f64> {
        sewn.windows(2).map(|w| w[0].dist(w[1]) / UNITS).collect()
    }

    /// A round of `radius` mm, as an outline: back to its first point.
    fn round(radius: f64) -> Polyline {
        let mut ring: Vec<At> = (0..360).map(|d| (d as f64).to_radians()).map(|t| (radius * t.cos(), radius * t.sin())).collect();
        ring.push(ring[0]);
        units(&ring)
    }

    #[test]
    fn a_straight_line_is_sewn_in_even_stitches_as_long_as_theyre_let_be() {
        let once = sewn(&units(&[(0.0, 0.0), (30.0, 0.0)]), 2.4, 1, CLOSES);
        let lengths = stitches(&once);
        // 30 mm in thirteen stitches of 2.31: none over 2.4, all alike.
        assert_eq!(lengths.len(), 13);
        assert!(lengths.iter().all(|&l| (l - 30.0 / 13.0).abs() < 0.01), "{lengths:?}");
        assert_eq!((once[0], once[13]), (P::new(0.0, 0.0), P::new(300.0, 0.0)));
        // Shorter, where shorter is asked for.
        let shorter = stitches(&sewn(&units(&[(0.0, 0.0), (30.0, 0.0)]), 1.5, 1, CLOSES));
        assert_eq!(shorter.len(), 20);
    }

    #[test]
    fn a_line_gone_over_twice_goes_back_through_its_holes_and_stops_one_short() {
        let line = units(&[(0.0, 0.0), (30.0, 0.0)]);
        let once = sewn(&line, 2.4, 1, CLOSES);
        let twice = sewn(&line, 2.4, 2, CLOSES);
        // There and back, but for the last stitch: 14 holes, then 12 of
        // them again.
        assert_eq!(twice.len(), 2 * once.len() - 2);
        assert!(twice.iter().all(|q| once.iter().any(|h| h.dist(*q) < 1e-6)), "a hole of its own on the way back");
        assert!(twice[twice.len() - 1].dist(once[1]) < 1e-6);
        assert!(twice[twice.len() - 1].dist(twice[0]) > 10.0);
        // Three times, it ends at its far end.
        let thrice = sewn(&line, 2.4, 3, CLOSES);
        assert_eq!(thrice.len(), 3 * once.len() - 2);
        assert!(thrice[thrice.len() - 1].dist(P::new(300.0, 0.0)) < 1e-6);
    }

    #[test]
    fn stitches_shorten_round_a_curve_and_more_round_a_tighter_one() {
        // Round a wide curve, as long as on the straight; about 2 mm at a
        // radius of 12, and 1.3 at one of 5; never under a millimetre.
        let median = |radius: f64| {
            let mut lengths = stitches(&sewn(&round(radius), 2.4, 1, CLOSES));
            lengths.sort_by(f64::total_cmp);
            lengths[lengths.len() / 2]
        };
        assert!((2.25..=2.41).contains(&median(40.0)), "{}", median(40.0));
        assert!((1.8..=2.1).contains(&median(12.0)), "{}", median(12.0));
        assert!((1.15..=1.45).contains(&median(5.0)), "{}", median(5.0));
        assert!((0.95..=1.1).contains(&median(1.5)), "{}", median(1.5));
        let all = stitches(&sewn(&round(5.0), 2.4, 2, CLOSES));
        assert!(all.iter().all(|&l| (0.9..=2.45).contains(&l)), "{all:?}");
    }

    #[test]
    fn a_shape_is_gone_round_twice_through_the_same_holes_with_one_in_each_corner() {
        // A box, 30 by 20 mm.
        let box_ = units(&[(-15.0, -10.0), (15.0, -10.0), (15.0, 10.0), (-15.0, 10.0), (-15.0, -10.0)]);
        let once = sewn(&box_, 2.4, 1, CLOSES);
        let twice = sewn(&box_, 2.4, 2, CLOSES);
        // Once round, it's closed: it ends where it began.
        assert!(once[0].dist(once[once.len() - 1]) < 1e-6);
        let holes = once.len() - 1;
        // 100 mm of outline: 13 stitches a long side, 9 a short one.
        assert_eq!(holes, 2 * (13 + 9));
        // A hole in each corner (to the twentieth of a mm it's read at).
        for corner in [(-150.0, -100.0), (150.0, -100.0), (150.0, 100.0), (-150.0, 100.0)] {
            let corner = P::new(corner.0, corner.1);
            assert!(once.iter().any(|q| q.dist(corner) < 0.6), "no hole in the corner at {corner:?}");
        }
        assert!(stitches(&once).iter().all(|&l| (2.2..=2.41).contains(&l)));
        // Twice round: every hole twice, and no more. It doesn't end in
        // the hole it began in, but one short of it.
        assert_eq!(twice.len(), 2 * holes);
        for q in &twice {
            assert_eq!(twice.iter().filter(|h| h.dist(*q) < 1e-6).count(), 2);
        }
        assert!(twice[twice.len() - 1].dist(twice[0]) > 20.0);
        // It begins in the middle of a side, not in a corner.
        let from_corner = |q: P| [(-150.0, -100.0), (150.0, -100.0), (150.0, 100.0), (-150.0, 100.0)]
            .iter()
            .map(|&(x, y)| q.dist(P::new(x, y)))
            .fold(f64::MAX, f64::min);
        assert!(from_corner(twice[0]) > 80.0, "it begins {} from a corner", from_corner(twice[0]) / UNITS);
    }

    /// Places as they cross the bridge, and a pen's path through them.
    fn places(line: &[(f32, f32)]) -> Vec<u8> {
        line.iter().flat_map(|&(x, y)| [x, y]).flat_map(f32::to_le_bytes).collect()
    }

    fn pen(line: &[(f32, f32)]) -> Vec<u8> {
        line.iter().flat_map(|&(x, y)| [x, y, 1.0, 1.0]).flat_map(f32::to_le_bytes).collect()
    }

    fn read(bytes: &[u8]) -> Vec<(f32, f32)> {
        bytes
            .chunks_exact(8)
            .map(|c| (f32::from_le_bytes(c[0..4].try_into().unwrap()), f32::from_le_bytes(c[4..8].try_into().unwrap())))
            .collect()
    }

    /// How long a line is, mm.
    fn long(line: &[(f32, f32)]) -> f32 {
        line.windows(2).map(|w| (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1)).sum()
    }

    fn of(kind: StitchKind) -> StitchSettings {
        StitchSettings { kind, ..crate::unset() }
    }

    #[test]
    fn a_fill_is_bordered_round_its_edge_and_round_the_holes_in_it() {
        // A disc 40 mm across, with a hole 10 mm square in it.
        let disc: Vec<(f32, f32)> = (0..=360).map(|d| (d as f32).to_radians()).map(|t| (20.0 * t.cos(), 20.0 * t.sin())).collect();
        let hole = [(-5.0, -5.0), (5.0, -5.0), (5.0, 5.0), (-5.0, 5.0)];
        let whole = border_lines(pen(&disc), Vec::new(), None, of(StitchKind::Fill), true);
        assert_eq!(whole.len(), 1);
        let lines = border_lines(pen(&disc), vec![places(&hole)], None, of(StitchKind::Fill), true);
        assert_eq!(lines.len(), 2);
        let (edge, inner) = (read(&lines[0]), read(&lines[1]));
        // Each back where it began: round the disc, and round the hole.
        assert_eq!((edge[0], inner[0]), (edge[edge.len() - 1], inner[inner.len() - 1]));
        assert!((long(&edge) - 40.0 * std::f32::consts::PI).abs() < 0.5, "{}", long(&edge));
        assert!((long(&inner) - 40.0).abs() < 0.1, "{}", long(&inner));
        // Sewn as a border, the one its line and the other a line it has
        // besides: two pieces of thread, twice round each.
        let sewn = crate::stitch_area(pen(&edge), vec![lines[1].clone()], of(StitchKind::Border), 0x63460a, true);
        assert_eq!(sewn.pieces.len(), 2);
        let (round, square) = (sewn.pieces[0].points as usize, sewn.pieces[1].points as usize);
        // (Round the disc at a radius of 20, stitches of 2.4 mm; round
        // the hole, five to a side.)
        assert!((100..=112).contains(&round), "{round} stitches round the disc");
        assert_eq!(square, 2 * 4 * 5);
        let stitches = read(&sewn.points);
        for w in stitches[..round].windows(2).chain(stitches[round..].windows(2)) {
            let length = (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1);
            assert!((0.95..=2.45).contains(&length), "a stitch of {length} mm");
        }
    }

    #[test]
    fn a_border_is_sewn_as_long_and_as_often_as_its_set() {
        let outline = pen(&[(-15.0, -10.0), (15.0, -10.0), (15.0, 10.0), (-15.0, 10.0), (-15.0, -10.0)]);
        let count = |settings: StitchSettings| crate::stitch_stroke(outline.clone(), settings, 0, true).points.len() / 8;
        // Until it's said: 2.4 mm, twice over (44 holes round, each twice).
        assert_eq!(count(of(StitchKind::Border)), 88);
        assert_eq!(count(StitchSettings { passes: Some(1), ..of(StitchKind::Border) }), 45);
        assert_eq!(count(StitchSettings { passes: Some(3), ..of(StitchKind::Border) }), 132);
        // Shorter stitches: more of them.
        assert_eq!(count(StitchSettings { length_mm: Some(1.25), ..of(StitchKind::Border) }), 2 * 2 * (24 + 16));
    }

    #[test]
    fn a_satin_is_bordered_round_its_column_and_a_line_not_at_all() {
        // A satin 4 mm wide, 30 mm along: its border is 30 by 4.
        let line = pen(&[(0.0, 0.0), (10.0, 0.0), (20.0, 0.0), (30.0, 0.0)]);
        let satin = StitchSettings { width_mm: Some(4.0), ..of(StitchKind::Satin) };
        let lines = border_lines(line.clone(), Vec::new(), None, satin, true);
        assert_eq!(lines.len(), 1);
        let ring = read(&lines[0]);
        assert!((long(&ring) - 68.0).abs() < 0.1, "{}", long(&ring));
        assert!(ring.iter().all(|&(x, y)| (-0.01..=30.01).contains(&x) && (y.abs() - 2.0).abs() < 0.01), "{ring:?}");
        // One placed as a column: from edge to edge of it.
        let pairs: Vec<u8> = [[0.0f32, -3.0, 1.0, 0.0, 3.0, 1.0], [30.0, -3.0, 1.0, 30.0, 3.0, 1.0]].concat().into_iter().flat_map(f32::to_le_bytes).collect();
        let column = border_lines(Vec::new(), Vec::new(), Some(pairs), of(StitchKind::Satin), true);
        assert_eq!(column.len(), 1);
        assert!((long(&read(&column[0])) - 72.0).abs() < 0.1);
        // A running stitch has nothing round it; nor has a border.
        assert!(border_lines(line.clone(), Vec::new(), None, of(StitchKind::Running), true).is_empty());
        assert!(border_lines(line, Vec::new(), None, of(StitchKind::Border), true).is_empty());
    }

    #[test]
    fn outlines_that_overlap_are_bordered_round_the_outside_of_them_all() {
        // Two boxes 10 mm square, one half over the other, and a third
        // apart from them: two borders, the first round both.
        let one = places(&[(0.0, 0.0), (10.0, 0.0), (10.0, 10.0), (0.0, 10.0)]);
        let other = places(&[(5.0, 0.0), (15.0, 0.0), (15.0, 10.0), (5.0, 10.0)]);
        let apart = places(&[(30.0, 0.0), (40.0, 0.0), (40.0, 10.0), (30.0, 10.0)]);
        let mut lines: Vec<f32> = border_lines_round(vec![one, other, apart], false).iter().map(|line| long(&read(line))).collect();
        lines.sort_by(f32::total_cmp);
        assert_eq!(lines.len(), 2);
        assert!((lines[0] - 40.0).abs() < 0.01 && (lines[1] - 50.0).abs() < 0.01, "{lines:?}");
        // Too little to sew round: none.
        let speck = places(&[(0.0, 0.0), (0.5, 0.0), (0.5, 0.5), (0.0, 0.5)]);
        assert!(border_lines_round(vec![speck], false).is_empty());
    }

    #[test]
    fn a_border_is_a_dark_tone_of_what_it_goes_round() {
        // Round the caramel bear, a dark brown.
        assert_eq!(border_thread(0xd0a660), 0x63460a);
        // Never lighter than what it goes round, and not black either.
        let light = |rgb: u32| (rgb >> 16 & 0xff) * 299 + (rgb >> 8 & 0xff) * 587 + (rgb & 0xff) * 114;
        for rgb in [0xffffffu32, 0xd62828, 0x1d2f5f, 0x2e8b57, 0x303030, 0xf2c94c] {
            let border = border_thread(rgb);
            assert!(light(border) < light(rgb), "{border:06x} round {rgb:06x}");
            assert_ne!(border, 0);
        }
    }
}
