import qs.modules.common
import qs.services
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import "../glassbar"

GlassLoader {
    id: root

    property Item hoverTarget
    default property Item contentItem
    property real popupBackgroundMargin: 0
    property bool pinned: false // keep open regardless of hover (e.g. click-to-expand)

    property string peekName: "" // lets `glassPanels peek <name>` hold this pop-up open
    // Optional: something shown to the RIGHT of the pop-up, outside it (the monitor pop-up's "stay"
    // pill and top-apps panel). It draws its own glass and must provide: implicitWidth/Height (room
    // to reserve), `hitItem` (the part showing now, or null) and `hitRadius`.
    property Item sideItem: null
    // Optional: tint the glass with a sky, { top: color, mid: color } with their alpha set (the weather
    // pop-up). It runs from the top colour through the middle one into the plain glass 4/5 of the way down.
    property var sky: null
    property bool sideHovered: false
    signal sideTapped() // a click on the side area (its own items may not get the press either)
    signal popupTapped() // a click on the pop-up itself (at `pointer`)
    // Where the pointer is on the pop-up (its own box, padding included) while popupHovered.
    // contentItem and sideItem are created outside this window and moved in, and Qt never routes
    // hover to items moved like that (their MouseAreas / HoverHandlers stay silent): pop-up
    // contents that care about hover read this instead.
    property point pointer: Qt.point(-1, -1)
    onSideHoveredChanged: if (!sideHovered) linger.restart()

    // Open while the pointer is on the bar icon OR on the pop-up itself. Leaving either keeps it a
    // moment longer (`linger`), so the pointer can cross the gap between icon and pop-up, or go back.
    property bool popupHovered: false
    readonly property bool targetHovered: !!hoverTarget && hoverTarget.containsMouse
    property Timer linger: Timer { interval: 350 }
    onTargetHoveredChanged: if (!targetHovered) linger.restart()
    onPopupHoveredChanged: if (!popupHovered) linger.restart()
    wanted: targetHovered || popupHovered || sideHovered || linger.running || pinned || (peekName.length > 0 && GlassPanels.peek === peekName)
    keepFor: 600   // the window lives on a moment after closing, so the pop-up can pour back into its icon

    component: PanelWindow {
        id: popupWindow
        color: "transparent"

        // Glass popup: see-through tinted pane with a thin bright rim; niri blurs what is behind it.
        // It pours out of the icon it belongs to like liquid (../glassbar/GlassLiquid), so on a bar at
        // the top the window reaches up over the bar, where the icon is.
        readonly property bool liquidBar: !Config.options.bar.vertical && !Config.options.bar.bottom
        readonly property real gm: 34       // room around the pane for its shadow
        readonly property real popTop: liquidBar ? Appearance.sizes.barHeight + 6 : gm // the pane's top, in the window
        readonly property real pad: 12
        readonly property real corner: 24 // pad + 12, the corner of tiles inside (weather): concentric

        anchors.left: !Config.options.bar.vertical || (Config.options.bar.vertical && !Config.options.bar.bottom)
        anchors.right: Config.options.bar.vertical && Config.options.bar.bottom
        anchors.top: Config.options.bar.vertical || (!Config.options.bar.vertical && !Config.options.bar.bottom)
        anchors.bottom: !Config.options.bar.vertical && Config.options.bar.bottom

        readonly property real sideGap: 10
        implicitWidth: popupBackground.implicitWidth + gm * 2 + (root.sideItem ? sideGap + root.sideItem.implicitWidth : 0)
        implicitHeight: Math.max(popupBackground.implicitHeight, root.sideItem ? root.sideItem.implicitHeight : 0) + popTop + gm

        // One plain item for the input area: the pop-up, plus the side part when it shows (and the gap
        // between them). A nested Region that only appears after the window opens was never applied,
        // so the pill could be seen but not hovered or clicked.
        mask: Region { item: hitArea }
        // Blur only while wanted: on close it goes at once, or niri blurs an empty patch while the
        // pop-up pours back (a frosted ghost).
        BackgroundEffect.blurRegion: Region {
            item: root.wanted && liquid.blurShape.height > 8 ? liquid.blurShape : null
            radius: liquid.blurRadius
            Region { item: root.wanted && sideHit.src ? sideHit : null; radius: root.sideItem?.hitRadius ?? 0 }
        }

        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        margins {
            left: {
                if (!Config.options.bar.vertical) return Math.max(8 - gm, root.QsWindow?.mapFromItem(
                    root.hoverTarget,
                    (root.hoverTarget.width - popupBackground.implicitWidth) / 2, 0
                ).x - gm);
                return Appearance.sizes.verticalBarWidth
            }
            top: {
                if (!Config.options.bar.vertical) return Appearance.sizes.barHeight + 6 - popTop;
                return root.QsWindow?.mapFromItem(
                    root.hoverTarget,
                    (root.hoverTarget.height - popupBackground.implicitHeight) / 2, 0
                ).y;
            }
            right: Appearance.sizes.verticalBarWidth
            bottom: Appearance.sizes.barHeight
        }
        WlrLayershell.namespace: "quickshell:popup"
        WlrLayershell.layer: WlrLayer.Overlay

        // What it pours out of, in window px: a circle round the hovered icon, and the island the icon
        // sits in, which the liquid never draws over (the bar draws it).
        readonly property real winX: margins.left
        readonly property real iconCX: (root.QsWindow?.mapFromItem(root.hoverTarget, root.hoverTarget.width / 2, 0).x ?? 0) - winX
        readonly property Item island: {
            let p = root.hoverTarget
            while (p && p.bandWidth === undefined) p = p.parent // GlassIsland
            return p
        }
        readonly property real islandX: island ? (root.QsWindow?.mapFromItem(island, 0, 0).x ?? 0) - winX : iconCX - GlassPanels.islandHeight / 2
        readonly property real islandW: island ? island.width : GlassPanels.islandHeight

        GlassLiquid { // the pop-up's glass (only around the pop-up: the window may be wider for sideItem)
            id: liquid
            shown: root.wanted
            targetX: popupBackground.x
            targetY: popupBackground.y
            targetW: popupBackground.width
            targetH: popupBackground.height
            srcX: popupWindow.liquidBar ? popupWindow.iconCX - GlassPanels.islandHeight / 2 : popupBackground.x + popupBackground.width / 2 - 13
            srcW: GlassPanels.islandHeight
            srcY: popupWindow.liquidBar ? GlassPanels.islandTop : popupBackground.y
            srcH: GlassPanels.islandHeight
            hideX: popupWindow.liquidBar ? popupWindow.islandX : srcX
            hideW: popupWindow.liquidBar ? popupWindow.islandW : srcW
            cornerRadius: popupWindow.corner
        }

        Rectangle { // the sky tint, over the glass and under the contents
            visible: !!root.sky
            opacity: liquid.contentAlpha
            anchors.fill: popupBackground
            radius: popupWindow.corner
            gradient: Gradient {
                GradientStop { position: 0; color: root.sky ? root.sky.top : "transparent" }
                GradientStop { position: 0.42; color: root.sky ? root.sky.mid : "transparent" }
                GradientStop { position: 0.82; color: "transparent" }
            }
        }
        Item {
            id: popupBackground
            x: popupWindow.gm
            y: popupWindow.popTop
            opacity: root.wanted ? liquid.contentAlpha : Math.min(liquid.contentAlpha, 0.6)
            implicitWidth: root.contentItem.implicitWidth + popupWindow.pad * 2
            implicitHeight: root.contentItem.implicitHeight + popupWindow.pad * 2
            width: implicitWidth
            height: implicitHeight
            children: [root.contentItem]
        }
        Item {
            id: sideHolder
            x: popupBackground.x + popupBackground.width + popupWindow.sideGap
            y: popupWindow.popTop // same top as the pop-up, so sideItem can line things up with its rows
            opacity: liquid.contentAlpha
            width: root.sideItem ? root.sideItem.implicitWidth : 0
            height: root.sideItem ? root.sideItem.implicitHeight : 0
            children: root.sideItem ? [root.sideItem] : []
        }
        Item { // sideItem's showing part (hitItem) in WINDOW coordinates. A Region takes an item's x/y as
               // window positions, so pointing it at hitItem (nested in sideHolder) put the input and
               // blur areas at the window's top-left corner: the pill could not be hovered or clicked.
            id: sideHit
            readonly property Item src: root.sideItem?.hitItem ?? null
            x: sideHolder.x + (src ? src.x : 0)
            y: sideHolder.y + (src ? src.y : 0)
            width: src ? src.width : 0
            height: src ? src.height : 0
        }
        Item {
            id: hitArea
            readonly property bool side: !!sideHit.src
            x: popupBackground.x
            y: side ? Math.min(popupBackground.y, sideHit.y) : popupBackground.y
            // nothing while it pours back, so the pointer can't catch it on the way out
            width: !root.wanted ? 0 : (side ? sideHit.x + sideHit.width : popupBackground.x + popupBackground.width) - x
            height: !root.wanted ? 0 : (side ? Math.max(popupBackground.y + popupBackground.height, sideHit.y + sideHit.height) : popupBackground.y + popupBackground.height) - y
        }
        Item { // hover over the side area, from the pop-up's edge on: the gap counts, so crossing it is safe
            x: popupBackground.x + popupBackground.width
            y: popupWindow.popTop
            width: root.sideItem ? popupWindow.sideGap + root.sideItem.implicitWidth : 0
            height: root.sideItem ? root.sideItem.implicitHeight : 0
            z: 1000
            HoverHandler { onHoveredChanged: root.sideHovered = hovered }
            TapHandler { onTapped: root.sideTapped() }
            Component.onDestruction: root.sideHovered = false
        }
        Item { // on top of the contents so their own mouse areas can't hide the pointer from it
            anchors.fill: popupBackground
            z: 1000
            HoverHandler {
                onHoveredChanged: root.popupHovered = hovered
                onPointChanged: root.pointer = point.position
            }
            TapHandler { onTapped: root.popupTapped() }
            Component.onDestruction: root.popupHovered = false
        }
    }
}
