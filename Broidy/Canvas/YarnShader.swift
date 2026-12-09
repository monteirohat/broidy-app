/// The shader that draws thread as yarn, as it's written: made into
/// what the device runs the first time yarn is drawn. (In here, not in
/// a file of its own for the build to make it from: that asks of
/// whoever builds the app a toolchain they may not have.)
enum YarnShader {
    static let source = #"""
// Thread drawn as yarn: each stitch a length of it lying on the cloth,
// round, lit from the top left, its plies twisted, its ends going down
// into the cloth, and a little shadow under it.
//
// A stitch is a square drawn round it, and each dot of the square is
// worked out here: how far it is from the middle of the yarn says how
// high the yarn stands there and which way it faces.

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
    // Which way the stitch runs in the view.
    float2 along [[flat]];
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
    // (A little wider than the thread is said to be: it flattens where
    // it lies, and side by side no cloth shows between.)
    float thick = max(0.56 * stitch.width * placed.scale, 0.75 / placed.dots);
    // Room for the yarn, its shadow and its soft edge.
    float reach = 1.7 * thick + 1.5 / placed.dots;
    float2 at = float2((corner & 1) != 0 ? run + reach : -reach, (corner & 2) != 0 ? reach : -reach);
    float2 place = from + along * at.x + across * at.y;

    Lit lit;
    lit.position = float4(2 * place.x / placed.size.x - 1, 1 - 2 * place.y / placed.size.y, 0, 1);
    lit.at = at;
    lit.length = run;
    lit.thick = thick;
    lit.color = stitch.color.rgb;
    lit.along = along;
    lit.seed = stitch.seed;
    lit.dots = placed.dots;
    return lit;
}

// How wide the yarn is at a place along a stitch (none to `run`), as a
// share of its width: narrower towards each end, where it goes down
// into the cloth.
static float narrowed(float place, float run, float thick) {
    float fromEnd = min(place, run - place);
    // (Rounding in, as a leaf's end does.)
    float near = 1.0 - clamp(fromEnd / (2.3 * thick), 0.0, 1.0);
    return mix(0.15, 1.0, sqrt(1.0 - near * near));
}

// How far a place is from the middle line of a stitch, and how wide the
// yarn is where it's nearest: x the distance, y half the yarn's width
// there, both in points.
static float2 fromYarn(float2 at, float run, float thick) {
    float place = clamp(at.x, 0.0, run);
    return float2(length(float2(at.x - place, at.y)), thick * narrowed(place, run, thick));
}

fragment float4 yarn_fragment(Lit lit [[stage_in]]) {
    float thick = lit.thick;
    float dot_ = 1.0 / lit.dots;
    // How many dots wide half the thread is: what there's room to show.
    float size = thick * lit.dots;
    float shown = smoothstep(0.7, 2.2, size);
    float fine = smoothstep(1.6, 4.5, size);

    float place = clamp(lit.at.x, 0.0, lit.length);
    float2 off = float2(lit.at.x - place, lit.at.y);
    float2 yarn = fromYarn(lit.at, lit.length, thick);
    float cover = clamp((yarn.y - yarn.x) / dot_ + 0.5, 0.0, 1.0);

    // Its shadow on what's under it: down and to the right, the light
    // being at the top left. (Worked out where the yarn would be, seen
    // from that far the other way.)
    float2 cast = float2(0.20, 0.27) * thick;
    float2 across = float2(-lit.along.y, lit.along.x);
    float2 shaded = fromYarn(lit.at - float2(dot(cast, lit.along), dot(cast, across)), lit.length, thick);
    float shadow = 0.24 * shown * (1.0 - smoothstep(shaded.y - 0.25 * thick, shaded.y + 0.45 * thick, shaded.x));

    if (cover <= 0.0 && shadow <= 0.003) {
        discard_fragment();
    }

    // Round: how far out from the middle this is says how high it
    // stands and which way it faces.
    float out_ = min(yarn.x / max(yarn.y, 1e-4), 1.0);
    float up = sqrt(1.0 - out_ * out_);
    float2 lean = yarn.x > 1e-5 ? off / yarn.x * out_ : float2(0);
    float3 facing = float3(lit.along * lean.x + across * lean.y, up);
    const float3 light = normalize(float3(-0.42, -0.55, 0.72));
    float lambert = max(dot(facing, light), 0.0);

    // Its plies: two, twisted round each other, with a furrow between
    // them that slants across the yarn.
    float round_ = asin(clamp(lit.at.y / max(yarn.y, 1e-4), -1.0, 1.0));
    float furrow = 0.5 + 0.5 * cos(2.0 * (round_ - 6.2832 * lit.at.x / (9.0 * thick)) + lit.seed);
    float ply = pow(furrow, 0.7);
    // (And its fibres, fine lines along the same slant.)
    float fibre = 0.5 + 0.5 * cos(14.0 * (round_ - 6.2832 * lit.at.x / (9.0 * thick)) + 3.0 * lit.seed);

    float lightness = 0.74 + 0.54 * lambert;
    // Darker towards its edges, where it turns away and its neighbour
    // is close; in its furrows; and at its ends, down in the cloth.
    lightness *= mix(0.70, 1.0, smoothstep(0.0, 0.6, up));
    lightness *= mix(1.0, 0.86 + 0.14 * ply, fine);
    lightness *= mix(1.0, 0.97 + 0.03 * fibre, fine);
    float sunk = (narrowed(place, lit.length, thick) - 0.15) / 0.85;
    lightness *= mix(0.62, 1.0, sunk);
    // Too small to see any of that: the thread's own color.
    lightness = mix(1.0, lightness, shown);

    // The light it throws back: along the side facing the light, more
    // on each ply than in the furrows.
    float3 halfway = normalize(light + float3(0, 0, 1));
    float glint = pow(max(dot(facing, halfway), 0.0), 14.0) * mix(1.0, 0.45 + 0.55 * ply, fine) * shown;
    float3 sheen = mix(lit.color, float3(1.0), 0.6) * 0.30 * glint;

    float3 color = clamp(lit.color * lightness + sheen, 0.0, 1.0);
    // (Colors go out already multiplied by how much of the dot is theirs.)
    float alpha = cover + (1.0 - cover) * shadow;
    return float4(color * cover, alpha);
}
"""#
}
