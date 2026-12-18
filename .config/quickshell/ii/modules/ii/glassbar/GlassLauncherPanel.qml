pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import "motion.js" as Motion

// Spotlight-style launcher: a glass pill in the upper middle of the screen, four mode
// buttons that spring out beside it (Tab), and results in a second pane below.
Scope {
    id: root

    // The window lives on a moment after closing, so the close can play.
    GlassLoader {
        wanted: GlassLauncher.open
        keepFor: 300

        component: GlassLayer {
            id: win
            screen: Quickshell.screens.find(s => s.name === Niri.focusedMonitor?.name) ?? null
            WlrLayershell.keyboardFocus: GlassLauncher.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            anchors { top: true; bottom: true; left: true; right: true }

            readonly property real fullW: 600
            readonly property real beadD: 58
            readonly property real beadGap: 10
            readonly property real shortW: fullW - 4 * (beadD + beadGap)
            readonly property var results: GlassLauncher.results
            // Liquid: the pill opens as a drop that stretches out, the mode beads bud off its end
            // and the results pour out under it, all drawn as one surface (shaders/group.frag).
            readonly property real liquidity: 0.6
            readonly property real neckWidth: Motion.neckWidth(liquidity)
            readonly property real hiddenX: shortW - beadD // where a bead waits, inside the pill's end
            property bool grown: false // flips right after the window appears, so the pill grows from a drop
            property bool opening: true // the pill stays centred while it stretches out, then sits left as usual
            Timer { interval: 1; running: true; onTriggered: win.grown = true }
            function smooth(a, b, x) { return Motion.smooth(a, b, x) }
            property int selected: 0
            onResultsChanged: selected = Math.min(selected, Math.max(results.length - 1, 0))
            Connections {
                target: GlassLauncher
                function onQueryChanged() { win.selected = 0; if (input.text !== GlassLauncher.query) input.text = GlassLauncher.query }
                function onModeChanged() { win.selected = 0 }
                function onOpenChanged() { if (GlassLauncher.open) { input.text = ""; input.forceActiveFocus() } }
            }

            // Blur only while shown: on close it goes at once, not when the window is destroyed after the
            // fade, or niri blurs an empty patch for the length of the fade (a frosted ghost).
            BackgroundEffect.blurRegion: Region {
                Region { item: GlassLauncher.open ? pill : null; radius: 29 }
                Region { item: GlassLauncher.open && bead0.settled ? bead0 : null; radius: 29 }
                Region { item: GlassLauncher.open && bead1.settled ? bead1 : null; radius: 29 }
                Region { item: GlassLauncher.open && bead2.settled ? bead2 : null; radius: 29 }
                Region { item: GlassLauncher.open && bead3.settled ? bead3 : null; radius: 29 }
                Region { item: GlassLauncher.open && pane.visible ? pane : null; radius: 26 }
            }

            MouseArea { // click anywhere else to close
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onPressed: GlassLauncher.hide()
            }

            Item {
                id: stack
                x: (win.width - win.fullW) / 2
                y: Math.round(win.height * 0.15)
                width: win.fullW
                height: pill.height + 8 + pane.height
                opacity: GlassLauncher.open ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: GlassLauncher.open ? 120 : 220; easing.type: Easing.OutCubic } }

                MouseArea { anchors.fill: parent } // clicks inside don't close

                ShaderEffect { // the glass of the pill, the beads in motion and the results, as one liquid
                    readonly property real m: 16
                    x: -m
                    y: -m
                    width: stack.width + m * 2
                    height: stack.height + m * 2
                    fragmentShader: Qt.resolvedUrl("shaders/group.frag.qsb")
                    property vector4d tint: GlassBackdrop.glassTint(0.66)
                    property vector2d size: Qt.vector2d(width, height)
                    property vector2d origin: Qt.vector2d(x, y)
                    property real margin: m
                    property vector4d r0: Qt.vector4d(pill.x, pill.y, pill.width, pill.height)
                    property vector4d r1: Qt.vector4d(bead0.x + (win.beadD - bead0.dropD) / 2, bead0.y + (win.beadD - bead0.dropD) / 2, bead0.dropD, bead0.dropD)
                    property vector4d r2: Qt.vector4d(bead1.x + (win.beadD - bead1.dropD) / 2, bead1.y + (win.beadD - bead1.dropD) / 2, bead1.dropD, bead1.dropD)
                    property vector4d r3: Qt.vector4d(bead2.x + (win.beadD - bead2.dropD) / 2, bead2.y + (win.beadD - bead2.dropD) / 2, bead2.dropD, bead2.dropD)
                    property vector4d r4: Qt.vector4d(bead3.x + (win.beadD - bead3.dropD) / 2, bead3.y + (win.beadD - bead3.dropD) / 2, bead3.dropD, bead3.dropD)
                    property vector4d r5: Qt.vector4d(pane.x, pane.y, pane.width, pane.height)
                    property vector4d r6: Qt.vector4d(0, 0, 0, 0)
                    property vector4d r7: Qt.vector4d(0, 0, 0, 0)
                    property vector4d ra0: Qt.vector4d(29, 29, 29, 29)
                    property vector4d ra1: Qt.vector4d(29, 26, 0, 0)
                    property vector4d kk0: Qt.vector4d(0, bead0.pull, bead1.pull, bead2.pull)
                    property vector4d kk1: Qt.vector4d(bead3.pull, pane.pull, 0, 0)
                    property vector4d al0: Qt.vector4d(1, bead0.liquid, bead1.liquid, bead2.liquid)
                    property vector4d al1: Qt.vector4d(bead3.liquid, pane.visible && pane.height > 0.5 ? 1 : 0, 0, 0)
                }

                // ── Search pill ────────────────────────────────────────────
                GlassPiece {
                    id: pill
                    // opens as a drop in the middle that stretches out into the pill
                    width: !GlassLauncher.open || !win.grown ? win.beadD : (GlassLauncher.rail ? win.shortW : win.fullW)
                    x: win.opening ? (win.fullW - width) / 2 : 0
                    onWidthChanged: if (win.grown && width >= restW - 0.5) win.opening = false
                    height: 58
                    radius: 29
                    tintStrength: 0.66
                    glass: false
                    clip: true
                    readonly property real restW: GlassLauncher.rail ? win.shortW : win.fullW
                    opacity: win.opening || !GlassLauncher.open ? win.smooth(0.55, 0.95, (width - win.beadD) / Math.max(win.fullW - win.beadD, 1)) : 1
                    Behavior on width { SpringAnimation { spring: 5.2; damping: 0.36; mass: 0.5 } }

                    Image {
                        id: lead
                        x: 20
                        anchors.verticalCenter: parent.verticalCenter
                        width: 20
                        height: 20
                        sourceSize: Qt.size(48, 48)
                        source: Qt.resolvedUrl(`../../../assets/icons/glassbar/${GlassLauncher.mode.length > 0 ? GlassLauncher.mode : "search"}.svg`)
                    }
                    TextInput {
                        id: input
                        anchors.left: lead.right
                        anchors.leftMargin: 12
                        anchors.right: hint.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        clip: true
                        focus: true
                        color: "white"
                        selectionColor: Qt.rgba(1, 1, 1, 0.3)
                        font.family: "Outfit"
                        font.pixelSize: 20
                        font.letterSpacing: 0.3
                        onTextChanged: GlassLauncher.query = text
                        Component.onCompleted: forceActiveFocus()

                        Keys.onPressed: (event) => {
                            const ctrl = event.modifiers & Qt.ControlModifier, alt = event.modifiers & Qt.AltModifier
                            if (event.key === Qt.Key_Escape) GlassLauncher.hide()
                            else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                                if (GlassLauncher.rail) { GlassLauncher.rail = false; GlassLauncher.mode = "" }
                                else GlassLauncher.rail = true
                            }
                            else if (ctrl && event.key >= Qt.Key_1 && event.key <= Qt.Key_4) GlassLauncher.setMode(GlassLauncher.modes[event.key - Qt.Key_1])
                            else if (alt && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) GlassLauncher.activate(win.results[event.key - Qt.Key_1])
                            else if (event.key === Qt.Key_Down) win.selected = Math.min(win.selected + 1, win.results.length - 1)
                            else if (event.key === Qt.Key_Up) win.selected = Math.max(win.selected - 1, 0)
                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) GlassLauncher.activate(win.results[win.selected])
                            else if (event.key === Qt.Key_Delete && (event.modifiers & Qt.ShiftModifier)) GlassLauncher.remove(win.results[win.selected])
                            else return
                            event.accepted = true
                        }
                    }
                    GlassText {
                        visible: input.text.length === 0
                        anchors.left: input.left
                        anchors.verticalCenter: parent.verticalCenter
                        color: Qt.rgba(1, 1, 1, 0.55)
                        font.family: "Outfit"
                        font.pixelSize: 20
                        font.weight: Font.Normal
                        text: GlassLauncher.mode.length > 0 ? Translation.tr(GlassLauncher.modeNames[GlassLauncher.mode]) : Translation.tr("Search")
                    }
                    Row {
                        id: hint
                        anchors.right: parent.right
                        anchors.rightMargin: 18
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5
                        Rectangle {
                            width: tabText.implicitWidth + 14
                            height: 20
                            radius: 7
                            color: Qt.rgba(1, 1, 1, 0.14)
                            GlassText { id: tabText; anchors.centerIn: parent; font.family: "Outfit"; font.pixelSize: 11; text: "Tab" }
                        }
                        GlassText {
                            visible: !GlassLauncher.rail
                            anchors.verticalCenter: parent.verticalCenter
                            color: Qt.rgba(1, 1, 1, 0.55)
                            font.family: "Outfit"
                            font.pixelSize: 12
                            font.weight: Font.Normal
                            text: Translation.tr("modes")
                        }
                    }
                }

                // ── Mode buttons ───────────────────────────────────────────
                component ModeBead: GlassPiece {
                    id: bead
                    property int index: 0
                    readonly property string modeName: GlassLauncher.modes[index]
                    readonly property bool on: GlassLauncher.mode === modeName
                    // Buds off the end of the pill as a drop and flies out; pulls back in when the rail closes.
                    readonly property real spot: win.shortW + win.beadGap + index * (win.beadD + win.beadGap)
                    x: GlassLauncher.rail ? spot : win.hiddenX
                    width: win.beadD
                    height: win.beadD
                    radius: win.beadD / 2
                    tintStrength: on ? 1 : (area.containsMouse ? 0.5 : 0.66)
                    fill: on ? "white" : GlassBackdrop.tint
                    visible: GlassLauncher.rail || fly.running
                    readonly property real progress: (x - win.hiddenX) / (spot - win.hiddenX)
                    // the size of its liquid: a small drop well inside the pill while tucked in, so joining
                    // it to the pill doesn't puff the pill's edges out
                    readonly property real dropD: win.beadD * (0.45 + 0.55 * win.smooth(0, 0.7, progress))
                    opacity: win.smooth(0.45, 0.95, progress)
                    // its own glass at rest (white when it is the mode); the liquid draws it while it flies
                    readonly property bool settled: GlassLauncher.rail && !fly.running
                    glass: settled
                    readonly property real liquid: visible && !settled ? 1 : 0
                    readonly property real pull: fly.running ? win.neckWidth * (1 - win.smooth(0.55, 1.0, progress)) : 0
                    // later buttons are heavier, so they trail the first one out
                    Behavior on x { SpringAnimation { id: fly; spring: 5.2; damping: 0.34; mass: 0.45 + bead.index * 0.22 } }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: { GlassLauncher.setMode(bead.modeName); input.forceActiveFocus() }
                    }
                    Image {
                        anchors.centerIn: parent
                        width: 20
                        height: 20
                        sourceSize: Qt.size(48, 48)
                        source: Qt.resolvedUrl(`../../../assets/icons/glassbar/${bead.modeName}${bead.on ? "-blue" : ""}.svg`)
                    }
                }
                ModeBead { id: bead0; index: 0 }
                ModeBead { id: bead1; index: 1 }
                ModeBead { id: bead2; index: 2 }
                ModeBead { id: bead3; index: 3 }

                // ── Results ────────────────────────────────────────────────
                GlassPiece {
                    id: pane
                    readonly property bool clipboardMode: GlassLauncher.mode === "clipboard"
                    readonly property string emptyText: GlassLauncher.mode === "files"
                        ? (GlassLauncher.query.trim().length < 2 ? Translation.tr("Type at least two letters to search your home folder") : Translation.tr("No files found"))
                        : GlassLauncher.mode === "clipboard" ? Translation.tr("Clipboard history is empty")
                        : GlassLauncher.mode.length > 0 || GlassLauncher.query.trim().length > 0 ? Translation.tr("No results") : ""
                    y: pill.height + 8
                    width: win.fullW
                    visible: win.results.length > 0 || emptyText.length > 0
                    // pours out of the pill: joined to it while it grows
                    readonly property real wantH: !visible ? 0 : 16 + (win.results.length > 0 ? Math.min(win.results.length, 7) * 52 - 2 : 40) + (clipboardMode && win.results.length > 0 ? 34 : 0)
                    height: wantH
                    radius: 26
                    tintStrength: 0.66
                    glass: false
                    clip: true // the rows show only where the glass has reached
                    opacity: wantH > 0 ? win.smooth(0.35, 0.9, height / wantH) : 1 // its glass is drawn by the liquid, so this fades only the rows
                    readonly property real pull: grow.running && wantH > 0 ? win.neckWidth * (1 - win.smooth(0.6, 1.0, height / wantH)) : 0
                    Behavior on height { SpringAnimation { id: grow; spring: 5; damping: 0.5; mass: 0.6; epsilon: 0.25 } }

                    GlassText {
                        visible: win.results.length === 0
                        x: 20
                        y: 8
                        height: 40
                        verticalAlignment: Text.AlignVCenter
                        color: Qt.rgba(1, 1, 1, 0.65)
                        font.family: "Outfit"
                        font.weight: Font.Normal
                        text: pane.emptyText
                    }

                    ListView {
                        id: view
                        x: 8
                        y: 8
                        width: parent.width - 16
                        height: Math.min(win.results.length, 7) * 52 - 2
                        clip: true
                        spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        model: ScriptModel { values: win.results; objectProp: "key" }
                        currentIndex: win.selected
                        highlightMoveDuration: 0

                        delegate: MouseArea {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool sel: index === win.selected
                            width: view.width
                            height: 50
                            hoverEnabled: true
                            onPositionChanged: win.selected = index
                            onClicked: GlassLauncher.activate(modelData)

                            Rectangle {
                                anchors.fill: parent
                                radius: 18 // the pane's 26 less the 8 the list sits in: concentric
                                color: Qt.rgba(1, 1, 1, row.sel ? 0.14 : 0)
                            }
                            Item { // icon
                                id: pic
                                x: 7 // as far in as from the top and bottom ((50 - 36) / 2)
                                anchors.verticalCenter: parent.verticalCenter
                                width: 36
                                height: 36
                                IconImage {
                                    visible: row.modelData.iconKind === "app" || row.modelData.iconKind === "theme"
                                    anchors.fill: parent
                                    source: visible ? (row.modelData.iconKind === "app" ? row.appIcon : Quickshell.iconPath(row.modelData.icon, "text-x-generic")) : ""
                                }
                                Rectangle {
                                    visible: !(row.modelData.iconKind === "app" || row.modelData.iconKind === "theme")
                                    anchors.fill: parent
                                    radius: 11 // the row's 18 less the 7 it sits in
                                    color: row.modelData.iconKind === "swatch" ? row.modelData.icon : Qt.rgba(1, 1, 1, 0.12)
                                    clip: true
                                    Text {
                                        visible: row.modelData.iconKind === "glyph"
                                        anchors.centerIn: parent
                                        text: row.modelData.iconKind === "glyph" ? String.fromCodePoint(row.modelData.glyph) : ""
                                        color: "white"
                                        font.family: GlassPanels.symbols
                                        font.pixelSize: 15
                                    }
                                    Image {
                                        visible: row.modelData.iconKind === "drawn"
                                        anchors.centerIn: parent
                                        width: 17
                                        height: 17
                                        sourceSize: Qt.size(40, 40)
                                        source: row.modelData.iconKind === "drawn" ? Qt.resolvedUrl(`../../../assets/icons/glassbar/${row.modelData.icon}.svg`) : ""
                                    }
                                    Image {
                                        visible: row.modelData.iconKind === "thumb"
                                        anchors.centerIn: parent
                                        width: 17
                                        height: 17
                                        sourceSize: Qt.size(40, 40)
                                        source: Qt.resolvedUrl("../../../assets/icons/glassbar/image.svg")
                                    }
                                }
                                ClippingRectangle { // picture from the clipboard
                                    visible: row.modelData.iconKind === "thumb" && thumb.status === Image.Ready
                                    anchors.fill: parent
                                    radius: 11 // the row's 18 less the 7 it sits in
                                    color: "transparent"
                                    Image {
                                        id: thumb
                                        anchors.fill: parent
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: false
                                        sourceSize: Qt.size(96, 96)
                                        source: row.modelData.iconKind === "thumb" ? `file://${row.modelData.icon}?${GlassLauncher.thumbRev}` : ""
                                    }
                                }
                            }
                            // apps use the macOS-style set, except file managers
                            readonly property string appIcon: {
                                if (modelData.iconKind !== "app") return ""
                                const name = AppSearch.guessIcon(modelData.icon || modelData.title)
                                if (name.startsWith("/")) return "file://" + name
                                const fm = /dolphin|nautilus|thunar|nemo|pcmanfm|file-?manager/i.test(name + " " + modelData.title)
                                const mac = `/usr/share/icons/WhiteSur-dark/apps/scalable/${name}.svg`
                                return (!fm && GlassLauncher.macIcons[name]) ? "file://" + mac : Quickshell.iconPath(name, "application-x-executable")
                            }
                            Column {
                                anchors.left: pic.right
                                anchors.leftMargin: 12
                                anchors.right: tail.left
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                GlassText { width: parent.width; font.family: "Outfit"; font.pixelSize: 14; text: row.modelData.title }
                                GlassText {
                                    visible: text.length > 0
                                    width: parent.width
                                    color: (row.modelData.kind === "action" && GlassLauncher.armed === row.modelData.data.key) ? "#ff7a70" : Qt.rgba(1, 1, 1, 0.66)
                                    font.family: "Outfit"
                                    font.pixelSize: 12
                                    font.weight: Font.Normal
                                    text: row.modelData.subtitle
                                }
                            }
                            Rectangle {
                                id: tail
                                visible: row.sel || row.index < 9
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(keyText.implicitWidth + 12, 22)
                                height: 20
                                radius: 7
                                color: Qt.rgba(1, 1, 1, row.sel ? 0.2 : 0.1)
                                GlassText {
                                    id: keyText
                                    anchors.centerIn: parent
                                    font.family: "Outfit"
                                    font.pixelSize: 11
                                    color: Qt.rgba(1, 1, 1, row.sel ? 1 : 0.7)
                                    text: row.sel ? "Enter" : "Alt " + (row.index + 1)
                                }
                            }
                        }
                    }

                    Item { // clipboard footer
                        visible: pane.clipboardMode && win.results.length > 0
                        x: 20
                        y: view.y + view.height + 6
                        width: parent.width - 40
                        height: 26
                        Rectangle { width: parent.width; height: 1; color: Qt.rgba(1, 1, 1, 0.12) }
                        GlassText {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: 3
                            color: Qt.rgba(1, 1, 1, 0.6)
                            font.family: "Outfit"
                            font.pixelSize: 12
                            font.weight: Font.Normal
                            text: Translation.tr("Enter copies it back · Shift+Delete removes it")
                        }
                        MouseArea {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: 3
                            width: clearText.implicitWidth + 18
                            height: 22
                            hoverEnabled: true
                            onClicked: GlassLauncher.clearClipboard()
                            Rectangle { anchors.fill: parent; radius: 11; color: Qt.rgba(1, 1, 1, parent.containsMouse ? 0.26 : 0.12) }
                            GlassText { id: clearText; anchors.centerIn: parent; font.family: "Outfit"; font.pixelSize: 11; text: Translation.tr("Clear history") }
                        }
                    }
                }
            }
        }
    }
}
