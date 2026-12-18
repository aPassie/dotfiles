import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.ii.bar

// The status island's icons: Wi-Fi (or Ethernet), Bluetooth, the phone, mute indicators and
// notifications. Each opens its panel on click and its hover pop-up on rest.
Row {
    id: statusRow
    spacing: 13

    // the middle of each icon that opens a panel, for the panel to pour out of
    readonly property real wifiX: wifiIcon.x + wifiIcon.width / 2
    readonly property real bluetoothX: btIcon.x + btIcon.width / 2
    readonly property real phoneX: phoneIcon.x + phoneIcon.width / 2
    readonly property real notificationsX: bellIcon.x + bellIcon.width / 2

    readonly property bool online: Network.ethernet || (Network.wifiEnabled && Network.wifiStatus === "connected")
    GlassBarGlyph {
        id: wifiIcon
        height: parent.height
        // a cable in: Windows' own Ethernet glyph (Segoe Fluent Icons U+E839, from his Windows fonts)
        font.family: Network.ethernet ? "Segoe Fluent Icons" : GlassPanels.symbols
        font.pixelSize: Network.ethernet ? 16 : 15
        code: Network.ethernet ? 0xE839 : statusRow.online ? GlassPanels.sf.wifi : GlassPanels.sf.wifiSlash
        opacity: statusRow.online ? 1 : 0.6
        scale: wifiSense.hovered ? 1.12 : 1
        Behavior on scale { GlassEase {} }
        TapHandler { margin: 6; onTapped: GlassPanels.toggle("wifi") }
        GlassHoverSense { id: wifiSense }
        GlassWifiPopup { hoverTarget: wifiSense }
    }
    Item { // Bluetooth; while a sound device is connected, a headphone or a speaker instead
        id: btIcon
        // BlueZ names headsets and headphones "audio-headset" / "audio-headphones"; speakers and
        // other sound devices come through as "audio-card" (or "audio-speakers")
        readonly property var icons: BluetoothStatus.connectedDevices.map(d => String(d.icon ?? ""))
        readonly property bool phonesOn: icons.some(i => /headset|headphone/i.test(i))
        readonly property bool speakerOn: !phonesOn && icons.some(i => /^audio|speaker/i.test(i))
        readonly property bool audio: phonesOn || speakerOn
        width: audio ? phones.implicitWidth : btGlyph.implicitWidth
        height: parent.height
        visible: BluetoothStatus.available
        opacity: BluetoothStatus.enabled ? 1 : 0.4
        scale: btSense.hovered ? 1.12 : 1
        Behavior on scale { GlassEase {} }
        GlassBarGlyph { // Windows' Bluetooth glyph, same font and stroke as the Ethernet one beside it
            id: btGlyph
            visible: !btIcon.audio
            anchors.centerIn: parent
            height: parent.height
            font.family: "Segoe Fluent Icons"
            font.pixelSize: 14 // 14 px tall: level with the phone and bell (at 16 the tall rune towered over them)
            code: 0xE702
        }
        GlassBarGlyph {
            id: phones
            visible: btIcon.audio
            anchors.centerIn: parent
            height: parent.height
            font.pixelSize: 14
            code: btIcon.phonesOn ? 0x100448 : GlassPanels.sf.speaker // SF "headphones" / speaker
        }
        TapHandler { margin: 6; onTapped: GlassPanels.toggle("bluetooth") }
        GlassHoverSense { id: btSense }
        GlassBluetoothPopup { hoverTarget: btSense }
    }
    Item { // the phone (PhoneLink, ~/phonelink): white when connected, dim when it can be reached over Wi-Fi
        id: phoneIcon
        visible: true // always there: Connect when paired, Pair when not
        opacity: PhoneLink.connected ? 1 : 0.4
        width: phoneRow.implicitWidth
        height: parent.height
        scale: phoneSense.hovered ? 1.12 : 1
        Behavior on scale { GlassEase {} }
        Row {
            id: phoneRow
            height: parent.height
            spacing: 3
            GlassBarGlyph {
                height: parent.height
                font.pixelSize: 14
                code: 0x1007DC // SF "iphone"-style handset
                color: PhoneLink.call === "ringing" ? "#ffb224" : "white"
            }
            GlassBarLabel {
                visible: PhoneLink.battery >= 0 && PhoneLink.battery < 20
                anchors.verticalCenter: parent.verticalCenter
                font.pixelSize: 11
                font.weight: Font.DemiBold
                font.letterSpacing: 0
                text: PhoneLink.battery + "%"
            }
        }
        TapHandler { margin: 6; onTapped: GlassPanels.toggle("phone") }
        GlassHoverSense { id: phoneSense }
        GlassPhonePopup { hoverTarget: phoneSense }
    }
    GlassBarGlyph {
        height: parent.height
        visible: Audio.sink?.audio?.muted ?? false
        code: GlassPanels.sf.speakerSlash
        font.pixelSize: 13
        color: "#ff7a70"
    }
    GlassBarGlyph {
        height: parent.height
        visible: Audio.source?.audio?.muted ?? false
        code: GlassPanels.sf.micSlash
        font.pixelSize: 12
        color: "#ff7a70"
    }
    Item {
        id: bellIcon
        width: bell.implicitWidth
        height: parent.height
        scale: bellSense.hovered ? 1.12 : 1
        Behavior on scale { GlassEase {} }
        TapHandler { margin: 6; onTapped: GlassPanels.toggle("notifications") }
        GlassHoverSense { id: bellSense }
        GlassNotificationsPopup { hoverTarget: bellSense }
        GlassBarGlyph {
            id: bell
            height: parent.height
            font.pixelSize: 12
            code: Notifications.silent ? GlassPanels.sf.bellSlash : GlassPanels.sf.bell
        }
        Rectangle { // unread
            visible: Notifications.unread > 0
            x: bell.width - 4
            y: 5
            width: 6
            height: 6
            radius: 3
            color: "#ffb224"
        }
    }
}
