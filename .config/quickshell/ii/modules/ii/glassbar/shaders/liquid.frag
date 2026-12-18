#version 440
#extension GL_GOOGLE_include_directive : enable
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 tint;      // rgb = glass colour, a = how opaque the glass body is
    vec2 size;      // item size in px
    vec2 origin;    // item's top-left inside the window, px
    vec4 src;       // what the panel grows out of (an island, or a circle round one of its icons): x, y, w, h
    vec4 hide;      // the whole island: the bar draws it, so nothing is drawn over it
    vec4 pan;       // the panel as it is right now: x, y, w, h in window px
    float panR;     // the panel's corner radius right now
    float k;        // how far the island and the panel pull together (0 = two separate shapes)
    float margin;   // space around the shapes reserved for the shadow
    float shade;    // 0..1: the shadow fades out as the panel sinks back into the island
};
#include "glass.glsl"

// A drop-down panel (GlassLiquid) and what it grows out of, drawn as one liquid surface: while
// the panel grows a neck joins them, and it thins and lets go as the panel settles. The island
// itself belongs to the bar and is drawn there, so this only draws what comes out of it.

float field(vec2 p) {
    return smoothJoin(sdRound(p, src, src.w * 0.5), sdRound(p, pan, panR), k).x;
}

void main() {
    vec2 p = origin + qt_TexCoord0 * size;
    float d = field(p);
    vec2 g = vec2(field(p + vec2(0.5, 0.0)) - field(p - vec2(0.5, 0.0)), field(p + vec2(0.0, 0.5)) - field(p - vec2(0.0, 0.5)));
    vec2 n = g / max(length(g), 1e-4);

    float cover = glassCover(d);
    float shadow = glassShadow(field(p - vec2(0.0, 5.0)), cover, margin, qt_TexCoord0 * size, size) * shade;

    // Nothing over the island: the bar's own island shows through, and the liquid fades in just
    // outside it, so it looks like it pours out of it.
    float emerge = smoothstep(0.0, 7.0, sdRound(p, hide, hide.w * 0.5));
    fragColor = (glassBody(tint, -d, n, p.y - pan.y) * cover + vec4(0.0, 0.0, 0.0, shadow)) * emerge * qt_Opacity;
}
