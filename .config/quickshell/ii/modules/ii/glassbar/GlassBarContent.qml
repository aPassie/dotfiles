pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.ii.bar

Item {
    id: root

    required property var screen
    required property real barH
    readonly property real hug: Appearance.rounding.screenRounding
    readonly property real bandH: barH + hug
    readonly property real islandH: 26
    readonly property real islandY: (barH - islandH) / 2
    readonly property Item inputRegion: inputArea
    // Touching this loads the service at start-up, so the night-light schedule and its IPC work
    // before the Control Centre has ever been opened.
    readonly property bool nightLightOn: GlassControls.nightOn

    readonly property color ink: "white"
    readonly property color ink2: Qt.rgba(1, 1, 1, 0.74)
    readonly property color hair: Qt.rgba(1, 1, 1, 0.22)
    readonly property color warn: "#ff7a70"
    readonly property string textFont: "Outfit" // his pick for the bar (installed in ~/.local/share/fonts/outfit)

    component Label: GlassBarLabel {}
    component Glyph: GlassBarGlyph {}
    component Drawn: Image { // one of the hand-drawn glyphs
        property string name
        source: Qt.resolvedUrl(`../../../assets/icons/glassbar/${name}.svg`)
        sourceSize: Qt.size(36, 36)
        width: 16
        height: 16
    }
    component Hair: Rectangle {
        width: 1
        height: 14
        color: root.hair
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    }
    component Island: GlassIsland {
        backdrop: stripImage
        bandWidth: root.width
        bandHeight: root.bandH
        height: root.islandH
    }

    // ── Backdrop: the strip of wallpaper that sits behind the bar ──────────
    property int stripRev: 0
    property bool stripStale: false // asked for again during a build
    readonly property real dpr: screen?.devicePixelRatio ?? 1
    readonly property string stripBase: `${GlassBackdrop.cacheDir}/strip-${screen?.name ?? "x"}`

    function buildStrip() {
        if (GlassBackdrop.wallpapers.length === 0 || !screen) return
        // One build at a time; a build overtaken by a newer request is not shown
        if (stripProc.running) { stripStale = true; return }
        stripProc.rev = stripRev + 1
        stripProc.running = true
    }
    Process {
        id: stripProc
        property int rev: 0
        command: ["sh", "-c",
            "d=$1 w=$2 h=$3 b=$4 rev=$5 base=$6; shift 6; mkdir -p \"$d\" && rm -f \"$base\"-*.png; i=0; " +
            "for f; do magick \"$f\" -resize \"${w}x$h^\" -gravity center -extent \"${w}x$h\" " +
            "-gravity North -crop \"${w}x$b+0+0\" +repage \"$base-$rev-$i.png\"; i=$((i+1)); done",
            "sh", GlassBackdrop.cacheDir,
            Math.round((root.screen?.width ?? 0) * root.dpr), Math.round((root.screen?.height ?? 0) * root.dpr),
            Math.round(root.bandH * root.dpr), rev, root.stripBase, ...GlassBackdrop.wallpapers]
        onExited: (code) => {
            if (root.stripStale) {
                root.stripStale = false
                Qt.callLater(root.buildStrip)
            } else if (code === 0) root.stripRev = rev
        }
    }
    Connections {
        target: GlassBackdrop
        function onRevisionChanged() { root.buildStrip() }
    }
    Component.onCompleted: buildStrip()

    Item { // one strip per wallpaper, faded while swaybg-desktops slides
        id: stripImage
        visible: false
        layer.enabled: true
        width: root.width
        height: root.bandH
        Repeater {
            model: GlassBackdrop.wallpapers.length
            Image {
                required property int index
                anchors.fill: parent
                cache: false
                asynchronous: true
                source: root.stripRev > 0 ? `file://${root.stripBase}-${root.stripRev}-${index}.png` : ""
                opacity: index <= GlassBackdrop.indexFor(root.screen?.name ?? "") ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: GlassBackdrop.fadeMs; easing.type: Easing.InOutQuad } }
            }
        }
    }

    ShaderEffect { // tinted band plus the two hug corners; off so only the islands show on the wallpaper
        visible: false
        width: root.width
        height: root.bandH
        fragmentShader: Qt.resolvedUrl("shaders/band.frag.qsb")
        property var source: stripImage
        property vector4d tint: GlassBackdrop.glassTint(GlassBackdrop.tintStrength)
        property vector2d size: Qt.vector2d(width, height)
        property real barH: root.barH
        property real radius: root.hug
    }

    Item {
        id: inputArea
        width: root.width
        height: root.barH
    }

    // Scroll on the left half for brightness, on the right half for volume
    Item {
        width: root.width / 2
        height: root.barH
        WheelHandler {
            onWheel: (e) => { if (e.angleDelta.y > 0) Brightness.increaseBrightness(); else Brightness.decreaseBrightness() }
        }
    }
    Item {
        x: root.width / 2
        width: root.width / 2
        height: root.barH
        WheelHandler {
            onWheel: (e) => { if (e.angleDelta.y > 0) Audio.incrementVolume(); else Audio.decrementVolume() }
        }
    }

    // ── Far left: workspace ring, focused app and window title ─────────────
    readonly property var outputWorkspaces: Niri.workspacesForOutput(screen?.name ?? "")
    readonly property string activeAppId: Niri.activeWindow?.appId ?? ""
    readonly property string activeTitle: Niri.activeWindow?.title ?? ""

    Row {
        id: leftRow
        x: 18
        height: root.barH
        spacing: 10

        Canvas {
            id: ring
            anchors.verticalCenter: parent.verticalCenter
            width: 20
            height: 20
            property int count: Math.max(root.outputWorkspaces.length, 1)
            property int current: Math.max(root.outputWorkspaces.findIndex(w => w.is_active), 0)
            onCountChanged: requestPaint()
            onCurrentChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const r = 7, c = 2 * Math.PI * r
                const gap = count > 1 ? Math.min(3.4, c / count * 0.32) : 0
                for (let i = 0; i < count; i++) {
                    const a0 = -Math.PI / 2 + i * 2 * Math.PI / count + (gap / 2) / r
                    const a1 = a0 + (c / count - gap) / r
                    ctx.beginPath()
                    ctx.arc(10, 10, r, a0, a1)
                    ctx.lineWidth = i === current ? 3 : 2.2
                    ctx.strokeStyle = i === current ? "#ffffff" : "rgba(255,255,255,0.34)"
                    ctx.stroke()
                }
            }
        }
        Label {
            id: appName
            anchors.verticalCenter: parent.verticalCenter
            font.weight: Font.DemiBold
            text: {
                DesktopEntries.applications.values.length // re-evaluate once desktop entries have loaded
                if (root.activeAppId.length === 0) return Translation.tr("Desktop")
                return (DesktopEntries.byId(root.activeAppId) ?? DesktopEntries.heuristicLookup(root.activeAppId))?.name ?? root.activeAppId
            }
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, Math.min(implicitWidth, 300, root.baseGroupLeft - 24 - x - parent.x))
            elide: Text.ElideRight
            color: root.ink2
            font.weight: Font.Normal
            text: root.activeTitle
        }
    }

    // ── Centre: monitoring + app strip, centred together ───────────────────
    readonly property real centerGap: strip.empty ? 0 : 8
    // Centred while there is room. When the right-hand islands (media player, Claude…) need the
    // space, the group slides left instead of the media player being dropped; it only goes as far
    // as the focused app's name, and the media player hides if even that is not enough.
    readonly property real groupWidth: monIsland.width + centerGap + (strip.empty ? 0 : strip.baseWidth)
    readonly property real rightFixed: 18 + clockMouse.width + wbIsland.width + statusIsland.width + rightRow.spacing * 2
        + (claudeIsland.visible ? claudeIsland.width + rightRow.spacing : 0)
    readonly property real mediaWant: mediaIsland.present ? mediaIsland.width + rightRow.spacing : 0
    readonly property real groupMinLeft: leftRow.x + appName.x + appName.width + 16
    readonly property bool mediaFits: groupMinLeft + groupWidth + 16 + mediaWant + rightFixed <= width
    readonly property real groupTarget: Math.max(groupMinLeft,
        Math.min((width - groupWidth) / 2, width - rightFixed - (mediaFits ? mediaWant : 0) - 16 - groupWidth))
    property real baseGroupLeft: groupTarget
    Behavior on baseGroupLeft { GlassEase { duration: 220 } }
    readonly property real baseAppsLeft: baseGroupLeft + monIsland.width + centerGap

    HoverHandler {
        id: pointer
        onPointChanged: root.updateCursor()
        onHoveredChanged: root.updateCursor()
    }
    function updateCursor() {
        const px = pointer.point.position.x, py = pointer.point.position.y
        const l = appsIsland.offsetX, r = l + appsIsland.width
        strip.cursor = (pointer.hovered && !strip.empty && py <= barH && px >= l && px <= r) ? px - baseAppsLeft : -1
    }

    Row {
        id: centerGroup
        // Keep the point under the pointer still while the strip stretches.
        x: root.baseGroupLeft - (appsIsland.width - strip.baseWidth) * strip.anchorT * (strip.empty ? 0 : 1)
        y: root.islandY
        spacing: root.centerGap

        Island {
            id: monIsland
            width: monRow.implicitWidth + 24

            MouseArea {
                id: monMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                GlassMonitorPopup { hoverTarget: monMouse }
            }
            Row {
                id: monRow
                anchors.centerIn: parent
                height: parent.height
                spacing: 13

                component Stat: Row {
                    property alias value: num.text
                    property color tone: root.ink
                    default property alias icon: slot.data
                    height: parent.height
                    spacing: 6
                    Item { id: slot; width: childrenRect.width; height: parent.height }
                    Label {
                        id: num
                        anchors.verticalCenter: parent.verticalCenter
                        width: numMetrics.width
                        color: parent.tone
                        TextMetrics { id: numMetrics; font: num.font; text: "100%" }
                    }
                }
                Stat {
                    value: Math.round(ResourceUsage.memoryUsedPercentage * 100) + "%"
                    Glyph { code: GlassPanels.sf.memory; height: parent.height }
                }
                Stat {
                    tone: root.ink2
                    value: Math.round(ResourceUsage.swapUsedPercentage * 100) + "%"
                    Drawn { name: "swap"; opacity: 0.74; anchors.verticalCenter: parent.verticalCenter }
                }
                Stat {
                    value: Math.round(ResourceUsage.cpuUsage * 100) + "%"
                    Drawn { name: "cpu"; anchors.verticalCenter: parent.verticalCenter }
                }
            }
        }

        Island {
            id: appsIsland
            visible: !strip.empty
            width: strip.implicitWidth
            Behavior on width { GlassEase { duration: 110 } }

            AppStrip {
                id: strip
                height: parent.height
                output: root.screen?.name ?? ""
                ink: root.ink
                ink2: root.ink2
                hair: root.hair
            }
        }
    }

    Rectangle { // name of the app under the pointer
        visible: strip.hoveredIndex >= 0
        x: appsIsland.offsetX + strip.hoveredCenter - width / 2
        y: root.barH + 4
        width: appLabel.implicitWidth + 20
        height: 24
        radius: height / 2 // a pill, like the islands it hangs from
        color: Qt.rgba(GlassBackdrop.tint.r, GlassBackdrop.tint.g, GlassBackdrop.tint.b, 0.86)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.14)
        Label {
            id: appLabel
            anchors.centerIn: parent
            font.pixelSize: 12
            text: strip.hoveredLabel
        }
    }

    // ── Right: media, status, weather + battery, then bare date and time ───
    Binding { target: GlassBackdrop; property: "mediaIslandHovered"; value: mediaMouse.containsMouse && mediaIsland.visible }
    Binding { target: GlassBackdrop; property: "mediaAnchorRight"; value: mediaIsland.offsetX + mediaIsland.width } // the media island's own right edge, whatever sits beside it
    Binding { target: GlassBackdrop; property: "mediaAnchorLeft"; value: mediaIsland.offsetX }
    Binding { target: GlassPanels; property: "statusRight"; value: statusIsland.offsetX + statusIsland.width }
    Binding { target: GlassPanels; property: "anchorHovered"; value: statusMouse.containsMouse || clockMouse.containsMouse || claudeSense.hovered }
    Binding { target: GlassPanels; property: "claudeRight"; value: claudeIsland.offsetX + claudeIsland.width }
    Binding { target: GlassPanels; property: "statusLeft"; value: statusIsland.offsetX }
    Binding { target: GlassPanels; property: "claudeLeft"; value: claudeIsland.offsetX }
    Binding { target: GlassPanels; property: "islandTop"; value: root.islandY }
    Binding { target: GlassPanels; property: "islandHeight"; value: root.islandH }
    Binding { target: GlassPanels; property: "wifiX"; value: statusIsland.offsetX + statusRow.x + statusRow.wifiX }
    Binding { target: GlassPanels; property: "bluetoothX"; value: statusIsland.offsetX + statusRow.x + statusRow.bluetoothX }
    Binding { target: GlassPanels; property: "notificationsX"; value: statusIsland.offsetX + statusRow.x + statusRow.notificationsX }
    Row {
        id: rightRow
        anchors.right: parent.right
        anchors.rightMargin: 18
        height: root.barH
        spacing: 8

        Island { // shown for as long as a player exists (tab open), playing or paused
            id: mediaIsland
            readonly property MprisPlayer player: GlassMedia.current
            readonly property bool present: !!player && (player.trackTitle ?? "").length > 0
            visible: present && root.mediaFits
            anchors.verticalCenter: parent.verticalCenter
            width: mediaRow.implicitWidth + 24

            MouseArea {
                id: mediaMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                onEntered: GlobalStates.mediaControlsOpen = true
                onPressed: (event) => {
                    if (event.button === Qt.MiddleButton) mediaIsland.player.togglePlaying()
                    else if (event.button === Qt.RightButton) mediaIsland.player.next()
                    else GlobalStates.mediaControlsOpen = !GlobalStates.mediaControlsOpen
                }
            }
            Row {
                id: mediaRow
                anchors.centerIn: parent
                height: parent.height
                spacing: 6
                Drawn { name: "music"; anchors.verticalCenter: parent.verticalCenter }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 170)
                    elide: Text.ElideRight
                    text: StringUtils.cleanMusicTitle(mediaIsland.player?.trackTitle) || ""
                }
                Label {
                    visible: text.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 120)
                    elide: Text.ElideRight
                    color: root.ink2
                    font.weight: Font.Normal
                    text: mediaIsland.player?.trackArtist ?? ""
                }
            }
        }

        Island { // Claude Code: folder and state of the session that most needs him
            id: claudeIsland
            readonly property var session: ClaudeStatus.top
            readonly property string kind: session ? ClaudeStatus.shown(session) : "idle"
            visible: Config.options.bar.claudePill && session !== null
            anchors.verticalCenter: parent.verticalCenter
            width: claudeRow.implicitWidth + 22

            Row {
                id: claudeRow
                anchors.centerIn: parent
                height: parent.height
                spacing: 7
                Image { // the Claude mark; deliberately still (animating it cost about 2.4 W)
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16
                    height: 16
                    sourceSize: Qt.size(48, 48)
                    source: Qt.resolvedUrl("../../../assets/icons/glassbar/claude-mark.svg")
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 150)
                    elide: Text.ElideRight
                    text: claudeIsland.session?.dir ?? ""
                }
                Label {
                    visible: claudeIsland.kind !== "idle"
                    anchors.verticalCenter: parent.verticalCenter
                    text: claudeIsland.kind === "asking" ? "Asking" : claudeIsland.kind === "done" ? "Done" : "Working…"
                    color: claudeIsland.kind === "asking" ? "#ffb224" : claudeIsland.kind === "done" ? "#6ee7a0" : root.ink2
                    font.weight: claudeIsland.kind === "working" ? Font.Normal : Font.Medium
                }
                Label {
                    visible: ClaudeStatus.sessions.length > 1
                    anchors.verticalCenter: parent.verticalCenter
                    text: "+" + (ClaudeStatus.sessions.length - 1)
                    font.pixelSize: 12
                    opacity: 0.8
                }
            }
            TapHandler { onTapped: { GlassPanels.close(); ClaudeStatus.focus(claudeIsland.session) } }
            GlassHoverSense { // resting on it lists every session
                id: claudeSense
                onContainsMouseChanged: if (containsMouse) GlassPanels.open = "claude"
            }
        }

        Island { // Wi-Fi, Bluetooth, mute indicators, notifications
            id: statusIsland
            anchors.verticalCenter: parent.verticalCenter
            width: statusRow.implicitWidth + 24

            MouseArea { // hover only: keeps an open panel alive while the pointer is on its icon
                id: statusMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
            }
            GlassStatusIcons {
                id: statusRow
                anchors.centerIn: parent
                height: parent.height
            }
        }

        Island { // weather and battery
            id: wbIsland
            anchors.verticalCenter: parent.verticalCenter
            width: wbRow.implicitWidth + 24
            visible: Config.options.bar.weather.enable || Battery.available

            GlassWeatherBattery {
                id: wbRow
                anchors.centerIn: parent
                height: parent.height
            }
        }

        MouseArea { // bare date and time
            id: clockMouse
            anchors.verticalCenter: parent.verticalCenter
            width: clockRow.implicitWidth + 6
            height: parent.height
            hoverEnabled: true
            onClicked: GlassPanels.toggle("control") // Control Centre, with the day right under the clock
            Row {
                id: clockRow
                anchors.right: parent.right
                height: parent.height
                spacing: 8
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.ink2
                    font.weight: Font.Normal
                    text: Qt.locale().toString(DateTime.clock.date, "ddd d MMM")
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    font.weight: Font.DemiBold
                    text: DateTime.time
                }
            }
        }
    }
}
