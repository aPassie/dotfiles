pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.models.quickToggles

// Control Centre, macOS 27 style: no backing panel, every control is its own piece of glass.
// Opens from the date and time. The day (calendar, to-do, timer) sits directly under the clock,
// the controls sit to its left.
Scope {
    id: root

    readonly property bool wanted: GlassPanels.open === "control"
    // Kept in GlassPanels so they can also be set over IPC
    readonly property string detail: GlassPanels.controlDetail   // which control's settings are showing
    readonly property string confirm: GlassPanels.controlConfirm // "restart" or "shutdown" while asking
    readonly property real barH: Appearance.sizes.baseBarHeight

    // The same switch logic the sidebar used
    IdleInhibitorToggle { id: keepAwake }
    MicToggle { id: micToggle }
    DisplayModeToggle { id: displayMode }
    DgpuToggle { id: dgpu }

    function state(t) {
        return (t.statusText && t.statusText.length > 0) ? t.statusText : (t.toggled ? Translation.tr("On") : Translation.tr("Off"))
    }

    // The window lives on a moment after closing, so the close fade can play.
    GlassLoader {
        wanted: root.wanted
        keepFor: 200

        component: GlassLayer {
            id: win

                        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
            anchors {
                top: true
                left: true
                right: true
            }
            implicitHeight: root.barH + Math.max(controls.height, day.height, detailPane.height) + 60
            mask: Region { item: area }
            // Blur only while shown: on close it goes at once, not when the window is destroyed after the
            // fade, or niri blurs an empty patch for the length of the fade (a frosted ghost).
            BackgroundEffect.blurRegion: Region {
                Region { item: win.shown ? (root.detail.length === 0 ? cap1 : null) : null; radius: 28 }
                Region { item: win.shown ? (root.detail.length === 0 ? cap2 : null) : null; radius: 28 }
                Region { item: win.shown ? (root.detail.length === 0 ? cap3 : null) : null; radius: 28 }
                Region { item: win.shown ? (root.detail.length === 0 ? cap4 : null) : null; radius: 28 }
                Region { item: win.shown ? (root.detail.length === 0 ? cap5 : null) : null; radius: 28 }
                Region { item: win.shown ? (root.detail.length === 0 ? bead1 : null) : null; radius: 24 }
                Region { item: win.shown ? (root.detail.length === 0 ? bead2 : null) : null; radius: 24 }
                Region { item: win.shown ? (root.detail.length === 0 ? bead3 : null) : null; radius: 24 }
                Region { item: win.shown ? (root.detail.length === 0 ? bead4 : null) : null; radius: 24 }
                Region { item: win.shown ? (root.detail.length === 0 ? upPill : null) : null; radius: 15 }
                Region { item: win.shown ? (root.detail.length === 0 ? brightness : null) : null; radius: 24 }
                Region { item: win.shown ? (root.detail.length === 0 ? volume : null) : null; radius: 24 }
                Region { item: win.shown ? cal : null; radius: cal.radius }
                Region { item: win.shown ? todo : null; radius: 24 }
                Region { item: win.shown ? timerPiece : null; radius: timerPiece.radius }
                Region { item: win.shown && !morph.moving ? (root.detail.length > 0 ? detailPane : null) : null; radius: detailPane.radius }
                Region { item: win.shown ? ((root.detail.length === 0 && root.confirm.length > 0) ? confirmPiece : null) : null; radius: 23 }
            }

            property bool shown: false
            Component.onCompleted: { prevDetail = root.detail; shown = Qt.binding(() => root.wanted) }

            // ── A tile stretches out into its settings like liquid, and back ──
            // The piece that was clicked morphs into the settings pane (GlassMorph) while the other
            // controls fade away; Back pours the pane back into that piece.
            property Item morphFrom: null       // set by a control that opens settings no tile owns
            property Item morphItem: null       // the piece the current settings came out of
            property string lastKind: ""        // the settings still showing while they shrink back
            property string prevDetail: ""   // what showed before the latest change (a plain value, not a binding)
            readonly property var detailSources: ({ night: cap1, awake: cap2, mic: cap3, displays: cap5, sound: volume, power: bead4 })
            function rectOf(p) { const q = p.mapToItem(win.contentItem, 0, 0); return Qt.rect(q.x, q.y, p.width, p.height) }
            function detailRect() { return Qt.rect(detailPane.x, detailPane.y, detailPane.width, detailPane.height) }
            Connections {
                target: root
                function onDetailChanged() {
                    const fromControls = win.prevDetail.length === 0
                    win.prevDetail = root.detail
                    if (root.detail.length > 0) {
                        win.lastKind = root.detail
                        const src = win.morphFrom ?? win.detailSources[root.detail] ?? null
                        win.morphFrom = null
                        // only when the controls were on screen to grow out of
                        if (!src || !win.shown || !fromControls || (morph.moving && morph.open)) return
                        win.morphItem = src
                        src.glass = false
                        morph.from = win.rectOf(src)
                        morph.to = win.detailRect()
                        morph.open = true
                        morph.begin()
                    } else if (win.morphItem) {
                        win.morphItem.glass = false
                        morph.from = win.rectOf(win.morphItem)
                        morph.to = win.detailRect()
                        morph.open = false
                        morph.begin()
                    }
                }
            }
            Connections { // the settings pane grows as its contents load: follow it
                target: detailPane
                function onHeightChanged() { if (morph.open) morph.to = win.detailRect() }
            }
            Connections {
                target: morph
                function onMovingChanged() {
                    if (morph.moving || !win.morphItem) return
                    win.morphItem.glass = true
                    if (!morph.open) { win.morphItem = null; win.lastKind = "" }
                }
            }
            GlassMorph { id: morph }

            // "On the Control Centre" means on either column, in the gap between them, or on the clock.
            // The columns need their own handlers: they sit above `area`, so its handler alone goes
            // quiet whenever the pointer is over one of their buttons.
            GlassHold {
                held: areaHover.hovered || dayHover.hovered || controlsHover.hovered || detailHover.hovered || GlassPanels.anchorHovered
                wanted: root.wanted
                closeDelay: 700
                untouchedDelay: 6000
                onClose: GlassPanels.close()
            }

            Item {
                id: area
                x: controls.x
                y: root.barH
                width: win.width - controls.x
                height: Math.max(controls.height, day.height, detailPane.height) + 16
                opacity: win.shown ? 1 : 0
                Behavior on opacity { GlassEase { duration: 150 } }
                focus: true
                Keys.onEscapePressed: GlassPanels.close()
                HoverHandler { id: areaHover }
            }

            // ── Day: directly under the date and time ──────────────────────
            Column {
                id: day
                HoverHandler { id: dayHover }
                x: win.width - width - 12
                y: root.barH + 8
                width: 300
                spacing: 10
                opacity: area.opacity
                scale: win.shown ? 1 : 0.94
                transformOrigin: Item.TopRight
                Behavior on scale { SpringAnimation { spring: 5.2; damping: 0.4; mass: 0.5 } }

                GlassCalendar { id: cal; width: day.width }

                GlassTodo { id: todo; width: day.width }

                GlassFocusTimer { id: timerPiece; width: day.width }
            }

            // ── Detail panel: takes the place of the controls ──────────────
            GlassControlDetails {
                id: detailPane
                visible: root.detail.length > 0 || (morph.moving && !morph.open)
                x: controls.x
                y: root.barH + 8
                width: controls.width
                glass: !morph.moving
                opacity: area.opacity * (morph.moving ? morph.contentAlpha : 1)
                kind: root.detail.length > 0 ? root.detail : win.lastKind
                dgpu: dgpu
                onBack: GlassPanels.controlDetail = ""
                HoverHandler { id: detailHover }
            }

            // ── Controls: to the left of the day ───────────────────────────
            Column {
                id: controls
                visible: root.detail.length === 0 || morph.moving
                HoverHandler { id: controlsHover }
                x: day.x - width - 12
                y: root.barH + 8
                width: 372
                spacing: 10
                opacity: area.opacity * (morph.moving ? 1 - morph.smooth(0, 0.35, morph.frac) : 1)
                scale: win.shown ? 1 : 0.94
                transformOrigin: Item.TopRight
                Behavior on scale { SpringAnimation { spring: 5.2; damping: 0.4; mass: 0.5 } }

                // Two rows of switches, then Displays across the full width. The external screen and
                // the dGPU that drives it are one thing, so they share the Displays control.
                Grid {
                    columns: 2
                    spacing: 10
                    readonly property real cw: (controls.width - spacing) / 2

                    GlassCapsule { id: cap1; width: parent.cw; glyph: GlassPanels.sf.moon; title: Translation.tr("Night Light"); subtitle: GlassControls.nightOn ? (GlassControls.automatic ? Translation.tr("On until %1").arg(GlassControls.to) : Translation.tr("On")) : (GlassControls.automatic ? Translation.tr("Off until %1").arg(GlassControls.from) : Translation.tr("Off")); on: GlassControls.nightOn; detail: true; onActivated: GlassControls.toggleNight(); onDetailRequested: GlassPanels.controlDetail = "night" }
                    GlassCapsule { id: cap2; width: parent.cw; glyph: GlassPanels.sf.cup; title: Translation.tr("Keep Awake"); subtitle: !keepAwake.toggled ? Translation.tr("Off") : GlassControls.awakeUntil > 0 ? Translation.tr("%1 min left").arg(GlassControls.awakeMinutesLeft) : Translation.tr("On"); on: keepAwake.toggled; detail: true; onActivated: keepAwake.toggled ? GlassControls.stopAwake() : GlassControls.keepAwake(GlassControls.awakeChoice); onDetailRequested: GlassPanels.controlDetail = "awake" }
                    GlassCapsule { id: cap3; width: parent.cw; glyph: micToggle.toggled ? GlassPanels.sf.mic : GlassPanels.sf.micSlash; title: Translation.tr("Microphone"); subtitle: micToggle.toggled ? Translation.tr("On") : Translation.tr("Muted"); on: micToggle.toggled; detail: true; onActivated: micToggle.mainAction(); onDetailRequested: GlassPanels.controlDetail = "mic" }
                    GlassCapsule { id: cap4; width: parent.cw; icon: Qt.resolvedUrl("../../../assets/icons/glassbar/claude-mark.svg"); title: "Claude"; subtitle: Config.options.bar.claudePill ? Translation.tr("Shown in bar") : Translation.tr("Hidden"); on: Config.options.bar.claudePill; onActivated: Config.options.bar.claudePill = !Config.options.bar.claudePill }
                }
                GlassCapsule {
                    id: cap5
                    width: controls.width
                    glyph: GlassPanels.sf.display
                    title: Translation.tr("Displays")
                    subtitle: Displays.busy ? Translation.tr("Switching…")
                            : Displays.modeName(Displays.mode) + (Displays.externalPresent ? "" : " · " + Translation.tr("no external screen connected"))
                              + (Displays.dgpuMode !== "off" ? " · " + Translation.tr("dGPU on") : "")
                    on: displayMode.toggled
                    usable: displayMode.available
                    detail: true
                    onActivated: displayMode.mainAction()
                    onDetailRequested: GlassPanels.controlDetail = "displays"
                }

                Item { // lock, restart, shut down, more; and uptime
                    width: controls.width
                    height: 48
                    Row {
                        spacing: 10
                        GlassBead {
                            id: bead1
                            glyph: GlassPanels.sf.lock
                            onActivated: { GlassPanels.close(); GlassControls.session("lock") }
                        }
                        GlassBead { // restart: asks first
                            id: bead2
                            glyph: GlassPanels.sf.reload
                            onActivated: GlassPanels.controlConfirm = (root.confirm === "restart" ? "" : "restart")
                        }
                        GlassBead { // shut down: asks first
                            id: bead3
                            glyph: GlassPanels.sf.power
                            onActivated: GlassPanels.controlConfirm = (root.confirm === "shutdown" ? "" : "shutdown")
                        }
                        GlassBead { // everything else
                            id: bead4
                            dots: true
                            onActivated: { GlassPanels.controlConfirm = ""; GlassPanels.controlDetail = "power" }
                        }
                    }
                    GlassPiece {
                        id: upPill
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: upText.implicitWidth + 28
                        height: 30
                        radius: 15
                        GlassText { id: upText; anchors.centerIn: parent; font.pixelSize: 12; text: Translation.tr("Up %1").arg(DateTime.uptime) }
                    }
                }

                GlassPiece { // "are you sure" for restart and shut down
                    id: confirmPiece
                    visible: root.confirm.length > 0
                    width: controls.width
                    height: 46
                    radius: 23
                    GlassText {
                        x: 16
                        anchors.verticalCenter: parent.verticalCenter
                        font.weight: Font.DemiBold
                        text: root.confirm === "restart" ? Translation.tr("Restart this laptop?") : Translation.tr("Shut down this laptop?")
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        MouseArea {
                            id: no
                            width: noText.implicitWidth + 24
                            height: 30
                            hoverEnabled: true
                            onClicked: GlassPanels.controlConfirm = ""
                            Rectangle { anchors.fill: parent; radius: 15; color: Qt.rgba(1, 1, 1, no.containsMouse ? 0.28 : 0.16) }
                            GlassText { id: noText; anchors.centerIn: parent; font.pixelSize: 12; text: Translation.tr("Cancel") }
                        }
                        MouseArea {
                            id: yes
                            width: yesText.implicitWidth + 24
                            height: 30
                            hoverEnabled: true
                            onClicked: { const what = root.confirm; GlassPanels.close(); GlassControls.session(what) }
                            Rectangle { anchors.fill: parent; radius: 15; color: Qt.rgba(1, 0.27, 0.23, yes.containsMouse ? 0.95 : 0.75) }
                            GlassText { id: yesText; anchors.centerIn: parent; font.pixelSize: 12; font.weight: Font.DemiBold; text: root.confirm === "restart" ? Translation.tr("Restart") : Translation.tr("Shut down") }
                        }
                    }
                }

                GlassSlider {
                    id: brightness
                    readonly property var monitor: Brightness.getMonitorForScreen(win.screen)
                    width: controls.width
                    title: Translation.tr("Display")
                    lowGlyph: GlassPanels.sf.sunMin
                    highGlyph: GlassPanels.sf.sunMax
                    value: monitor?.brightness ?? 0
                    onMoved: (v) => monitor?.setBrightness(Math.max(v, 0.02))
                    onDetailRequested: { win.morphFrom = brightness; GlassPanels.controlDetail = "displays" }
                }
                GlassSlider {
                    id: volume
                    width: controls.width
                    title: Translation.tr("Sound")
                    lowGlyph: GlassPanels.sf.speakerQuiet
                    highGlyph: GlassPanels.sf.speakerWave
                    value: Audio.sink?.audio?.volume ?? 0
                    onMoved: (v) => { if (Audio.sink?.audio) Audio.sink.audio.volume = v }
                    onDetailRequested: GlassPanels.controlDetail = "sound"
                }
            }
        }
    }
}
