pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.ii.bar

// Weather: the glass takes on the sky of the current weather (Weather.palette), a large thin
// temperature with the condition in words, an arc showing where the sun is between sunrise and
// sunset (the moon between sunset and sunrise at night), then six readings.
StyledPopup {
    id: root
    peekName: "weather"
    // the palette's hex with alpha in front (#AARRGGBB): 0xc7 = 78 % at the top, 0x75 = 46 % lower down
    sky: ({ top: "#c7" + Weather.palette.sky.slice(1), mid: "#75" + Weather.palette.haze.slice(1) })

    readonly property string face: "Outfit"
    function minutes(hhmm) { const m = (hhmm ?? "").match(/^(\d+):(\d+)/); return m ? +m[1] * 60 + +m[2] : -1 }
    property real now: 0
    function tick() { const d = new Date(); now = d.getHours() * 60 + d.getMinutes() }
    property Timer clock: Timer { interval: 60 * 1000; repeat: true; running: root.active; triggeredOnStart: true; onTriggered: root.tick() }

    readonly property real riseMin: minutes(Weather.data.sunrise)
    readonly property real setMin: minutes(Weather.data.sunset)
    readonly property bool known: riseMin >= 0 && setMin > riseMin
    readonly property bool night: known && (now < riseMin || now >= setMin)
    // how far the sun (or the moon) is across its arc
    readonly property real frac: !known ? 0
        : !night ? (now - riseMin) / (setMin - riseMin)
        : ((now - setMin + 1440) % 1440) / (1440 - setMin + riseMin)

    Item {
    anchors.centerIn: parent
    implicitWidth: col.width
    implicitHeight: col.implicitHeight

    Rectangle { // for 3 s after a right-click: green tick = attached to this Wi-Fi, red cross = detached
        // centred 24 px in from the card's top and right edges: concentric with its 24 px corner
        x: parent.width + 12 - 24 - width / 2
        y: 24 - 12 - height / 2
        z: 1
        width: 18
        height: 18
        radius: 9
        color: Weather.badge === "detached" ? "#ff453a" : "#34c759"
        opacity: Weather.badgeOn ? 1 : 0
        scale: Weather.badgeOn ? 1 : 0.6
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
        Text {
            anchors.centerIn: parent
            text: String.fromCodePoint(Weather.badge === "detached" ? GlassPanels.sf.xmark : GlassPanels.sf.check)
            color: "white"
            font.family: GlassPanels.symbols
            font.pixelSize: 9
        }
    }

    Column {
        id: col
        width: 272
        spacing: 0

        Text {
            x: 2
            text: Weather.data.city || Translation.tr("Weather")
            color: Qt.rgba(1, 1, 1, 0.75)
            font.family: root.face
            font.pixelSize: 13
        }
        Row { // the temperature, large and thin, with the condition beside it
            x: 2
            spacing: 10
            Row {
                Text {
                    text: String(parseInt(Weather.data.temp) || "--")
                    color: "white"
                    font.family: root.face
                    font.pixelSize: 68
                    font.variableAxes: { "wght": 200 } // Outfit is one variable font: font.weight doesn't reach its light end
                    font.letterSpacing: -2
                    font.features: { "tnum": 1 }
                }
                Text {
                    y: 8
                    text: "°"
                    color: "white"
                    font.family: root.face
                    font.pixelSize: 30
                    font.variableAxes: { "wght": 300 }
                }
            }
            Column {
                topPadding: 14
                Text { text: Weather.data.what || ""; color: "white"; font.family: root.face; font.pixelSize: 16; font.variableAxes: { "wght": 500 } }
                Text {
                    text: Translation.tr("Feels like %1").arg(String(Weather.data.tempFeelsLike).replace(/°[CF]$/, "°"))
                    color: Qt.rgba(1, 1, 1, 0.75)
                    font.family: root.face
                    font.pixelSize: 13
                }
            }
        }

        Item { // the sun's (or moon's) arc, sunrise to sunset; at night sunset to sunrise
            visible: root.known
            width: col.width
            height: visible ? 98 : 0
            Canvas {
                id: arc
                x: 2
                y: 8
                width: parent.width - 4
                height: 50
                property real f: Math.min(Math.max(root.frac, 0), 1)
                property color accent: Weather.accent
                onFChanged: requestPaint()
                onAccentChanged: requestPaint()
                onWidthChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    const W = width, H = height, cx = W / 2, y0 = H - 1, rx = W / 2 - 6, ry = H - 10
                    const at = (t) => { const a = Math.PI * (1 - t); return [cx + rx * Math.cos(a), y0 - ry * Math.sin(a)] }
                    const a0 = Math.PI, a1 = Math.PI * (1 - f)
                    ctx.strokeStyle = "rgba(255,255,255,0.18)"; ctx.lineWidth = 1
                    ctx.beginPath(); ctx.moveTo(0, y0); ctx.lineTo(W, y0); ctx.stroke()   // horizon
                    ctx.save(); ctx.translate(cx, y0); ctx.scale(1, ry / rx)              // the arc is a half-ellipse
                    ctx.strokeStyle = "rgba(255,255,255,0.26)"; ctx.lineWidth = 1.5; ctx.setLineDash([1.5, 3])
                    ctx.beginPath(); ctx.arc(0, 0, rx, -a0, 0, false); ctx.stroke()       // the whole track, dotted
                    ctx.setLineDash([]); ctx.strokeStyle = String(accent); ctx.lineWidth = 2; ctx.lineCap = "round"
                    if (f > 0.002) { ctx.beginPath(); ctx.arc(0, 0, rx, -a0, -a1, false); ctx.stroke() } // the part behind it
                    ctx.restore()
                    const p = at(f)
                    ctx.fillStyle = String(accent)
                    ctx.globalAlpha = 0.24; ctx.beginPath(); ctx.arc(p[0], p[1], 9, 0, 2 * Math.PI); ctx.fill()
                    ctx.globalAlpha = 1; ctx.beginPath(); ctx.arc(p[0], p[1], 4.5, 0, 2 * Math.PI); ctx.fill()
                }
            }
            Repeater { // the two ends, under the horizon
                model: root.night
                    ? [[Translation.tr("Sunset"), Weather.data.sunset], [Translation.tr("Sunrise"), Weather.data.sunrise]]
                    : [[Translation.tr("Sunrise"), Weather.data.sunrise], [Translation.tr("Sunset"), Weather.data.sunset]]
                Column {
                    id: end
                    required property var modelData
                    required property int index
                    x: index === 0 ? 2 : col.width - 2 - width
                    y: 62
                    Text { x: end.index === 1 ? end.width - implicitWidth : 0; text: end.modelData[0]; color: Qt.rgba(1, 1, 1, 0.55); font.family: root.face; font.pixelSize: 11 }
                    Text { x: end.index === 1 ? end.width - implicitWidth : 0; text: end.modelData[1]; color: Qt.rgba(1, 1, 1, 0.8); font.family: root.face; font.pixelSize: 12; font.features: { "tnum": 1 } }
                }
            }
        }

        Rectangle { width: col.width; height: 1; color: Qt.rgba(1, 1, 1, 0.14) }
        Item { width: 1; height: 10 }

        Grid { // six readings, no boxes
            x: 2
            columns: 3
            rowSpacing: 10
            Repeater {
                model: [
                    [Translation.tr("Humidity"), Weather.data.humidity],
                    [Translation.tr("Wind"), `${Weather.data.wind} ${Weather.data.windDir}`.trim()],
                    [Translation.tr("Rain"), Weather.data.precip],
                    [Translation.tr("UV index"), Weather.data.uv + (Weather.data.uvWord ? " · " + Weather.data.uvWord : "")],
                    [Translation.tr("Visibility"), Weather.data.visib],
                    [Translation.tr("Pressure"), Weather.data.press]
                ]
                Column {
                    id: cell
                    required property var modelData
                    width: (col.width - 4) / 3
                    Text { text: cell.modelData[0]; color: Qt.rgba(1, 1, 1, 0.55); font.family: root.face; font.pixelSize: 11 }
                    Text { width: parent.width - 4; elide: Text.ElideRight; text: cell.modelData[1]; color: "white"; font.family: root.face; font.pixelSize: 14; font.variableAxes: { "wght": 500 } }
                }
            }
        }

        Text { // only when the last fetch failed
            visible: Weather.failed
            x: 2
            width: col.width - 4
            topPadding: 12
            wrapMode: Text.WordWrap
            color: Qt.rgba(1, 1, 1, 0.55)
            font.family: root.face
            font.pixelSize: 11
            text: Translation.tr("Couldn't fetch the weather · click to try again")
        }
    }
    }
}
