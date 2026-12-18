import QtQuick
import qs.services

// A slider in its own long capsule of glass, with a small symbol at each end (the slider itself
// is GlassLensTrack)
GlassPiece {
    id: root
    property string title: ""
    property int lowGlyph: 0
    property int highGlyph: 0
    property real value: 0          // 0..1
    signal moved(real value)
    signal detailRequested() // click on the symbol at the right end

    // The round "more" button around the right-hand glyph is centred 24 in from the right and the
    // bottom, so its 14 px circle sits concentric in the 24 px corner.
    height: 66
    radius: 24

    // Clicking anywhere on the capsule that is not the slider itself opens its settings.
    tintStrength: body.containsMouse ? 0.6 : 0.7
    MouseArea {
        id: body
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.detailRequested()
    }
    GlassText { x: 14; y: 9; text: root.title; font.weight: Font.DemiBold }
    Text { // hint that there is more behind it
        anchors.right: parent.right
        anchors.rightMargin: 14
        y: 11
        text: String.fromCodePoint(0x10018A)
        color: Qt.rgba(1, 1, 1, body.containsMouse ? 0.9 : 0.5)
        font.family: GlassPanels.symbols
        font.pixelSize: 9
    }
    Text {
        id: lo
        x: 17
        anchors.verticalCenter: track.verticalCenter
        text: root.lowGlyph > 0 ? String.fromCodePoint(root.lowGlyph) : ""
        color: "white"
        font.family: GlassPanels.symbols
        font.pixelSize: 11
    }
    Text {
        id: hi
        anchors.right: parent.right
        anchors.rightMargin: 24 - width / 2
        anchors.verticalCenter: track.verticalCenter
        text: root.highGlyph > 0 ? String.fromCodePoint(root.highGlyph) : ""
        color: "white"
        font.family: GlassPanels.symbols
        font.pixelSize: 13
        MouseArea {
            id: more
            anchors.centerIn: parent
            width: 28
            height: 28
            hoverEnabled: true
            onClicked: root.detailRequested()
            Rectangle { anchors.fill: parent; radius: 14; z: -1; color: Qt.rgba(1, 1, 1, more.containsMouse ? 0.2 : 0) }
        }
    }
    GlassLensTrack {
        id: track
        anchors.left: lo.right
        anchors.leftMargin: 10
        anchors.right: hi.left
        anchors.rightMargin: 10
        y: 42 - height / 2 // centred where the end symbols sit
        height: 34
        value: root.value
        onMoved: (v) => root.moved(v)
    }
}
