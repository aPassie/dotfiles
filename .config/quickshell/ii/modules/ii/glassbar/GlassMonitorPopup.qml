pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.ii.bar

// Memory, swap and processor: percentage, a level bar, and used / free / total.
// Rest the pointer on Memory or Processor: a glass pill outside the pop-up counts down three
// seconds ("Stay for 3 more seconds", or click it), then turns into a panel with the top 10 apps
// (and, for the processor, every thread). Figures come from scripts/glassbar/topapps.py, which runs
// only while the pill or the panel is showing.
StyledPopup {
    id: root
    peekName: "monitor"

    function gb(kb) { return (kb / (1024 * 1024)).toFixed(1) + " GB" }
    function size(mb) { return mb >= 1000 ? (mb / 1024).toFixed(1) + " GB" : Math.round(mb) + " MB" }

    // ── "stay" → top apps ─────────────────────────────────────────────────
    property string dwell: ""      // card being waited on: "mem" or "cpu"
    property string shown: ""      // card whose panel is open
    property real anchorY: 0       // centre of that card, in pop-up coordinates
    // Which card the pointer is on, worked out from StyledPopup's `pointer` (see there: items in a
    // pop-up never get hover themselves). The rectangle is the card's highlight (8 px around it).
    property Item memCard: null
    property Item cpuCard: null
    function over(card) {
        if (!popupHovered || !card || !card.visible || !card.parent || !card.parent.parent) return false
        const p = card.mapToItem(card.parent.parent, -8, -8)
        return pointer.x >= p.x && pointer.x <= p.x + card.width + 16 && pointer.y >= p.y && pointer.y <= p.y + card.height + 16
    }
    readonly property bool memHovered: over(memCard)
    readonly property bool cpuHovered: over(cpuCard)
    onMemHoveredChanged: if (memHovered) begin("mem", memCard); else settle.restart()
    onCpuHoveredChanged: if (cpuHovered) begin("cpu", cpuCard); else settle.restart()
    property Connections sideWatch: Connections {
        target: root
        function onSideHoveredChanged() { if (!root.sideHovered) root.settle.restart() }
        function onSideTapped() { if (root.dwell.length > 0) root.openPanel() } // "or click" on the pill
        function onPopupTapped() { // clicking the card itself opens it at once, too
            const k = root.memHovered ? "mem" : root.cpuHovered ? "cpu" : ""
            if (k.length === 0 || root.shown === k) return
            root.countdown.stop()
            if (root.dwell !== k) root.begin(k, k === "mem" ? root.memCard : root.cpuCard)
            root.openPanel()
        }
    }
    property real progress: 0      // 0 → 1 over the three seconds
    property var stats: ({ mem: [], cpu: [], cores: [], ghz: 0 })

    function begin(kind, card) {
        if (shown === kind || dwell === kind) return
        shown = ""
        anchorY = card.mapToItem(card.parent.parent, 0, 0).y + card.height / 2 // in the pop-up's box (col sits in its padding)
        dwell = kind
        countdown.restart()
    }
    function openPanel() {
        if (dwell.length === 0) return
        countdown.stop()
        shown = dwell
        dwell = ""
    }
    function settleNow() { // the pointer left a card or the pill: let go unless it went to the other
        const kept = (dwell === "mem" && memHovered) || (dwell === "cpu" && cpuHovered) || sideHovered
        if (dwell.length > 0 && !kept) { countdown.stop(); dwell = "" }
    }
    property NumberAnimation countdown: NumberAnimation {
        target: root; property: "progress"; from: 0; to: 1; duration: 3000
        onFinished: if (root.progress >= 1) root.openPanel()
    }
    property Timer settle: Timer { interval: 400; onTriggered: root.settleNow() } // time to get from the card to the pill
    onActiveChanged: if (!active) { countdown.stop(); dwell = ""; shown = "" }

    property Process feed: Process {
        running: root.active && (root.dwell.length > 0 || root.shown.length > 0)
        command: ["python3", "-I", Quickshell.shellPath("scripts/glassbar/topapps.py")]
        stdout: SplitParser {
            onRead: (line) => { try { root.stats = JSON.parse(line) } catch (e) {} }
        }
    }

    // A card that can be rested on: soft highlight (concentric: 4 px in from the pop-up's 24 px corner)
    // (an inline component can't see this file's ids, so it is handed `owner`)
    component Card: Item {
        id: card
        required property var owner
        property string kind: ""
        default property alias content: inner.data
        height: inner.implicitHeight
        Rectangle {
            x: -8; y: -8
            width: parent.width + 16
            height: parent.height + 16
            radius: 20
            color: Qt.rgba(1, 1, 1, (card.owner.dwell === card.kind || card.owner.shown === card.kind) && card.kind.length > 0 ? 0.07 : 0)
            Behavior on color { ColorAnimation { duration: 150 } }
        }
        Column { id: inner; width: parent.width; spacing: 5 }
        Component.onCompleted: {
            if (kind === "mem") owner.memCard = card
            if (kind === "cpu") owner.cpuCard = card
        }
    }

    Column {
        id: col
        anchors.centerIn: parent
        width: 260
        spacing: 12

        Repeater {
            model: [
                { kind: "mem", title: Translation.tr("Memory"), show: true, frac: ResourceUsage.memoryUsedPercentage,
                  used: ResourceUsage.memoryUsed, free: ResourceUsage.memoryFree, total: ResourceUsage.memoryTotal },
                { kind: "", title: Translation.tr("Swap"), show: ResourceUsage.swapTotal > 0, frac: ResourceUsage.swapUsedPercentage,
                  used: ResourceUsage.swapUsed, free: ResourceUsage.swapFree, total: ResourceUsage.swapTotal }
            ]
            Card {
                id: block
                required property var modelData
                owner: root
                width: col.width
                kind: modelData.kind
                visible: modelData.show
                Item {
                    width: parent.width
                    height: 20
                    GlassText { anchors.verticalCenter: parent.verticalCenter; font.weight: Font.DemiBold; text: block.modelData.title }
                    GlassText { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 15; font.weight: Font.DemiBold; text: Math.round(block.modelData.frac * 100) + "%" }
                }
                GlassMeter { value: block.modelData.frac; fill: block.modelData.frac > 0.9 ? "#ff453a" : "white" }
                Row {
                    width: parent.width
                    Repeater {
                        model: [
                            { k: Translation.tr("Used"), v: block.modelData.used },
                            { k: Translation.tr("Free"), v: block.modelData.free },
                            { k: Translation.tr("Total"), v: block.modelData.total }
                        ]
                        Column {
                            id: cell
                            required property var modelData
                            width: block.width / 3
                            GlassText { color: Qt.rgba(1, 1, 1, 0.6); font.pixelSize: 11; font.weight: Font.Normal; text: cell.modelData.k }
                            GlassText { font.pixelSize: 12; text: root.gb(cell.modelData.v) }
                        }
                    }
                }
            }
        }

        Card {
            owner: root
            width: col.width
            kind: "cpu"
            Item {
                width: parent.width
                height: 20
                GlassText { anchors.verticalCenter: parent.verticalCenter; font.weight: Font.DemiBold; text: Translation.tr("Processor") }
                GlassText { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 15; font.weight: Font.DemiBold; text: Math.round(ResourceUsage.cpuUsage * 100) + "%" }
            }
            GlassMeter { value: ResourceUsage.cpuUsage; fill: ResourceUsage.cpuUsage > 0.9 ? "#ff453a" : "white" }
            GlassText { color: Qt.rgba(1, 1, 1, 0.6); font.pixelSize: 11; font.weight: Font.Normal; text: Translation.tr("Load across all cores") }
        }
    }

    // ── beside the pop-up: the pill, then the panel ───────────────────────
    sideItem: Item {
        id: side
        width: implicitWidth
        height: implicitHeight
        implicitWidth: 312
        implicitHeight: Math.max(pill.visible ? pill.y + pill.height : 0, panel.visible ? panel.y + panel.height : 0)
        readonly property Item hitItem: root.shown.length > 0 ? panel : (root.dwell.length > 0 ? pill : null)
        readonly property real hitRadius: root.shown.length > 0 ? 24 : 18

        GlassPiece {
            id: pill
            readonly property int secsLeft: Math.max(1, Math.ceil(3 - root.progress * 3))
            visible: opacity > 0.01
            opacity: root.dwell.length > 0 ? 1 : 0
            x: root.dwell.length > 0 ? 0 : -8
            Behavior on opacity { NumberAnimation { duration: 160 } }
            Behavior on x { GlassEase { duration: 220 } }
            y: Math.max(0, root.anchorY - height / 2)
            width: pillRow.implicitWidth + 20
            height: 36
            radius: 18
            tintStrength: 0.7
            Row {
                id: pillRow
                x: 6
                anchors.verticalCenter: parent.verticalCenter
                spacing: 9
                Item { // the three seconds, as a ring that fills, with the count inside
                    width: 24
                    height: 24
                    anchors.verticalCenter: parent.verticalCenter
                    Canvas {
                        id: ring
                        anchors.fill: parent
                        property real p: root.progress
                        onPChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.reset()
                            ctx.lineWidth = 2.6
                            ctx.lineCap = "round"
                            ctx.strokeStyle = "rgba(255,255,255,0.2)"
                            ctx.beginPath(); ctx.arc(12, 12, 9.5, 0, 2 * Math.PI); ctx.stroke()
                            ctx.strokeStyle = "#ffffff"
                            ctx.beginPath(); ctx.arc(12, 12, 9.5, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * Math.max(p, 0.001)); ctx.stroke()
                        }
                    }
                    GlassText { anchors.centerIn: parent; font.pixelSize: 11; font.weight: Font.Bold; text: pill.secsLeft }
                }
                GlassText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: pill.secsLeft === 1 ? Translation.tr("Stay for 1 more second") : Translation.tr("Stay for %1 more seconds").arg(pill.secsLeft)
                }
                GlassText {
                    anchors.verticalCenter: parent.verticalCenter
                    color: Qt.rgba(1, 1, 1, 0.5)
                    font.pixelSize: 12
                    font.weight: Font.Normal
                    text: Translation.tr("or click")
                }
            }
        }

        GlassPiece {
            id: panel
            readonly property bool cpu: root.shown === "cpu"
            readonly property var list: (cpu ? root.stats.cpu : root.stats.mem) ?? []
            readonly property real peak: list.length > 0 ? Math.max(list[0][1], 0.001) : 1
            visible: opacity > 0.01
            opacity: root.shown.length > 0 ? 1 : 0
            scale: root.shown.length > 0 ? 1 : 0.97
            transformOrigin: Item.Left
            Behavior on opacity { NumberAnimation { duration: 200 } }
            Behavior on scale { GlassEase { duration: 260 } }
            y: Math.max(0, root.anchorY - height / 2)
            width: 312
            height: body.implicitHeight + 24
            radius: 24
            tintStrength: 0.7

            Column {
                id: body
                x: 12
                y: 12
                width: parent.width - 24

                Item { // title
                    width: parent.width
                    height: 24
                    GlassText { x: 8; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 14; font.weight: Font.DemiBold
                        text: panel.cpu ? Translation.tr("Cores") : Translation.tr("Top apps by memory") }
                    GlassText { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                        color: Qt.rgba(1, 1, 1, 0.5); font.pixelSize: 12; font.weight: Font.Normal
                        text: panel.cpu ? Translation.tr("%1 cores, %2 threads").arg(Math.ceil(root.stats.cores.length / 2)).arg(root.stats.cores.length)
                                        : Translation.tr("of %1 used").arg(root.gb(ResourceUsage.memoryUsed)) }
                }

                Item { // every thread, two to a core
                    visible: panel.cpu
                    width: parent.width
                    height: visible ? 74 : 0
                    Row {
                        x: 8
                        y: 6
                        width: parent.width - 16
                        Repeater {
                            model: Math.ceil(root.stats.cores.length / 2)
                            Column {
                                id: core
                                required property int index
                                readonly property var pair: root.stats.cores.slice(index * 2, index * 2 + 2)
                                width: (parent.width) / Math.max(Math.ceil(root.stats.cores.length / 2), 1)
                                spacing: 4
                                Row {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: 3
                                    Repeater {
                                        model: core.pair
                                        Rectangle {
                                            id: thread
                                            required property var modelData
                                            width: 9
                                            height: 46
                                            radius: 4.5
                                            color: Qt.rgba(1, 1, 1, 0.16)
                                            clip: true
                                            Rectangle {
                                                anchors.bottom: parent.bottom
                                                width: parent.width
                                                height: Math.max(parent.height * thread.modelData / 100, 4)
                                                radius: 4.5
                                                color: thread.modelData > 85 ? "#ff7a70" : "white"
                                                Behavior on height { GlassEase { duration: 500 } }
                                            }
                                        }
                                    }
                                }
                                GlassText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    color: Qt.rgba(1, 1, 1, 0.5); font.pixelSize: 10; font.weight: Font.Normal
                                    text: Math.round(core.pair.reduce((s, v) => s + v, 0) / Math.max(core.pair.length, 1)) + "%"
                                }
                            }
                        }
                    }
                }
                Item { // clock and busiest core
                    visible: panel.cpu && root.stats.cores.length > 0
                    width: parent.width
                    height: visible ? 24 : 0
                    GlassText {
                        x: 8; anchors.verticalCenter: parent.verticalCenter
                        color: Qt.rgba(1, 1, 1, 0.6); font.pixelSize: 12; font.weight: Font.Normal
                        text: {
                            const c = root.stats.cores, i = c.indexOf(Math.max(...c))
                            return Translation.tr("Clock %1 GHz · busiest core %2 at %3%").arg(root.stats.ghz).arg(Math.floor(i / 2) + 1).arg(c[i])
                        }
                    }
                }
                GlassCaption { visible: panel.cpu; text: Translation.tr("Top apps by CPU") }

                GlassText { // the first CPU reading needs two samples
                    visible: panel.list.length === 0
                    x: 8
                    height: 30
                    verticalAlignment: Text.AlignVCenter
                    color: Qt.rgba(1, 1, 1, 0.6); font.weight: Font.Normal
                    text: Translation.tr("Measuring…")
                }
                Repeater {
                    model: panel.list
                    Item {
                        id: app
                        required property var modelData
                        width: body.width
                        height: 34
                        GlassText {
                            x: 8
                            y: 5
                            width: parent.width - 16 - val.implicitWidth - 8
                            text: app.modelData[0] + (!panel.cpu && app.modelData[2] > 1 ? "  " : "")
                            GlassText {
                                visible: !panel.cpu && app.modelData[2] > 1
                                x: parent.contentWidth
                                anchors.baseline: parent.baseline
                                color: Qt.rgba(1, 1, 1, 0.45); font.pixelSize: 11; font.weight: Font.Normal
                                text: Translation.tr("%1 processes").arg(app.modelData[2])
                            }
                        }
                        GlassText {
                            id: val
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            y: 5
                            font.pixelSize: 12
                            text: panel.cpu ? app.modelData[1].toFixed(1) + "%" : root.size(app.modelData[1])
                        }
                        Rectangle { // share of the biggest one
                            x: 8
                            y: 25
                            width: parent.width - 16
                            height: 3
                            radius: 1.5
                            color: Qt.rgba(1, 1, 1, 0.16)
                            Rectangle {
                                width: parent.width * Math.min(app.modelData[1] / panel.peak, 1)
                                height: parent.height
                                radius: 1.5
                                color: "white"
                                Behavior on width { GlassEase { duration: 400 } }
                            }
                        }
                    }
                }
                GlassText {
                    x: 8
                    width: parent.width - 16
                    topPadding: 8
                    wrapMode: Text.WordWrap
                    color: Qt.rgba(1, 1, 1, 0.45); font.pixelSize: 11; font.weight: Font.Normal
                    text: panel.cpu ? Translation.tr("% of one thread, like top (200% = two threads busy) · every 2 s")
                                    : Translation.tr("Grouped by app (all its processes together) · every 2 s")
                }
            }
        }
    }
}
