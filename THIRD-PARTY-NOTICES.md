# Third-party notices

Broidy includes material from the following projects.

## ZigZag

The stitch engine (`core/`) is built on [ZigZag](https://github.com/simpsoka/zigzag),
Apache License 2.0. The thread charts of Madeira Polyneon, Brother and Janome
come from it: see its own notices for where each of those is from.

`core/src/rows.rs` (the line a fill's rows follow, laid as an arc, a peak or a
wave, turned and bent) is adapted from ZigZag's `src/document/paths.rs` and
`src/studio/path_edit.rs`, changed to work on an outline on its own. A satin
column's rungs (`ladder` in `core/src/lib.rs`) follow its `column_from_pairs`.

Much of the interface's Brazilian Portuguese (the names of the tools, the
kinds of stitch and their settings) is ZigZag's own translation,
`po/pt_BR.po`.

These parts stay under ZigZag's license, the Apache License 2.0, whose text
is in [LICENSE-APACHE](LICENSE-APACHE); the rest of Broidy is under the MIT
License ([LICENSE](LICENSE)).

## Fonts

The lettering fonts in `Broidy/Fonts` are the ones ZigZag comes with, as they
are there: `fonts.json` says where each is from, whose it is and under which
license, and `licenses/` has the text of each license.

- Bebas Neue, Cookie, Dancing Script, Fredoka, Graduate, Oswald, Righteous,
  Sacramento and Staatliches: SIL Open Font License 1.1.
- Satisfy and Yellowtail: Apache License 2.0.
- EMS Allure, EMS Readability, EMS Tech and Relief SingleLine: SIL Open Font
  License 1.1.
- Hershey Sans and Hershey Script: the Hershey fonts' own terms.

## libembroidery

The thread charts of Isacord Polyester, Sulky Rayon and Robison-Anton Rayon
(`core/src/chart_data.rs`) are taken from `thread-color.c` of
[libembroidery](https://github.com/Embroidermodder/libembroidery), by
`scripts/thread-charts.py`.

    zlib/libpng License

    Copyright (c) 2018 Embroidermodder and Josh Varga

    This software is provided 'as-is', without any express or implied warranty. In
    no event will the authors be held liable for any damages arising from the use of
    this software.

    Permission is granted to anyone to use this software for any purpose, including
    commercial applications, and to alter it and redistribute it freely, subject to
    the following restrictions:

    1.  The origin of this software must not be misrepresented; you must not claim
        that you wrote the original software. If you use this software in a product,
        an acknowledgment in the product documentation would be appreciated but is
        not required.

    2.  Altered source versions must be plainly marked as such, and must not be
        misrepresented as being the original software.

    3.  This notice may not be removed or altered from any source distribution.

The colors of a chart are approximations for the screen of its maker's
threads, for matching a design to them; the makers' names are theirs.
