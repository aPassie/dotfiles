import QtQuick
import qs.services

// The liquid opening shared by the drop-down panels (GlassPanel, the media panel, hover pop-ups).
// Put it straight in the PanelWindow: it works in window px. The glass grows out of the island it
// belongs to on springs (GlassRectSpring), joined to the island by a neck that thins and lets go
// as it settles, and pours back in when it closes (shaders/liquid.frag).
//
// The panel keeps its contents at the target rect and reveals them with shapeX/gy/shapeW/gh,
// fading them in with contentAlpha; it blurs `blurShape`.
GlassRectSpring {
    id: liq

    property bool shown: false
    // where the glass rests
    property real targetX: 0
    property real targetY: 0
    property real targetW: 0
    property real targetH: 0
    // the island it grows out of
    property real srcX: 0
    property real srcY: 0
    property real srcW: 0
    property real srcH: 0
    // the whole island, which the bar draws: kept clear (defaults to the source)
    property real hideX: srcX
    property real hideW: srcW
    property real cornerRadius: 29

    open: shown
    from: Qt.rect(srcX, srcY, srcW, srcH)
    to: Qt.rect(targetX, targetY, targetW, targetH)
    Component.onCompleted: begin()
    onShownChanged: begin()

    // 0 = still the island, 1 = the whole panel
    readonly property real frac: Math.max(0, (gh - srcH) / Math.max(targetH - srcH, 1))
    readonly property real shapeR: srcH / 2 + (cornerRadius - srcH / 2) * smooth(0, 0.6, frac)
    // The neck only exists mid-way: a smooth minimum makes the joined shape a little bigger than
    // its parts, so at the ends (panel inside the island, or settled) the pull must be zero, or the
    // island gets an outline bigger than itself.
    readonly property real neckWidth: 6 + 24 * liquidity
    readonly property real neck: neckWidth * smooth(0.0, 0.25, frac) * (1 - smooth(0.45, 0.98, frac))
    readonly property real contentAlpha: smooth(0.55, 0.95, frac)
    readonly property bool gone: !shown && frac <= 0.02

    // The area niri blurs: the glass below the island. niri blurs rounded rectangles only, so the
    // neck itself stays clear for the moment it exists.
    readonly property Item blurShape: blur
    readonly property real blurRadius: Math.min(shapeR, blur.height / 2)
    Item {
        id: blur
        readonly property real glassTop: Math.max(liq.gy, liq.srcY + liq.srcH)
        x: liq.shapeX
        y: glassTop
        width: liq.shapeW
        height: Math.max(liq.gy + liq.gh - glassTop, 0)
    }

    ShaderEffect { // the glass: island neck + panel as one liquid surface
        readonly property real m: 34
        x: Math.min(liq.srcX, liq.hideX, liq.shapeX) - m
        y: 0
        width: Math.max(liq.srcX + liq.srcW, liq.hideX + liq.hideW, liq.shapeX + liq.shapeW) + m - x
        height: Math.max(liq.gy + liq.gh, liq.srcY + liq.srcH) + m
        visible: !liq.gone
        fragmentShader: Qt.resolvedUrl("shaders/liquid.frag.qsb")
        property vector4d tint: GlassBackdrop.glassTint(0.66)
        property vector2d size: Qt.vector2d(width, height)
        property vector2d origin: Qt.vector2d(x, y)
        property vector4d src: Qt.vector4d(liq.srcX, liq.srcY, liq.srcW, liq.srcH)
        property vector4d hide: Qt.vector4d(liq.hideX, liq.srcY, liq.hideW, liq.srcH)
        property vector4d pan: Qt.vector4d(liq.shapeX, liq.gy, liq.shapeW, liq.gh)
        property real panR: liq.shapeR
        property real k: liq.neck
        property real margin: m
        property real shade: liq.smooth(0.0, 0.35, liq.frac)
    }
}
