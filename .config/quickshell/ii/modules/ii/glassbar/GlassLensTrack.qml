import QtQuick

// The bar's one slider ("hidden lens"). At rest it is a hairline. On hover the line thickens and a
// small clear-glass lens sits on the value; while dragged (or scrolled) the lens grows and shows the
// value inside it. The line stops at the lens's edge so the glass stays clean.
// Used by GlassSlider (Control Centre cards), GlassBarSlider (detail views), GlassAppSlider (apps).
Item {
    id: root
    property real value: 0              // 0..1
    property real smallLens: 18         // lens on hover
    property real bigLens: 34           // lens while dragging
    property color fill: "white"
    signal moved(real value)

    implicitHeight: bigLens

    readonly property real shown: drag.pressed ? drag.live : Math.min(Math.max(value, 0), 1)
    readonly property bool active: drag.pressed || nudged.running // dragging, or just scrolled
    readonly property bool awake: active || drag.containsMouse
    readonly property real cx: shown * width

    property real lens: active ? bigLens : (awake ? smallLens : 0)
    Behavior on lens { GlassEase { duration: 200 } }
    property real line: awake ? 5 : 3
    Behavior on line { GlassEase { duration: 180 } }
    readonly property real gap: lens > 0.5 ? lens / 2 + 2 : 0

    Timer { id: nudged; interval: 700 } // keeps the lens up for a moment after a scroll

    Rectangle { // filled part, up to the lens
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(root.cx - root.gap, 0)
        height: root.line
        radius: height / 2
        color: root.fill
    }
    Rectangle { // the rest of the line, from the lens on
        anchors.verticalCenter: parent.verticalCenter
        x: Math.min(root.cx + root.gap, root.width)
        width: Math.max(root.width - x, 0)
        height: root.line
        radius: height / 2
        color: Qt.rgba(1, 1, 1, 0.2)
    }

    Rectangle { // soft shadow, as a ring outside the lens only: a filled one would show through the glass and grey it
        visible: lensBody.visible
        x: lensBody.x - 1.5
        y: lensBody.y
        width: lensBody.width + 3
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 2
        border.color: Qt.rgba(0, 0, 0, 0.2)
    }
    Rectangle { // the lens: clear glass with a bright rim
        id: lensBody
        visible: width > 0.5
        x: root.cx - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: root.lens
        height: width
        radius: width / 2
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.8)
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.3) }
            GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0.12) }
        }
        Rectangle { // inner highlight ring
            anchors.fill: parent
            anchors.margins: 1.5
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.22)
        }
        GlassText {
            anchors.centerIn: parent
            opacity: root.active && lensBody.width > root.bigLens * 0.8 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 120 } }
            elide: Text.ElideNone
            font.pixelSize: root.bigLens >= 30 ? 12 : 10
            font.weight: Font.Bold
            font.features: { "tnum": 1 }
            text: Math.round(root.shown * 100)
        }
    }

    MouseArea {
        id: drag
        anchors.fill: parent
        anchors.leftMargin: -6
        anchors.rightMargin: -6
        hoverEnabled: true
        preventStealing: true
        property real live: 0
        function at(x) { return Math.min(Math.max((x - 6) / root.width, 0), 1) }
        onPressed: (e) => { live = at(e.x); root.moved(live) }
        onPositionChanged: (e) => { if (pressed) { live = at(e.x); root.moved(live) } }
        onWheel: (e) => {
            root.moved(Math.min(Math.max(root.value + (e.angleDelta.y > 0 ? 0.05 : -0.05), 0), 1))
            nudged.restart()
        }
    }
}
