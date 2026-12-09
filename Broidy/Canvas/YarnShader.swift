/// The shader that draws thread as yarn, as it's written: made into
/// what the device runs the first time yarn is drawn. (In here, not in
/// a file of its own for the build to make it from: that asks of
/// whoever builds the app a toolchain they may not have.)
enum YarnShader {
    static let source = #"""
// Thread drawn as yarn: each stitch a length of it lying on the cloth,
// soft and a little round, lighter along its middle, its plies twisted
// round each other, and darker at each end, where it goes down into the
// cloth.
//
// A stitch is a strip drawn over it, and each dot of the strip is worked
// out here: how far across the yarn it is says how light it is there.

#include <metal_stdlib>
using namespace metal;

// A stitch: from where to where (mm), its color, where its twist starts
// and how wide the thread is (mm). As YarnStitch has it.
struct Stitch {
    float2 from;
    float2 to;
    float4 color;
    float seed;
    float width;
    float2 unused;
};

// How what's drawn now is placed: mm to points (times scale, plus
// origin), the size of the view in points, and how many of the screen's
// dots a point is. As YarnPlaced has it.
struct Placed {
    float2 origin;
    float scale;
    float dots;
    float2 size;
    float2 unused;
};

struct Lit {
    float4 position [[position]];
    // Where this is from the stitch's start: along it and across, points.
    float2 at;
    float length [[flat]];
    // Half the thread's width, points.
    float thick [[flat]];
    float3 color [[flat]];
    // How much the side on the right of the way it runs faces the light.
    float lean [[flat]];
    // Sewn right to left: a little darker, as thread lying the other way is.
    float tone [[flat]];
    float seed [[flat]];
    float dots [[flat]];
};

vertex Lit yarn_vertex(
    uint corner [[vertex_id]], uint which [[instance_id]],
    const device Stitch *stitches [[buffer(0)]], constant Placed &placed [[buffer(1)]]
) {
    Stitch stitch = stitches[which];
    float2 from = stitch.from * placed.scale + placed.origin;
    float2 to = stitch.to * placed.scale + placed.origin;
    float run = length(to - from);
    float2 along = run > 1e-4 ? (to - from) / run : float2(1, 0);
    float2 across = float2(-along.y, along.x);
    // (Never thinner than a dot and a half: it'd come and go.)
    float thick = max(0.5 * stitch.width * placed.scale, 0.75 / placed.dots);
    // Half a dot past each needle point, and room at the sides for the
    // yarn's soft edge and the way it wanders.
    float past = 0.5 / placed.dots;
    float reach = 1.06 * thick + 1.0 / placed.dots;
    float2 at = float2((corner & 1) != 0 ? run + past : -past, (corner & 2) != 0 ? reach : -reach);
    float2 place = from + along * at.x + across * at.y;

    Lit lit;
    lit.position = float4(2 * place.x / placed.size.x - 1, 1 - 2 * place.y / placed.size.y, 0, 1);
    lit.at = at;
    lit.length = run;
    lit.thick = thick;
    lit.color = stitch.color.rgb;
    // (The light is at the top left.)
    lit.lean = dot(across, float2(-0.55, -0.83));
    bool back = along.x < 0 || (along.x == 0 && along.y < 0);
    lit.tone = back ? 0.93 : 1.0;
    lit.seed = stitch.seed;
    lit.dots = placed.dots;
    return lit;
}

fragment float4 yarn_fragment(Lit lit [[stage_in]]) {
    float thick = lit.thick;
    float run = lit.length;
    // How many dots wide half the thread is: what there's room to show.
    float size = thick * lit.dots;
    // Its light and dark, from where a thread is wider than a line...
    float shown = smoothstep(0.9, 1.9, size);
    // ...and its plies and the shape of its ends, from closer still.
    float fine = smoothstep(2.2, 4.6, size);

    float fromEnd = min(lit.at.x, run - lit.at.x);

    // Two plies twisted round each other: a turn of the pair every nine
    // half-widths. The yarn wanders a little as they turn, and is
    // widest where they lie side by side.
    float turn = 6.2832 * lit.at.x / (9.0 * thick) + lit.seed;
    float middle = 0.04 * sin(turn) * fine;
    float wide = mix(1.0, 0.935 + 0.065 * cos(2.0 * turn), fine);
    // How far across it this is: none in the middle, one at an edge.
    float side = (lit.at.y / thick - middle) / wide;
    float out_ = min(abs(side), 1.0);

    // What of the dot is yarn: to its edge at each side, and to half a
    // dot past the needle point at each end. (The dot at the needle point
    // is all yarn: where two stitches meet there, no cloth shows between
    // them.)
    float cover = clamp((1.0 - abs(side)) * wide * size + 0.5, 0.0, 1.0);
    cover *= clamp(fromEnd * lit.dots + 1.0, 0.0, 1.0);
    // ...where its sides round off, going down into the cloth over a
    // short way. Not to a point: the middle of it goes down whole, or
    // the rows of a fill would part at every needle point.
    float tip = 0.8 * clamp(1.0 - fromEnd / max(min(0.7 * thick, 0.4 * run), 1e-4), 0.0, 1.0);
    cover *= mix(1.0, 1.0 - smoothstep(0.86, 1.0, out_ * out_ + tip * tip), fine);
    if (cover <= 0.003 || run < 1e-4) {
        discard_fragment();
    }

    // The furrow between the plies slants across the yarn; it's darker
    // in it and a little lighter on the plies' backs.
    float furrow = 0.5 + 0.5 * cos(2.0 * turn + 2.6 * side);
    float fibre = cos(8.0 * turn + 9.0 * side);
    float plies = mix(1.0, 1.07 - 0.25 * furrow * furrow + 0.012 * fibre, fine);

    // Round: lightest along its middle, a little lighter on the side of
    // the middle that faces the light. Never dark: it's thread, not rope.
    // (Its two edges are alike: in a fill each row's edge lies over the
    // next, and which edge shows would change with the way the rows were
    // sewn, a line where two parts sewn opposite ways meet.)
    float crown = 1.0 - out_ * out_;
    float facing = 0.20 * side * lit.lean * (1.0 - smoothstep(0.05, 0.2, abs(side)));
    float lightness = (0.75 + 0.31 * crown + facing) * plies;
    // The light it throws back, wide and soft, along its middle.
    float sheen = crown * 0.40 * plies * plies;
    // (A dark thread has little color of its own to light up: it's
    // given a little that isn't, so its stitches still tell apart.)
    float dark = 1.0 - dot(lit.color, float3(0.299, 0.587, 0.114));
    float3 lit_up = min(lit.color * 1.45 + 0.035 + 0.16 * pow(dark, 4.0), 1.0);
    // Darker at each end, down in the cloth, for a few widths however
    // long the stitch: a long one is bright between its ends.
    float risen = smoothstep(0.0, max(min(3.0 * thick, 0.5 * run), 1e-4), fromEnd);
    float ends = mix(2.0 * lit.tone - 1.0, (0.60 + 0.40 * risen) * lit.tone, fine);

    float3 color = mix(lit.color * lightness, lit_up, sheen) * ends;
    // Too small to see any of that: the thread's own color.
    color = clamp(mix(lit.color, color, shown), 0.0, 1.0);
    // (Colors go out already multiplied by how much of the dot is theirs.)
    return float4(color * cover, cover);
}
"""#
}
