pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions

// Now-playing panel that drops out of the bar's media island. One row per
// player. Replaces modules/ii/mediaControls and answers the same IPC target name.
Scope {
    id: root

    readonly property var players: GlassMedia.players // most recently un-paused first

    readonly property bool wanted: GlobalStates.mediaControlsOpen
    readonly property real barH: Appearance.sizes.baseBarHeight

    // The window lives on a moment after closing, so the panel can pour back into the island.
    GlassLoader {
        wanted: root.wanted
        keepFor: 700

        component: GlassLayer {
            id: win

                        WlrLayershell.namespace: "quickshell:mediaControls"
            anchors {
                top: true
                left: true
                right: true
            }
            implicitHeight: root.barH + card.height + 60

            // Where the panel rests (window px = screen px). It pours out of the media island like
            // liquid (GlassLiquid).
            readonly property real targetX: Math.min(Math.max(GlassBackdrop.mediaAnchorRight - card.width, 8), win.width - card.width - 8)
            readonly property real targetY: root.barH + 6
            readonly property bool hasSource: GlassBackdrop.mediaAnchorRight - GlassBackdrop.mediaAnchorLeft > 4
            GlassLiquid {
                id: liquid
                shown: win.shown
                targetX: win.targetX
                targetY: win.targetY
                targetW: card.width
                targetH: card.height
                srcX: win.hasSource ? GlassBackdrop.mediaAnchorLeft : win.targetX + card.width - 40
                srcW: win.hasSource ? GlassBackdrop.mediaAnchorRight - GlassBackdrop.mediaAnchorLeft : 40
                srcY: GlassPanels.islandTop
                srcH: GlassPanels.islandHeight
                cornerRadius: 29 // the artwork's 13 + the 16 it sits in: concentric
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

            readonly property color ink: "white"
            readonly property color ink2: Qt.rgba(1, 1, 1, 0.72)
            property bool shown: false
            Component.onCompleted: shown = Qt.binding(() => root.wanted)

            FontLoader {
                id: sfFont
                source: Qt.resolvedUrl("../../../assets/fonts/SF-Pro-Text-Medium.otf")
            }

            // Close when the pointer is on neither the island nor the panel.
            GlassHold {
                held: cardHover.hovered || GlassBackdrop.mediaIslandHovered
                wanted: root.wanted
                leaveBeforeEntering: true
                closeDelay: 380
                untouchedDelay: 2500   // opened from the keyboard and never touched
                onClose: GlobalStates.mediaControlsOpen = false
            }
            Timer { // progress
                interval: 1000
                running: win.shown
                repeat: true
                onTriggered: root.players.forEach(p => { if (p.isPlaying) p.positionChanged() })
            }

            readonly property real glassMargin: 34
            // niri blurs what is behind the glass (ext-background-effect). Blur only while shown: on
            // close it goes at once, not when the window is destroyed, or niri blurs an empty patch
            // for that long (a frosted ghost).
            BackgroundEffect.blurRegion: Region {
                item: win.shown && liquid.blurShape.height > 8 ? liquid.blurShape : null
                radius: liquid.blurRadius
            }

            // The contents stay where they rest and are revealed by the growing glass.
            Item {
                id: reveal
                x: liquid.shapeX
                y: liquid.gy
                width: liquid.shapeW
                height: liquid.gh
                clip: liquid.moving

            Item {
                id: card
                readonly property real pad: 10
                width: 384
                height: Math.max(list.height, 56) + pad * 2
                x: win.targetX - reveal.x
                y: win.targetY - reveal.y
                opacity: win.shown ? liquid.contentAlpha : Math.min(liquid.contentAlpha, 0.6)

                // Pointer tracking for "is the pointer on this panel". It sits on top of everything in
                // the card, because rows and buttons underneath would otherwise swallow the hover and
                // the panel would think the pointer had left. It does not block clicks or row hover.
                Item {
                    anchors.fill: parent
                    z: 1000
                    HoverHandler { id: cardHover }
                }

                Column {
                    id: list
                    x: card.pad
                    y: card.pad
                    width: card.width - card.pad * 2
                    spacing: 0

                    Repeater {
                        model: ScriptModel { values: root.players }

                        Item {
                            id: row
                            required property MprisPlayer modelData
                            required property int index
                            readonly property MprisPlayer player: modelData
                            // Live streams report nonsense lengths; treat anything over a day as endless.
                            readonly property bool timed: player.length > 0 && player.length < 86400
                            readonly property bool live: !timed && player.isPlaying
                            width: list.width
                            height: 94

                            Rectangle { // divider between players
                                visible: row.index > 0
                                width: parent.width - 12
                                x: 6
                                height: 1
                                color: Qt.rgba(1, 1, 1, 0.14)
                            }

                            Rectangle { // soft shadow under the artwork
                                x: art.x + 2
                                y: art.y + 5
                                width: art.width - 4
                                height: art.height - 2
                                radius: art.radius + 1
                                color: Qt.rgba(0, 0, 0, 0.28)
                            }
                            ClippingRectangle {
                                id: art
                                x: 6 // with the card's 10 of padding: 16 in from the side and the top
                                y: 6
                                width: 54
                                height: 54
                                radius: 13
                                color: Qt.rgba(1, 1, 1, 0.10)
                                Image {
                                    anchors.centerIn: parent
                                    width: 22
                                    height: 22
                                    visible: cover.status !== Image.Ready
                                    source: Qt.resolvedUrl("../../../assets/icons/glassbar/music.svg")
                                    sourceSize: Qt.size(44, 44)
                                }
                                Image {
                                    id: cover
                                    anchors.fill: parent
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    sourceSize: Qt.size(160, 160)
                                    source: row.player.trackArtUrl ?? ""
                                }
                            }
                            Rectangle { // hairline of light around the artwork
                                anchors.fill: art
                                radius: art.radius
                                color: "transparent"
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.18)
                            }

                            Column {
                                anchors.left: art.right
                                anchors.leftMargin: 13
                                anchors.right: controls.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: art.verticalCenter
                                spacing: 3

                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    color: win.ink
                                    font.family: Appearance.font.family.main
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    text: StringUtils.cleanMusicTitle(row.player.trackTitle) || Translation.tr("Unknown")
                                }
                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    color: win.ink2
                                    font.family: Appearance.font.family.main
                                    font.pixelSize: 12
                                    text: row.player.trackArtist || row.player.identity || ""
                                }
                            }

                            Row {
                                id: controls
                                anchors.right: parent.right
                                anchors.rightMargin: 4
                                anchors.verticalCenter: art.verticalCenter
                                spacing: 3

                                component Key: MouseArea {
                                    id: key
                                    property int code
                                    property bool usable: true
                                    property bool primary: false
                                    width: primary ? 38 : 30
                                    height: width
                                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                    hoverEnabled: true
                                    enabled: usable
                                    opacity: usable ? 1 : 0.3
                                    scale: pressed ? 0.86 : (containsMouse ? 1.06 : 1)
                                    Behavior on scale { SpringAnimation { spring: 6; damping: 0.4; mass: 0.4 } }
                                    Rectangle { // the main button sits in its own bead of glass
                                        anchors.fill: parent
                                        radius: width / 2
                                        color: Qt.rgba(1, 1, 1, key.primary ? (key.containsMouse ? 0.26 : 0.16) : (key.containsMouse ? 0.14 : 0))
                                        border.width: key.primary ? 1 : 0
                                        border.color: Qt.rgba(1, 1, 1, 0.22)
                                        Behavior on color { ColorAnimation { duration: 120 } }
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        anchors.horizontalCenterOffset: key.primary && !row.player.isPlaying ? 1 : 0
                                        text: String.fromCodePoint(key.code)
                                        color: win.ink
                                        font.family: sfFont.name
                                        font.pixelSize: key.primary ? 16 : 13
                                    }
                                }
                                Key { code: 0x10028A; usable: row.player.canGoPrevious; onClicked: row.player.previous() }
                                Key { code: row.player.isPlaying ? 0x100286 : 0x100284; primary: true; usable: row.player.canTogglePlaying; onClicked: row.player.togglePlaying() }
                                Key { code: 0x10028C; usable: row.player.canGoNext; onClicked: row.player.next() }
                            }

                            // Scrubber: elapsed, bar, remaining. Streams get a LIVE badge instead.
                            Item {
                                x: 6
                                y: 70
                                width: parent.width - 12
                                height: 14

                                Text {
                                    color: win.ink2
                                    font.family: Appearance.font.family.main
                                    font.pixelSize: 11
                                    id: elapsed
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: row.timed
                                    text: StringUtils.friendlyTimeForSeconds(row.player.position)
                                }
                                Text {
                                    color: win.ink2
                                    font.family: Appearance.font.family.main
                                    font.pixelSize: 11
                                    id: remaining
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: row.timed
                                    anchors.right: parent.right
                                    text: "-" + StringUtils.friendlyTimeForSeconds(Math.max(row.player.length - row.player.position, 0))
                                }
                                Rectangle {
                                    visible: row.timed
                                    anchors.left: elapsed.right
                                    anchors.leftMargin: 9
                                    anchors.right: remaining.left
                                    anchors.rightMargin: 9
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 4
                                    radius: 2
                                    color: Qt.rgba(1, 1, 1, 0.20)
                                    Rectangle {
                                        width: Math.max(parent.width * Math.min(Math.max(row.player.position / row.player.length, 0), 1), height)
                                        height: parent.height
                                        radius: 2
                                        color: win.ink
                                    }
                                }
                                Row {
                                    visible: row.live
                                    spacing: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    Rectangle { width: 7; height: 7; radius: 3.5; color: "#ff453a"; anchors.verticalCenter: parent.verticalCenter }
                                    Text { font.family: Appearance.font.family.main; font.pixelSize: 11; color: "white"; font.weight: Font.DemiBold; font.letterSpacing: 0.8; text: Translation.tr("LIVE") }
                                }
                                Text {
                                    color: win.ink2
                                    font.family: Appearance.font.family.main
                                    font.pixelSize: 11
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !row.timed && !row.live
                                    text: Translation.tr("Paused")
                                }
                            }
                        }
                    }

                    Text { // nothing to show
                        visible: root.players.length === 0
                        width: list.width
                        height: 56
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        color: win.ink2
                        font.family: Appearance.font.family.main
                        font.pixelSize: 13
                        text: Translation.tr("Nothing is playing")
                    }
                }
            }
            }
        }
    }

    IpcHandler {
        target: "mediaControls"

        function toggle(): void {
            GlobalStates.mediaControlsOpen = !GlobalStates.mediaControlsOpen
        }

        function close(): void {
            GlobalStates.mediaControlsOpen = false
        }

        function open(): void {
            GlobalStates.mediaControlsOpen = true
        }
    }
}
// 
