import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import Quickshell.Widgets
import qs.services

// One app's volume: its icon (click to mute just this app), a GlassLensTrack, and the percentage.
Item {
    id: root
    required property PwNode node
    width: parent ? parent.width : 280
    height: 30

    PwObjectTracker { objects: [root.node] }
    readonly property real volume: root.node?.audio?.volume ?? 0
    readonly property bool muted: root.node?.audio?.muted ?? false

    MouseArea {
        id: iconArea
        x: 8
        anchors.verticalCenter: parent.verticalCenter
        width: 22
        height: 22
        onClicked: if (root.node?.audio) root.node.audio.muted = !root.node.audio.muted
        IconImage {
            anchors.fill: parent
            opacity: root.muted ? 0.35 : 1
            source: {
                let icon = AppSearch.guessIcon(root.node?.properties["application.icon-name"] ?? "")
                if (!AppSearch.iconExists(icon)) icon = AppSearch.guessIcon(root.node?.properties["application.name"] ?? "")
                if (!AppSearch.iconExists(icon)) icon = AppSearch.guessIcon(root.node?.properties["node.name"] ?? "")
                return Quickshell.iconPath(icon, "audio-x-generic")
            }
        }
    }
    GlassLensTrack {
        id: track
        z: 1 // the lens rides over the percentage at the far end
        anchors.left: iconArea.right
        anchors.leftMargin: 10
        anchors.right: pct.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        height: 26
        smallLens: 15
        bigLens: 26
        value: Math.min(root.volume, 1)
        fill: Qt.rgba(1, 1, 1, root.muted ? 0.4 : 1)
        onMoved: (v) => { if (root.node?.audio) root.node.audio.volume = v }
    }
    GlassText {
        id: pct
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: 34
        horizontalAlignment: Text.AlignRight
        color: Qt.rgba(1, 1, 1, 0.75)
        font.pixelSize: 11
        font.weight: Font.Normal
        text: root.muted ? "Muted" : Math.round(root.volume * 100) + "%"
    }
}
