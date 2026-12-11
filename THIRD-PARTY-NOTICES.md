# Third-party notices

Broidy is under the MIT License ([LICENSE](LICENSE)). It includes material
from the following projects, each under its own license.

## pyembroidery

<https://github.com/EmbroidePy/pyembroidery>, MIT License, Copyright (c) 2018 Tatarize.

- How the machine files are laid out: DST, EXP, PES, PEC, JEF and VP3, and
  BERNINA's thread list, INF. The readers and writers in Broidy's engine
  are its own code, written to those layouts.
- The Brother (PEC) and Janome (JEF) thread charts: each thread's name and
  color, and the catalog numbers of Janome's.

> Permission is hereby granted, free of charge, to any person obtaining a copy
> of this software and associated documentation files (the "Software"), to deal
> in the Software without restriction, including without limitation the rights
> to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
> copies of the Software, and to permit persons to whom the Software is
> furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all
> copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
> IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
> FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
> AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
> LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
> OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
> SOFTWARE.

## Respira

<https://github.com/jhbruhn/respira>, Apache License 2.0, Copyright Jan-Henrik Bruhn.

- The Brother Embroidery catalog numbers, by thread color, from its
  `BrotherColor.json`. That table is Respira's, used under the Apache
  License 2.0, whose text is in [LICENSE-APACHE](LICENSE-APACHE).
- How a PEN stitch stream is laid out. The reader and writer in Broidy's
  engine are its own code, written to that layout.

## libembroidery

<https://github.com/Embroidermodder/libembroidery>, zlib License, Copyright (c) 2018 Embroidermodder and Josh Varga.

- The thread charts of Isacord Polyester, Sulky Rayon and Robison-Anton
  Rayon: each thread's color, number and name, taken from its
  `thread-color.c`.

> This software is provided 'as-is', without any express or implied warranty. In
> no event will the authors be held liable for any damages arising from the use of
> this software.
>
> Permission is granted to anyone to use this software for any purpose, including
> commercial applications, and to alter it and redistribute it freely, subject to
> the following restrictions:
>
> 1. The origin of this software must not be misrepresented; you must not claim
>    that you wrote the original software. If you use this software in a product,
>    an acknowledgment in the product documentation would be appreciated but is
>    not required.
>
> 2. Altered source versions must be plainly marked as such, and must not be
>    misrepresented as being the original software.
>
> 3. This notice may not be removed or altered from any source distribution.

## ZigZag

<https://github.com/simpsoka/zigzag>, Apache License 2.0, whose text is in
[LICENSE-APACHE](LICENSE-APACHE). ZigZag's NOTICE says:

> zigzag
>
> Licensed under the Apache License, Version 2.0.

- Part of what the app says: where a text of its interface
  (`Broidy/Localizable.xcstrings`, `Broidy/Fabrics.xcstrings`) is word for
  word the same as ZigZag has it in that language (`po/zigzag.pot` for
  its English, `po/pt_BR.po` for its Brazilian Portuguese), it's
  ZigZag's. That's about 215 of the app's 490 texts in English and about
  210 in Portuguese, mostly the names of tools, stitches, settings and
  fabrics, such as "Blob Brush", "Run to Next", "Num demarcador",
  "Pincel de bolhas", "Ponto corrido até o próximo" and "Malha
  furadinha".
- In the engine the app is built on, tables of data: the list of
  machines a design can be made for (ZigZag's
  `src/machine/profiles.json`, unchanged); part of the thread chart of
  Madeira Polyneon, the 43 numbers that Madeira's shade card shows in a
  color another number has too (from ZigZag's
  `src/formats/madeira_data.rs`); and its thread library
  (`src/formats/thread_library/`, unchanged), from which the charts of
  Isacord Polyester and Madeira Polyneon have their threads' names,
  Isacord's the threads it lacked, and the app eighteen charts it has
  from nowhere else: Anchor, Coats Alcazar, Coats Sylko USA, DMC,
  Fil-Tec Glide, Floriani Polyester, Gunold Polyester, Gütermann
  Creativ Dekor, Hemingworth, Madeira Burmilana, Madeira Rayon,
  Marathon Polyester, Marathon Rayon, Mettler Poly Sheen,
  Robison-Anton Polyester, Simthread Polyester, Sulky Polyester and
  WonderFil Polyester. Each table's first line says where ZigZag has it
  from: Marathon's two from Marathon Australia's shop and its cone
  photos fitted to Marathon's own color cards, the rest from
  patchempire.com's thread color charts.

