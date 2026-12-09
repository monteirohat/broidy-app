//! What's likely to go wrong when a design is sewn: the engine's checks,
//! of the design as it is here (its objects as they were drawn, and
//! their stitches as they are).

use crate::export::{ExportObject, kept_object, plan_with};
use broidy_engine::checks::{self, Problem, Severity};
use broidy_engine::model::{Design, Hoop, ObjectId};
use std::collections::HashMap;

/// How much an issue matters.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum IssueLevel {
    /// It can't be sewn as it is.
    Error,
    /// It can be sewn, and is likely to come out badly.
    Warning,
    /// Worth knowing.
    Note,
}

/// What an issue is. What's measured of each is in
/// [`DesignIssue::values`], in the order said here (mm, but where it's a
/// number of stitches or of threads).
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum IssueKind {
    /// The design is bigger than the hoop: its width and height, and
    /// the hoop's.
    TooBigForHoop,
    /// It would fit the hoop, but reaches past its edge where it is.
    OutsideHoop,
    /// A stitch longer than machines sew: its length.
    LongStitch,
    /// A length of thread too short to hold: its stitches, its length.
    ShortRun,
    /// More thread in one place than the cloth takes: mm of it to the mm².
    Dense,
    /// A satin too narrow to sew cleanly: its width.
    NarrowSatin,
    /// A satin too wide for stitches that aren't split: its width.
    WideSatin,
    /// A fill too small to hold a row of stitches: how far across.
    TinyFill,
    /// More threads than a machine's file can name: how many.
    TooManyThreads,
    /// Lettering too small to read once it's sewn: how tall its capitals.
    SmallLettering,
    /// A fill so narrow that satin along it would sew cleaner: its width.
    NarrowFill,
    /// A sliver of cloth left showing between this fill and one sewn
    /// before it: its width.
    Gap,
    /// Thread sewn across the open, where nothing sewn after covers
    /// it: how much.
    TravelShows,
    /// Needle holes in a row in all but the same place: how many.
    Knot,
    /// A motif too small for its figure to be made out: how far across.
    SmallMotif,
    /// Stitches a machine that drops short stitches would drop: how
    /// many, and the shortest.
    ShortStitch,
    /// Stitches one after another so short the thread frays: how many,
    /// and what they average.
    TinyStitches,
    /// A fill wholly under fills sewn after it.
    Covered,
}

/// Something found wrong with a design.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct DesignIssue {
    pub level: IssueLevel,
    pub kind: IssueKind,
    /// Which of the objects it's about, from 0 in the order they were
    /// handed over: none, the design as a whole.
    pub object: Option<u32>,
    /// What's measured of it: see [`IssueKind`].
    pub values: Vec<f64>,
    /// In how many places of the object it was found (the one said is
    /// the worst of them).
    pub places: u32,
}

/// What a problem is to an app, and what's measured of it. None: not
/// one that's said here (a design drawn off the middle of its hoop is
/// where its drawer put it).
fn said(problem: &Problem) -> Option<(IssueKind, Vec<f64>)> {
    Some(match problem {
        Problem::TooBigForHoop { width, height, hoop_width, hoop_height } => (IssueKind::TooBigForHoop, vec![*width, *height, *hoop_width, *hoop_height]),
        Problem::OutsideHoop => (IssueKind::OutsideHoop, Vec::new()),
        Problem::LongStitch { length } => (IssueKind::LongStitch, vec![*length]),
        Problem::ShortRun { stitches, length } => (IssueKind::ShortRun, vec![*stitches as f64, *length]),
        Problem::Dense { thread_per_mm2 } => (IssueKind::Dense, vec![*thread_per_mm2]),
        Problem::NarrowSatin { width } => (IssueKind::NarrowSatin, vec![*width]),
        Problem::WideSatin { width } => (IssueKind::WideSatin, vec![*width]),
        Problem::TinyFill { size } => (IssueKind::TinyFill, vec![*size]),
        Problem::TooManyThreads { threads } => (IssueKind::TooManyThreads, vec![*threads as f64]),
        Problem::SmallLettering { height } => (IssueKind::SmallLettering, vec![*height]),
        Problem::NarrowFill { width } => (IssueKind::NarrowFill, vec![*width]),
        Problem::Gap { width } => (IssueKind::Gap, vec![*width]),
        Problem::TravelShows { length } => (IssueKind::TravelShows, vec![*length]),
        Problem::Knot { stitches } => (IssueKind::Knot, vec![*stitches as f64]),
        Problem::SmallMotif { size } => (IssueKind::SmallMotif, vec![*size]),
        Problem::ShortStitch { stitches, shortest } => (IssueKind::ShortStitch, vec![*stitches as f64, *shortest]),
        Problem::TinyStitches { stitches, mean } => (IssueKind::TinyStitches, vec![*stitches as f64, *mean]),
        Problem::Covered => (IssueKind::Covered, Vec::new()),
        Problem::OffCenter { .. } | Problem::Planner(_) => return None,
    })
}

/// What's likely to go wrong when a design is sewn: its hoop `hoop_w` by
/// `hoop_h` mm, and its objects in the order they're sewn, each as it
/// was made and with its stitches as they are. The most serious first;
/// one of a kind for each object, however many places it's found in.
#[uniffi::export]
pub fn design_issues(name: String, hoop_w: f64, hoop_h: f64, objects: Vec<ExportObject>) -> Vec<DesignIssue> {
    let mut design = Design::new(name.clone());
    design.hoop = Hoop::new(hoop_w.clamp(10.0, 2000.0), hoop_h.clamp(10.0, 2000.0));
    // What each object is called by, in the design and among its
    // stitches. (One there's nothing drawn of, and a photo, whose
    // picture has nothing to check, are only stitches.)
    let mut ids: Vec<ObjectId> = Vec::with_capacity(objects.len());
    for (index, object) in objects.iter().enumerate() {
        let drawn = if object.photo.is_some() { None } else { kept_object(object, &mut design) };
        ids.push(match drawn {
            Some(drawn) => design.add(drawn),
            None => ObjectId(u64::MAX - index as u64),
        });
    }
    let whose: HashMap<ObjectId, u32> = ids.iter().enumerate().map(|(index, id)| (*id, index as u32)).collect();
    let plan = plan_with(&name, &objects, &|index| ids[index]);
    let mut found: Vec<DesignIssue> = Vec::new();
    for issue in checks::check(&design, &plan) {
        let Some((kind, values)) = said(&issue.problem) else { continue };
        let object = issue.object.and_then(|id| whose.get(&id).copied());
        // (Said once of an object: the first found is the worst, or as
        // bad as any.)
        if let Some(same) = found.iter_mut().find(|other| other.kind == kind && other.object == object) {
            same.places += 1;
            continue;
        }
        let level = match issue.severity {
            Severity::Error => IssueLevel::Error,
            Severity::Warning => IssueLevel::Warning,
            Severity::Note => IssueLevel::Note,
        };
        found.push(DesignIssue { level, kind, object, values, places: 1 });
    }
    found
}
