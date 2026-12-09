//! Works out which commit of the engine is built, for the About screen
//! (`engine_version`): the one pinned in `Cargo.lock`, where the engine
//! comes from a git repository; or, where it's a folder beside this one,
//! the commit that folder's repository is at (with a `+`, where the
//! engine's files have been changed since).

use std::path::{Path, PathBuf};
use std::process::Command;

fn main() {
    let here = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").unwrap_or_default());
    println!("cargo:rerun-if-changed=Cargo.lock");
    println!("cargo:rerun-if-changed=Cargo.toml");
    let commit = pinned(&here).or_else(|| beside(&here)).unwrap_or_else(|| "unknown".to_string());
    println!("cargo:rustc-env=BROIDY_ENGINE_COMMIT={commit}");
}

/// The commit `Cargo.lock` pins the engine to, where it's from git.
fn pinned(here: &Path) -> Option<String> {
    let lock = std::fs::read_to_string(here.join("Cargo.lock")).ok()?;
    let at = lock.find("name = \"broidy-engine\"\n")?;
    let entry = &lock[at..lock[at..].find("\n\n").map_or(lock.len(), |end| at + end)];
    let source = entry.lines().find(|line| line.starts_with("source = \"git+"))?;
    let commit = source.rsplit('#').next()?.trim_end_matches('"');
    (commit.len() >= 7).then(|| commit[..7].to_string())
}

/// The commit the engine's folder is at, where `Cargo.toml` says it's a
/// folder.
fn beside(here: &Path) -> Option<String> {
    let manifest = std::fs::read_to_string(here.join("Cargo.toml")).ok()?;
    let line = manifest.lines().find(|line| line.starts_with("broidy-engine"))?;
    let path = line.split("path = \"").nth(1)?.split('"').next()?;
    let engine = here.join(path);
    let git = |args: &[&str]| -> Option<String> {
        let out = Command::new("git").arg("-C").arg(&engine).args(args).output().ok()?;
        out.status.success().then(|| String::from_utf8_lossy(&out.stdout).trim().to_string())
    };
    let commit = git(&["rev-parse", "--short=7", "HEAD"])?;
    // Built again when the engine's files change, or its repository
    // moves to another commit.
    println!("cargo:rerun-if-changed={}", engine.join("src").display());
    println!("cargo:rerun-if-changed={}", engine.join("Cargo.toml").display());
    if let Some(dir) = git(&["rev-parse", "--absolute-git-dir"]) {
        println!("cargo:rerun-if-changed={}", Path::new(&dir).join("logs/HEAD").display());
    }
    let changed = git(&["status", "--porcelain", "--", "."]).is_some_and(|said| !said.is_empty());
    Some(if changed { format!("{commit}+") } else { commit })
}
