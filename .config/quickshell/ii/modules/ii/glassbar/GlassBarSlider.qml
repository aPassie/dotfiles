import QtQuick
import qs.services

// A slider line inside panels (Sound, Microphone, Night Light): its symbol, then a GlassLensTrack.
Item {
    id: root
    property real value: 0 // 0..1
    property int glyph: 0
    signal moved(real value)

    width: parent ? parent.width : 280
    height: 34

    Text {
        id: icon
        x: 8
        width: 16
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        text: root.glyph > 0 ? String.fromCodePoint(root.glyph) : ""
        color: "white"
        font.family: GlassPanels.symbols
        font.pixelSize: 12
    }
    GlassLensTrack {
        anchors.left: icon.right
        anchors.leftMargin: 12
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        height: 34
        value: root.value
        onMoved: (v) => root.moved(v)
    }
}
