#version 440
#extension GL_GOOGLE_include_directive : enable
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 tint;      // rgb = glass colour, a = how opaque the glass body is
    vec2 size;      // item size in px
    vec2 origin;    // item's top-left in the shapes' coordinates, px
    float margin;   // space around the shapes reserved for the shadow
    // ShaderEffect can't pass arrays, so the shapes come as named uniforms
    vec4 r0;
    vec4 r1;
    vec4 r2;
    vec4 r3;
    vec4 r4;
    vec4 r5;
    vec4 r6;
    vec4 r7;
    vec4 ra0; // corner radius of shapes 0-3
    vec4 ra1; // corner radius of shapes 4-7
    vec4 kk0; // pull of shapes 0-3
    vec4 kk1; // pull of shapes 4-7
    vec4 al0; // opacity of shapes 0-3
    vec4 al1; // opacity of shapes 4-7
};
#include "glass.glsl"

// A group of glass pieces drawn as one liquid surface (the launcher's pill, mode beads and
// results pane). Each shape has its own pull: shapes that are moving pull together like drops,
// shapes at rest are separate pieces.

// x = distance, y = opacity here, z = top edge of the shape(s) here (for the glow under it)
vec3 field(vec2 p) {
    vec4 R[8] = vec4[8](r0, r1, r2, r3, r4, r5, r6, r7);
    vec4 RA[2] = vec4[2](ra0, ra1);
    vec4 KK[2] = vec4[2](kk0, kk1);
    vec4 AL[2] = vec4[2](al0, al1);
    float d = 1e5, a = 0.0, top = 0.0, k = 0.0;
    bool first = true;
    for (int i = 0; i < 8; i++) {
        float al = AL[i / 4][i % 4];
        if (al <= 0.002) continue;
        float b = sdRound(p, R[i], RA[i / 4][i % 4]);
        float ki = KK[i / 4][i % 4];
        if (first) { d = b; a = al; top = R[i].y; k = ki; first = false; continue; }
        vec2 j = smoothJoin(d, b, max(k, ki));
        d = j.x;
        a = mix(al, a, j.y);
        top = mix(R[i].y, top, j.y);
        k = max(k, ki);
    }
    return vec3(d, a, top);
}

void main() {
    vec2 p = origin + qt_TexCoord0 * size;
    vec3 f = field(p);
    vec2 g = vec2(field(p + vec2(0.5, 0.0)).x - field(p - vec2(0.5, 0.0)).x, field(p + vec2(0.0, 0.5)).x - field(p - vec2(0.0, 0.5)).x);
    vec2 n = g / max(length(g), 1e-4);

    float cover = glassCover(f.x);
    vec3 fs = field(p - vec2(0.0, 5.0));
    float shadow = glassShadow(fs.x, cover, margin, qt_TexCoord0 * size, size) * fs.y;
    fragColor = (glassBody(tint, -f.x, n, p.y - f.z) * cover * f.y + vec4(0.0, 0.0, 0.0, shadow)) * qt_Opacity;
}
