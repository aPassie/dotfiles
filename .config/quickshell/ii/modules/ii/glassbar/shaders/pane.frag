#version 440
#extension GL_GOOGLE_include_directive : enable
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 tint;      // rgb = glass colour, a = how opaque the glass body is
    vec2 size;      // item size in px, including the shadow margin
    float margin;   // space around the pane reserved for its shadow
    float radius;
};
#include "glass.glsl"

// A sheet of clear tinted glass that floats over windows (GlassPiece, GlassMorph).
void main() {
    vec2 p = qt_TexCoord0 * size;
    vec4 pane = vec4(vec2(margin), size - 2.0 * margin);
    float d = sdRound(p, pane, radius);

    // the normal of a rounded rectangle, exactly
    vec2 c = p - size * 0.5;
    vec2 q = abs(c) - (size * 0.5 - margin - radius);
    vec2 n;
    if (q.x > 0.0 && q.y > 0.0) n = normalize(q) * sign(c);
    else if (q.x > q.y) n = vec2(sign(c.x), 0.0);
    else n = vec2(0.0, sign(c.y));

    float cover = glassCover(d);
    float shadow = glassShadow(sdRound(p - vec2(0.0, 5.0), pane, radius), cover, margin, p, size);
    fragColor = (glassBody(tint, -d, n, p.y - margin) * cover + vec4(0.0, 0.0, 0.0, shadow)) * qt_Opacity;
}
