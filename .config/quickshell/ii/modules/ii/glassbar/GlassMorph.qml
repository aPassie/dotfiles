import QtQuick
import qs.services

// A piece of glass that morphs from one rectangle into another like liquid: a Control Centre tile
// stretching out into its settings, and back (GlassRectSpring). Each move starts from the end it
// leaves, or from where it is if it turns back halfway. It only draws while it moves: at rest the
// real pieces show their own glass. Put it straight in the window: it works in window px.
GlassRectSpring {
    id: mo

    property real fromRadius: 28
    property real toRadius: 29

    snapOnBegin: true
    followTarget: false      // the settings pane grows as it loads: follow it only mid-move
    // a gentler squeeze than the drop-downs: the settings inside are already laid out at full width
    squeezeGain: liquidity
    squeezeLimit: 0.03 + 0.04 * liquidity

    // 0 = the tile, 1 = the settings
    readonly property real frac: {
        const span = (to.width - from.width) + (to.height - from.height)
        return Math.abs(span) < 1 ? (open ? 1 : 0) : Math.min(Math.max(((gw - from.width) + (gh - from.height)) / span, 0), 1)
    }
    readonly property real shapeR: fromRadius + (toRadius - fromRadius) * smooth(0, 0.6, frac)
    // the settings show only once the glass has nearly reached them, so they never spill past it
    readonly property real contentAlpha: smooth(0.78, 0.98, frac)

    ShaderEffect { // the glass in motion, as GlassPiece draws it at rest
        readonly property real m: 16
        visible: mo.moving
        x: mo.shapeX - m
        y: mo.gy - m
        width: mo.shapeW + m * 2
        height: mo.gh + m * 2
        fragmentShader: Qt.resolvedUrl("shaders/pane.frag.qsb")
        property vector4d tint: GlassBackdrop.glassTint(0.7)
        property vector2d size: Qt.vector2d(width, height)
        property real margin: m
        property real radius: Math.min(mo.shapeR, mo.gh / 2)
    }
}
