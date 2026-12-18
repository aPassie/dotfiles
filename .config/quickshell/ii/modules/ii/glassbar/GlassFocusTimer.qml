import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common

// The Control Centre's focus (pomodoro) timer: a dial counting down the lap, start/pause and reset.
GlassPiece {
    id: timerPiece
    height: 76
    radius: height / 2 // a pill, so the round dial and buttons sit concentric in its ends
    readonly property real secsLeft: TimerService.pomodoroSecondsLeft
    readonly property real lapSecs: Math.max(TimerService.pomodoroLapDuration, 1)

    Canvas {
        id: dial
        x: 12
        anchors.verticalCenter: parent.verticalCenter
        width: 52
        height: 52
        property real frac: 1 - timerPiece.secsLeft / timerPiece.lapSecs
        onFracChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.lineWidth = 5
            ctx.lineCap = "round"
            ctx.strokeStyle = "rgba(255,255,255,0.18)"
            ctx.beginPath(); ctx.arc(26, 26, 22, 0, 2 * Math.PI); ctx.stroke()
            ctx.strokeStyle = "#ffffff"
            ctx.beginPath(); ctx.arc(26, 26, 22, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * Math.max(frac, 0.001)); ctx.stroke()
        }
    }
    Column {
        anchors.left: dial.right
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        GlassText {
            font.pixelSize: 17
            font.weight: Font.DemiBold
            text: {
                const s = Math.max(0, Math.round(timerPiece.secsLeft))
                return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
            }
        }
        GlassText {
            color: Qt.rgba(1, 1, 1, 0.72)
            font.pixelSize: 11
            font.weight: Font.Normal
            text: TimerService.pomodoroBreak ? Translation.tr("Break") : Translation.tr("Focus")
        }
    }
    Row {
        anchors.right: parent.right
        anchors.rightMargin: 21 // as far in as down: concentric with the pill's end
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        Repeater {
            model: [
                { g: TimerService.pomodoroRunning ? GlassPanels.sf.pause : GlassPanels.sf.play, run: () => TimerService.togglePomodoro() },
                { g: GlassPanels.sf.reload, run: () => TimerService.resetPomodoro() }
            ]
            MouseArea {
                id: tb
                required property var modelData
                width: 34
                height: 34
                hoverEnabled: true
                onClicked: tb.modelData.run()
                Rectangle { anchors.fill: parent; radius: 17; color: Qt.rgba(1, 1, 1, tb.containsMouse ? 0.26 : 0.16) }
                Text { anchors.centerIn: parent; text: String.fromCodePoint(tb.modelData.g); color: "white"; font.family: GlassPanels.symbols; font.pixelSize: 13 }
            }
        }
    }
}
