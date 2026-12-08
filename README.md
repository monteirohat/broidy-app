# Broidy

Draw embroidery on an iPad. Each stroke of the Apple Pencil becomes stitches
as you draw it, made by the [ZigZag](https://github.com/simpsoka/zigzag)
engine.

Broidy is an independent app, built on ZigZag's open-source engine. It isn't
the official ZigZag app, and it isn't made or endorsed by ZigZag's author.

<p align="center">
  <img src="docs/media/editor.png" alt="A heart sewn as an asanoha sashiko with a border round it, over the word Broidy in a satin script" width="400">
  <img src="docs/media/draw.gif" alt="A flower added from the shapes, then its stem and leaves drawn in satin and the ground in a running stitch" width="400">
</p>

## What it does

Version 1.0.0, for iPadOS 18 or later, in English and Brazilian Portuguese.

- **Draw**: running and satin stitches with the pen (a satin's width can
  follow its pressure), straight lines, satin columns, areas to fill, paths
  placed point by point, a brush, and an eraser with scissors behind it.
- **Add**: shapes from a gallery of over a hundred, or your own from an SVG
  or a picture; text in seventeen lettering fonts; a photo, sewn by its light
  and dark; a border round anything already there.
- **Sew it as**: any of ZigZag's kinds of stitch, each with its settings:
  along a line (run, satin, blanket, manual) or over an area (fill, contour,
  appliqué, meander, ripple, cross-stitch, tartan, motif). A fill can also be
  sewn as a sashiko, in one of ten patterns.
- **Arrange**: move, resize, turn and reshape by its points what's drawn;
  layers to hide, lock, copy and delete; the sequence it's sewn in, a color
  block at a time; threads from the charts of six makers.
- **See**: the cloth as shapes, thread or stitch lines, with a grid and
  rulers, and a player that sews the design a stitch at a time.
- **Export**: machine files (DST, EXP, PES, JEF, VP3), a picture (PNG), and
  ZigZag's own SVG, which Broidy and ZigZag both open again.

Designs are kept on the iPad as you work: each is there, as it was left, the
next time the app is opened.

<table>
  <tr>
    <td width="50%"><img src="docs/media/sashiko.gif" alt="The Sashiko sheet: patterns tried one after another, then the hemp leaf applied to the heart"></td>
    <td width="50%"><img src="docs/media/player.gif" alt="The player sewing the design a stitch at a time: the text, then the heart"></td>
  </tr>
  <tr>
    <td align="center">A fill sewn as a sashiko</td>
    <td align="center">The player, a stitch at a time</td>
  </tr>
  <tr>
    <td><img src="docs/media/lettering.png" alt="The lettering panel: the text, its font, style, height, spacing and how it's sewn"></td>
    <td><img src="docs/media/layers.png" alt="The layers panel: each object with its thread, its stitch count, and buttons to pick, hide and lock it"></td>
  </tr>
  <tr>
    <td align="center">Lettering</td>
    <td align="center">Layers</td>
  </tr>
  <tr>
    <td><img src="docs/media/sashiko.png" alt="The Sashiko sheet: ten patterns, the kind of running stitch, scale, stitch length and angle"></td>
    <td><img src="docs/media/export.png" alt="The Export sheet: DST, EXP, EXP with INF, PES, JEF, VP3, PNG and SVG"></td>
  </tr>
  <tr>
    <td align="center">The ten sashiko patterns</td>
    <td align="center">Export</td>
  </tr>
</table>

<p align="center">
  <img src="docs/media/designs.png" alt="The start screen with two designs, each with a picture of its stitches, its hoop and when it was last changed" width="600">
</p>

## How it's put together

| Folder | What's in it |
|---|---|
| `Broidy/` | The app: SwiftUI, with a UIKit canvas that reads the pen. |
| `core/` | A small Rust crate over the ZigZag engine: what's drawn and how to sew it in, needle points and machine files out. |
| `Packages/BroidyCore/` | The engine as Xcode sees it. Built by `scripts/build-core.sh`, not kept in git. |
| `BroidyUITests/` | Tests that draw on the canvas in the simulator. |
| `docs/media/` | The pictures and films in this README. |
| `scripts/` | Building the engine, running on an iPad, making this README's pictures. |

## Building

You need Xcode 26 or later (it is built with 27.2) and Rust with the iOS targets:

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
```

Build the engine once, and again whenever `core/` changes:

```sh
scripts/build-core.sh
```

Then open `Broidy.xcodeproj` and run the `Broidy` scheme on an iPad
simulator. The simulator has no pen, so a finger (the mouse) draws there.

## Running on your iPad

1. Copy your Apple developer team's id into `Config/Local.xcconfig`
   (`Config/Signing.xcconfig` says how; a free personal team works).
2. Plug the iPad in, unlock it and trust the Mac.
3. Turn on Developer Mode on the iPad: Settings › Privacy & Security ›
   Developer Mode.
4. Run:

   ```sh
   scripts/run-ipad.sh
   ```

With a free team, the first time the iPad asks you to trust yourself
(Settings › General › VPN & Device Management), and the app stops opening
after seven days until you run the script again.

## Tests

```sh
(cd core && cargo test)
xcodebuild -project Broidy.xcodeproj -scheme Broidy \
    -destination 'platform=iOS Simulator,name=iPad (A16)' test
```

The UI tests draw by where things are on a screen of 820 × 1180 points: run
them on an iPad (A16) or an iPad Air 11-inch, as they are. They take about
fifty minutes.

## Pictures for this README

```sh
scripts/readme-media.sh
```

makes the pictures and films in `docs/media` again: a UI test
(`BroidyUITests/ReadmeMedia.swift`) makes two designs as anyone would,
shooting the screen as it goes, while the simulator's screen is filmed; each
film is cut out of that as a GIF. It needs ffmpeg, and clears the designs on
the simulator it runs on.

## Credits

Broidy is built on [ZigZag](https://github.com/simpsoka/zigzag)
([zigzag.diy](https://zigzag.diy/)), the open-source embroidery editor, and
wouldn't be what it is without it. From ZigZag come:

- **The stitch engine.** Every kind of stitch and its settings, how a design
  is planned and sewn in order, the machine files (DST, EXP, PES, JEF, VP3),
  and ZigZag's own SVG, read and written. `core/` is a thin layer over it,
  pinned to a commit of its `main`.
- **What many of the tools do**, through that engine and as ZigZag's own do:
  lettering set straight, on an arc or along a path; a photo sewn by its light
  and dark; the eraser; the brushes' smoothing; the curvature tool; the
  sequence's color blocks and its time to sew.
- **Code adapted from it**: the line a fill's rows follow
  (`core/src/rows.rs`, from `src/document/paths.rs` and
  `src/studio/path_edit.rs`), and a satin column's rungs (`core/src/lib.rs`,
  after `column_from_pairs`).
- **The lettering fonts** it comes with, and **the thread charts** of
  Madeira Polyneon, Brother and Janome.
- **Much of the Brazilian Portuguese**: the names of the tools, the kinds of
  stitch and their settings are ZigZag's own translation (`po/pt_BR.po`).
- **The guides** linked from the app's About: ZigZag's Getting Started and
  Tools Glossary, at zigzag.diy.

ZigZag credits in turn the projects it's built from (pyembroidery,
VectorCraft, Respira and others): its notices are in [NOTICE](NOTICE). The
thread charts of Isacord, Sulky and Robison-Anton are from
[libembroidery](https://github.com/Embroidermodder/libembroidery).

## License

Broidy is open source under the [MIT License](LICENSE).

What comes from ZigZag stays under ZigZag's license, the
[Apache License, Version 2.0](LICENSE-APACHE): the engine `core/` is built
on, the code adapted from it (`core/src/rows.rs`, and `ladder` in
`core/src/lib.rs`) and its Brazilian Portuguese. See [NOTICE](NOTICE), and
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for the fonts and thread
charts it includes from other projects, each under its own license.