Those texts and tables stay under the Apache License 2.0: Broidy's MIT
License doesn't cover them. The rest of the app, and the engine it's
built on, is Broidy's own code and isn't taken from ZigZag.

Broidy learned from ZigZag as well, without taking its code: a good deal
of what the app does was built after seeing how ZigZag does it, the
seventeen kinds of cloth a design is previewed on (the same ones, by the
same names) among them. The thanks for all of it are in the
[README](README.md#thanks) and in the app's About sheet.

## VectorCraft

<https://github.com/storytold/vectorcraft>, MIT License (it's offered under that or the Apache License 2.0), Copyright (c) 2026 ArtCraft Team and the VectorCraft contributors.

- Image Trace: how the engine finds the regions of a picture and their
  outlines where a picture is made shapes to sew. Its `crates/trace` and
  `crates/geom`, at commit `9c11c47`, are built into the engine from the
  `vendor/` folder of Broidy's engine repository, changed only as that
  folder's README says (reading picture files is taken out).

> Permission is hereby granted, free of charge, to any person obtaining a copy
> of this software and associated documentation files (the "Software"), to deal
> in the Software without restriction, including without limitation the rights
> to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
> copies of the Software, and to permit persons to whom the Software is
> furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all
> copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
> IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
> FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
> AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
> LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
> OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
> SOFTWARE.

## Madeira's shade card

- The thread chart of Madeira Polyneon: each thread's number and color,
  read from the shade card Madeira publishes ("Shade Card No. 86, Digital
  Version",
  <https://www.madeira.com/fileadmin/user_upload/Downloads/Shade_Cards/MADEIRA_POLYNEON.pdf>).

The colors of a chart are approximations for the screen of its maker's
threads, for matching a design to them; the makers' names are theirs.

## Fonts

The lettering fonts are in `Broidy/Fonts`: `fonts.json` says where each is
from, whose it is and under which license, and `licenses/` has the text of
each license.

- Bebas Neue, Cookie, Dancing Script, Fredoka, Graduate, Oswald, Righteous,
  Sacramento and Staatliches: SIL Open Font License 1.1. Their authors'
  work, unchanged, as Google Fonts publishes them
  (<https://github.com/google/fonts>).
- Satisfy and Yellowtail: Apache License 2.0. From Google Fonts too,
  unchanged.
- EMS Allure, EMS Readability, EMS Tech and Relief SingleLine: SIL Open Font
  License 1.1.
- Hershey Sans and Hershey Script: the Hershey fonts' own terms.

The last six are drawn in single lines. Each is published as an SVG font
(the Hershey and EMS ones as distributed with Inkscape,
<https://gitlab.com/inkscape/extensions>; Relief SingleLine at
<https://github.com/isdat-type/Relief-SingleLine>), and the TrueType file
here holds the same strokes, each written as an outline that goes out along
the stroke and back, by Broidy's own tool. Under the Open Font License that
makes them Modified Versions.

## Libraries

The engine and `core/` are built with these Rust crates, each used under
the MIT License (all are offered under it, alongside others): `serde`,
`serde_json`, `base64`, `i_overlay`, `png`, `image-webp`, `zune-jpeg`,
`usvg`, `miniz_oxide`, `kurbo` and `thiserror` (which VectorCraft's
tracer is built with), and what they in turn depend on. The bridge between
Swift and Rust is made with `uniffi`, under the Mozilla Public License 2.0
(<https://github.com/mozilla/uniffi-rs>).
