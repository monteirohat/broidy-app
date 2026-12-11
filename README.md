<p align="center">
  <img src="docs/media/icon.png" alt="Broidy's icon: a capybara sewn in tan thread on navy" width="128">
</p>

<h1 align="center">Broidy</h1>

<p align="center">
  Draw machine embroidery on an iPad.<br>
  Each stroke of the Apple Pencil becomes stitches as you draw it.
</p>

<p align="center">
  <a href="https://apps.apple.com/app/broidy/id6844669060"><img src="docs/media/app-store.svg" alt="Download on the App Store" height="48"></a>
</p>

<p align="center">
  iPadOS 18 or later · English and Português (Brasil) · free, no account, no data collected ·
  <a href="LICENSE">MIT License</a>
</p>

The stitches are made by [Broidy's own engine](https://github.com/monteirohat/broidy),
written in Rust: every kind of stitch, lettering, the machine files and the
SVG a design is kept as.

<p align="center">
  <img src="docs/media/editor.png" alt="A heart sewn as an asanoha sashiko with a border round it, over the word Broidy in a satin script" width="400">
  <img src="docs/media/draw.gif" alt="A flower added from the shapes, then its stem and leaves drawn in satin and the ground in a running stitch" width="400">
</p>

## What it does

Version 1.0.0, on the [App Store](https://apps.apple.com/app/broidy/id6844669060).

- **Draw**: running and satin stitches with the pen (a satin's width can
  follow its pressure), straight lines, satin columns, areas to fill, paths
  placed point by point, a brush, and an eraser with scissors behind it.
- **Add**: shapes from a gallery of over a hundred, more downloaded from
  the [catalog kept online](https://github.com/monteirohat/broidy/tree/main/shapes),
  or your own from an SVG or a picture; text in seventeen lettering fonts;
  a photo, sewn by its light and dark; a border round anything already
  there.
- **Sew it as**: any of twelve kinds of stitch, each with its settings:
  along a line (run, satin, blanket, manual) or over an area (fill, contour,
  appliqué, meander, ripple, cross-stitch, tartan, motif). A fill can also be
  sewn as a sashiko, in one of ten patterns.
- **Arrange**: move, resize, turn and reshape by its points what's drawn;
  layers to hide, lock, copy and delete; the sequence it's sewn in, a color
  block at a time; threads from twenty-four charts of the makers'.
- **See**: the cloth as shapes, thread or stitch lines, with a grid and
  rulers, and a player that sews the design a stitch at a time. The eye in
  the corner (over the zoom bar's arrow) has the grid, a dot at each needle
  point, the jumps between one piece of thread and the next, and realistic
  thread: each stitch a length of twisted yarn, lighter along its middle
  and darker where it goes down into the cloth. And what the design is
  previewed on: a cloth of any color, plain or in one of seventeen fabrics
  (a T-shirt's knit, denim, a towel), which changes nothing that's sewn.
- **Check**: what's likely to go wrong when it's sewn (a design bigger than
  its hoop, stitches too long or too short, thread piled up, a satin too
  narrow, letters too small) is found as you draw: a warning sign in the
  layers panel opens the list, the layer each is about has the sign too,
  and tapping one in the list picks that layer out.
- **Export**: machine files (DST, EXP, PES, JEF, VP3), a picture (PNG, on
  the fabric it's previewed on), and an SVG that holds the whole design,
  which Broidy opens again.

Designs are kept on the iPad as you work: each is there, as it was left, the
next time the app is opened. Nothing about you leaves it: see
[PRIVACY.md](PRIVACY.md).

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

## With an agent

Broidy has an [MCP](https://modelcontextprotocol.io) server in it, so an
agent (Claude Code, or any program that speaks MCP over HTTP) can draw in
the designs on the iPad: list them, start one, add shapes and text, move
and change what's there, have a design checked and look at its stitches.
What it does shows in the app at once, each change one that Undo takes
back.

It's off until you turn it on: the plug on the start screen opens it, with
the address to give the agent and the command that adds it to Claude Code.
The sparkle beside it turns it on too, and says what connects each of
Claude Code, Codex and Antigravity.
The agent has to be on the same network as the iPad, and Broidy has to be
open. The address ends in a code that's the iPad's own; anyone on the
network who has the address can change the designs while the server is on,
and what's sent isn't encrypted, so turn it on only on a network you trust.

An object an agent changes is made again from its outline: a satin drawn by
the pen's pressure, a border or a sashiko comes back as plain stitches.
What the agent leaves alone stays exactly as it was.

## How it's put together

| Folder | What's in it |
|---|---|
| `Broidy/` | The app: SwiftUI, with a UIKit canvas that reads the pen. |
| `core/` | A small Rust crate over the Broidy engine: what's drawn and how to sew it in, needle points and machine files out; and the designs as an agent's tools see them. |
| `Packages/BroidyCore/` | The engine as Xcode sees it. Built by `scripts/build-core.sh`, not kept in git. |
| `BroidyUITests/` | Tests that draw on the canvas in the simulator. |
| `docs/media/` | The pictures and films in this README. |
| `scripts/` | Building the engine, running on an iPad, making this README's pictures. |

## Building

You need Xcode 26 or later (it is built with 27.2) and Rust with the iOS targets:

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
```

`core/` is built on the Broidy engine and its MCP server, which it looks
for in a `broidy` folder beside this one (`core/Cargo.toml` says where):
check [that repository](https://github.com/monteirohat/broidy) out there
first.

```sh
git clone https://github.com/monteirohat/broidy.git
git clone https://github.com/monteirohat/broidy-app.git
```

Build the engine once, and again whenever `core/` or the engine changes:

```sh
scripts/build-core.sh
```

Then open `Broidy.xcodeproj` and run the `Broidy` scheme on an iPad
simulator. The simulator has no pen, so a finger (the mouse) draws there.

## Running on your iPad

To use Broidy, get it from the
[App Store](https://apps.apple.com/app/broidy/id6844669060). To run a build
of your own:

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

The stitch engine is Broidy's own: every kind of stitch and its settings,
how a design is planned and sewn in order, lettering, a photo sewn by its
light and dark, the machine files and the SVG a design is kept as. `core/`
is a thin layer over it.

It stands on other people's work:

- [pyembroidery](https://github.com/EmbroidePy/pyembroidery): how the
  machine files are laid out (DST, EXP, PES, JEF, VP3 and BERNINA's INF),
  and the Brother and Janome thread charts.
- [Respira](https://github.com/jhbruhn/respira): the Brother threads'
  catalog numbers.
- [libembroidery](https://github.com/Embroidermodder/libembroidery): the
  thread charts of Isacord, Sulky and Robison-Anton.
- Madeira's own shade card: the thread chart of Madeira Polyneon.
- [ZigZag](https://github.com/simpsoka/zigzag): part of what the app
  says, in English and in Portuguese, and, in the engine, the list of machines, the names of
  Isacord's and Madeira's threads and part of their charts, and the
  charts of eighteen more lines of thread, under the Apache License
  2.0.
- The lettering fonts: eleven from Google Fonts, and six drawn in single
  lines (the Hershey fonts, the EMS fonts and Relief SingleLine).

[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) says what comes from each
and under which license.

## Thanks

To [ZigZag](https://github.com/simpsoka/zigzag), the open source
embroidery editor, and to the people who make it: thank you.

## Questions and bugs

[Open an issue](https://github.com/monteirohat/broidy-app/issues): a
picture of the screen, or the design's SVG (Export › SVG), helps.

## License

Broidy is open source under the [MIT License](LICENSE).

The fonts and the thread charts it includes from other projects stay under
their own licenses: see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
The text of the Apache License, Version 2.0, which some of them are under,
is in [LICENSE-APACHE](LICENSE-APACHE).

The Download on the App Store badge is Apple's. Apple and the Apple logo are
trademarks of Apple Inc., registered in the U.S. and other countries. App
Store is a service mark of Apple Inc.
