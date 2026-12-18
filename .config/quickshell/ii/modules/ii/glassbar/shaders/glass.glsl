// Shared by the glass shaders (pane, liquid, group). Included, not compiled on its own.
//
// One look for every pane of glass: a see-through tinted body, a bright rim that is strongest
// along the top edge, a soft glow under that edge and a light drop shadow.

// Distance to a rounded rectangle r = (x, y, w, h); < 0 inside.
float sdRound(vec2 p, vec4 r, float rad) {
    vec2 h = r.zw * 0.5;
    rad = min(rad, min(h.x, h.y));
    vec2 q = abs(p - r.xy - h) - (h - rad);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - rad;
}

// Two shapes joined like drops of liquid (smooth minimum, after rust-glass's field(),
// github.com/MasterKPG/rust-glass, MIT/Apache-2.0). x = the joined distance, y = how much of
// `a` there is here (to blend anything else the shapes carry). A larger k pulls from further
// away and swells the join, so k must be 0 wherever the shapes should look separate.
vec2 smoothJoin(float a, float b, float k) {
    float kk = max(k, 0.001);
    float t = clamp(0.5 + 0.5 * (b - a) / kk, 0.0, 1.0);
    return vec2(mix(b, a, t) - kk * t * (1.0 - t), t);
}

// How much of a pixel the shape covers, from its distance.
float glassCover(float d) {
    return smoothstep(0.75, -0.75, d);
}

// The glass body with its rim, premultiplied. inside = -distance, n = outward normal,
// below = how far below the shape's top edge this pixel is (for the glow).
vec4 glassBody(vec4 tint, float inside, vec2 n, float below) {
    vec3 col = tint.rgb + 0.05;
    col += smoothstep(26.0, 0.0, below) * 0.06;
    float a = tint.a;
    float rim = smoothstep(1.5, 0.2, inside) * 0.24
              + smoothstep(1.8, 0.0, inside) * clamp(-n.y, 0.0, 1.0) * 0.45
              + smoothstep(1.4, 0.0, inside) * clamp(n.y, 0.0, 1.0) * 0.10;
    rim = clamp(rim, 0.0, 1.0);
    col = mix(col, vec3(1.0), rim);
    a = mix(a, 1.0, rim * 0.85);
    return vec4(col * a, a);
}

// A light, rounded shadow outside the glass. sd = distance to the shape moved 5 px down;
// px/size = this pixel and the drawing area, so the shadow fades out before the area's edge
// (or its cut-off shows as a box).
float glassShadow(float sd, float cover, float margin, vec2 px, vec2 size) {
    float reach = max(margin - 6.0, 4.0);
    float fall = 1.0 - clamp(max(sd, 0.0) / reach, 0.0, 1.0);
    float shadow = (1.0 - cover) * 0.22 * fall * fall;
    float edge = min(min(px.x, px.y), min(size.x - px.x, size.y - px.y));
    return shadow * smoothstep(0.0, margin * 0.6, edge);
}

