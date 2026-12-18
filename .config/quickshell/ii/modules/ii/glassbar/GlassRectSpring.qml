import QtQuick
import "motion.js" as Motion

// A rectangle carried on four springs (x, y, width, height) between `from` (closed) and `to`
// (open), stepped by hand so it keeps its speed when it turns back halfway. Opening is a little
// bouncy, closing drops back without bouncing. It narrows slightly while it grows fast, as liquid
// does (shapeX/shapeW). It only ticks while it moves. Base of GlassLiquid and GlassMorph.
Item {
    id: rs

    property bool open: false
    property rect from: Qt.rect(0, 0, 0, 0)
    property rect to: Qt.rect(0, 0, 0, 0)
    property real liquidity: 0.6
    property bool snapOnBegin: false   // start each move from the end it is leaving, not from where it is
    property bool followTarget: true   // a change to from/to while at rest moves it there
    property real squeezeGain: 2 * liquidity
    property real squeezeLimit: 0.06 + 0.16 * liquidity

    property real gx: 0
    property real gy: 0
    property real gw: 0
    property real gh: 0
    property var vel: [0, 0, 0, 0]
    property bool moving: false
    property bool started: false

    readonly property real squeeze: Math.min(Math.abs(vel[3]) / 4000 * squeezeGain, squeezeLimit)
    readonly property real shapeW: gw * (1 - 0.5 * squeeze)
    readonly property real shapeX: gx + (gw - shapeW) / 2
    function smooth(a, b, x) { return Motion.smooth(a, b, x) }

    function begin() {
        if (!started || (snapOnBegin && !moving)) {
            const r = snapOnBegin && !open ? to : from
            gx = r.x; gy = r.y; gw = r.width; gh = r.height
            vel = [0, 0, 0, 0]
            started = true
        }
        moving = true
    }
    onFromChanged: if (started && followTarget) moving = true
    onToChanged: if (started && followTarget) moving = true

    FrameAnimation {
        running: rs.moving
        onTriggered: {
            const r = rs.open ? rs.to : rs.from
            const s = [rs.gx, rs.gy, rs.gw, rs.gh], v = rs.vel.slice()
            const response = Motion.openResponse(rs.liquidity) * (rs.open ? 1 : 0.85)
            const damping = rs.open ? Motion.openDamping(rs.liquidity) : Math.max(Motion.openDamping(rs.liquidity), 0.88)
            const still = Motion.stepSprings(s, v, [r.x, r.y, r.width, r.height], response, damping, frameTime)
            rs.gx = s[0]; rs.gy = s[1]; rs.gw = s[2]; rs.gh = s[3]
            rs.vel = v
            if (still) rs.moving = false
        }
    }
}
