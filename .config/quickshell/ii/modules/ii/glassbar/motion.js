.pragma library
// Motion shared by the liquid glass (GlassRectSpring, the launcher). Springs follow the SwiftUI
// convention: response = period in seconds, damping = ratio (1 arrives without overshoot).
// Tuning and liquidity after rust-glass (github.com/MasterKPG/rust-glass, MIT/Apache-2.0).

// Smoothstep: 0 below a, 1 above b, an S-curve between.
function smooth(a, b, x) {
    const t = Math.min(Math.max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}

// How liquid glass moves, from its liquidity (0 = rigid, 1 = very liquid).
function openResponse(liquidity) { return 0.30 + 0.14 * liquidity }   // a little slower when liquid
function openDamping(liquidity) { return 0.95 - 0.33 * liquidity }    // and bouncier
function neckWidth(liquidity) { return 6 + 24 * liquidity }           // px of pull at its strongest

// Steps springs at positions `s` with velocities `v` towards `goal` by `dt` seconds, in small
// substeps so a long frame stays stable. Changes `s` and `v` in place. Returns true once every
// spring has settled, and then snaps them exactly onto the goal.
function stepSprings(s, v, goal, response, damping, dt) {
    dt = Math.min(dt, 1 / 30)
    const w = 2 * Math.PI / response, k = w * w, c = 2 * damping * w
    const n = Math.max(1, Math.ceil(dt * 480)), h = dt / n
    for (let i = 0; i < n; i++)
        for (let j = 0; j < s.length; j++) {
            v[j] += (-k * (s[j] - goal[j]) - c * v[j]) * h
            s[j] += v[j] * h
        }
    for (let j = 0; j < s.length; j++)
        if (Math.abs(s[j] - goal[j]) > 0.05 || Math.abs(v[j]) > 0.5) return false
    for (let j = 0; j < s.length; j++) { s[j] = goal[j]; v[j] = 0 }
    return true
}
