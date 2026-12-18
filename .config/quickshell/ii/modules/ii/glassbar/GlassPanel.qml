pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common

// A see-through glass panel that drops out of the bar: tinted, thin bright rim, with niri
// blurring what is behind it. Used for Wi-Fi, Bluetooth, notifications, phone, Claude and the
// app menu.
//
// It opens like liquid, out of the island it belongs to (GlassLiquid).
Scope {
    id: root

    required property string name          // key in GlassPanels.open
    property real panelWidth: 300
    property real anchorRight: GlassPanels.statusRight
    // What the panel grows out of, in screen px: by default a circle round its own icon in the
    // status island (Wi-Fi, Bluetooth, phone, notifications), else the whole status island.
    readonly property real iconX: ({ wifi: GlassPanels.wifiX, bluetooth: GlassPanels.bluetoothX, phone: GlassPanels.phoneX, notifications: GlassPanels.notificationsX })[name] ?? 0
    property real sourceLeft: iconX > 0 ? iconX - GlassPanels.islandHeight / 2 : GlassPanels.statusLeft
    property real sourceRight: iconX > 0 ? iconX + GlassPanels.islandHeight / 2 : GlassPanels.statusRight
    // the whole island it sits in, which the liquid never draws over
    property real islandLeft: iconX > 0 ? GlassPanels.statusLeft : sourceLeft
    property real islandRight: iconX > 0 ? GlassPanels.statusRight : sourceRight
    required property Component body        // the panel's contents; gets `width` set
    // Corners are concentric: the panel's corner is its rows' corner plus the padding around them,
    // so the curves run parallel. 19 = a GlassRow's pill; a panel of smaller rows sets its own.
    property real innerRadius: 19
    readonly property real pad: 10
    readonly property real cornerRadius: innerRadius + pad

    readonly property bool wanted: GlassPanels.open === name
    readonly property real barH: Appearance.sizes.baseBarHeight

    // The window lives on a moment after closing, so the panel can pour back into its island.
    GlassLoader {
        wanted: root.wanted
        keepFor: 700

        component: GlassLayer {
            id: win

                        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
            anchors {
                top: true
                left: true
                right: true
            }
            implicitHeight: root.barH + card.height + 60

            // ── Where the panel rests, and the island it grows out of (window px = screen px) ──
            readonly property real targetX: Math.min(Math.max(root.anchorRight - root.panelWidth, 8), win.width - root.panelWidth - 8)
            readonly property real targetY: root.barH + 6
            readonly property bool hasSource: root.sourceRight - root.sourceLeft > 4

            GlassLiquid {
                id: liquid
                shown: win.shown
                targetX: win.targetX
                targetY: win.targetY
                targetW: root.panelWidth
                targetH: card.height
                srcX: win.hasSource ? root.sourceLeft : win.targetX + root.panelWidth - 40
                srcW: win.hasSource ? root.sourceRight - root.sourceLeft : 40
                srcY: GlassPanels.islandTop
                srcH: GlassPanels.islandHeight
                hideX: win.hasSource ? root.islandLeft : srcX
                hideW: win.hasSource ? root.islandRight - root.islandLeft : srcW
                cornerRadius: root.cornerRadius
            }

            // Input area: the panel at its full size while open, nothing while it pours back in.
            mask: Region { item: hitShape }
            Item {
                id: hitShape
                x: win.targetX
                y: win.targetY
                width: win.shown ? card.width : 0
                height: win.shown ? card.height : 0
            }

            property bool shown: false
            Component.onCompleted: shown = Qt.binding(() => root.wanted)

            // Close a moment after the pointer has left both the panel and the icons above it.
            GlassHold {
                held: cardHover.hovered || GlassPanels.anchorHovered || GlassPanels.pinned
                wanted: root.wanted
                onClose: GlassPanels.close()
            }

            // Blur only while shown: on close it goes at once, not when the window is destroyed after the
            // close, or niri blurs an empty patch for that long (a frosted ghost).
            BackgroundEffect.blurRegion: Region {
                item: win.shown && liquid.blurShape.height > 8 ? liquid.blurShape : null
                radius: liquid.blurRadius
            }

            // The contents stay where they rest and are revealed by the growing glass: clipped to
            // it, fading in once the panel is mostly open.
            Item {
                id: reveal
                x: liquid.shapeX
                y: liquid.gy
                width: liquid.shapeW
                height: liquid.gh
                clip: liquid.moving

                Item {
                    id: card
                    readonly property real pad: root.pad
                    x: win.targetX - reveal.x
                    y: win.targetY - reveal.y
                    width: root.panelWidth
                    height: content.height + pad * 2
                    opacity: win.shown ? liquid.contentAlpha : Math.min(liquid.contentAlpha, 0.6)
                    focus: true
                    Keys.onEscapePressed: GlassPanels.close()

                    // Pointer tracking for "is the pointer on this panel". It sits on top of everything in
                    // the card, because rows and buttons underneath would otherwise swallow the hover and
                    // the panel would think the pointer had left. It does not block clicks or row hover.
                    Item {
                        anchors.fill: parent
                        z: 1000
                        HoverHandler { id: cardHover }
                    }

                    Loader {
                        id: content
                        x: card.pad
                        y: card.pad + (1 - liquid.contentAlpha) * -6
                        width: card.width - card.pad * 2
                        sourceComponent: root.body
                    }
                }
            }
        }
    }
}
