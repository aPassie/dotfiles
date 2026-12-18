pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services
import qs.modules.common

// The phone panel (click the phone icon): battery and link, send files or the clipboard,
// a drop zone, and recent transfers with live progress. While pairing: the QR code for Kith to
// scan, and the six digits if the phone asks for them instead.
GlassPanel {
    id: root
    name: "phone"
    panelWidth: 320

    body: Column {
        id: col
        spacing: 10

        Item { // header
            width: col.width
            height: 42
            Rectangle {
                id: disc
                width: 38; height: 38; radius: 19
                anchors.verticalCenter: parent.verticalCenter
                color: Qt.rgba(1, 1, 1, 0.12)
                Text {
                    anchors.centerIn: parent
                    text: String.fromCodePoint(GlassPanels.sf.phone)
                    color: "white"
                    font.family: GlassPanels.symbols
                    font.pixelSize: 16
                }
            }
            Column {
                anchors.left: disc.right
                anchors.leftMargin: 12
                anchors.right: pct.left
                anchors.verticalCenter: parent.verticalCenter
                GlassText { width: parent.width; font.pixelSize: 16; font.weight: Font.DemiBold; text: PhoneLink.name }
                GlassText {
                    width: parent.width
                    color: Qt.rgba(1, 1, 1, 0.66)
                    font.pixelSize: 12
                    font.weight: Font.Normal
                    text: PhoneLink.connected ? Translation.tr("Connected · Wi-Fi Direct")
                        : PhoneLink.wifiReady ? Translation.tr("Not connected") : Translation.tr("Not paired")
                }
            }
            GlassText {
                id: pct
                visible: PhoneLink.connected && PhoneLink.battery >= 0
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: PhoneLink.battery + "%"
            }
        }
        GlassMeter { visible: PhoneLink.connected && PhoneLink.battery >= 0; value: PhoneLink.battery / 100 }

        // pairing
        Column {
            id: pairView
            visible: PhoneLink.pairingActive
            width: col.width
            spacing: 10
            property real now: Date.now() / 1000
            Timer { running: pairView.visible; repeat: true; interval: 1000; onTriggered: pairView.now = Date.now() / 1000 }
            GlassText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: 14
                font.weight: Font.DemiBold
                text: PhoneLink.pairDigits ? Translation.tr("Type this code on the phone") : Translation.tr("Scan with Kith on the phone")
            }
            Rectangle {   // the QR code on white, so any camera reads it
                visible: !PhoneLink.pairDigits
                anchors.horizontalCenter: parent.horizontalCenter
                width: 196; height: 196; radius: 18
                color: "white"
                Image {
                    anchors.fill: parent
                    anchors.margins: 8
                    source: PhoneLink.pairQr
                    cache: false
                    smooth: false
                    fillMode: Image.PreserveAspectFit
                }
            }
            GlassText {
                visible: PhoneLink.pairDigits.length === 6
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: 40
                font.weight: Font.DemiBold
                font.letterSpacing: 6
                text: PhoneLink.pairDigits.slice(0, 3) + " " + PhoneLink.pairDigits.slice(3)
            }
            GlassText {
                width: parent.width
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                color: Qt.rgba(1, 1, 1, 0.66)
                font.pixelSize: 12
                font.weight: Font.Normal
                text: PhoneLink.pairDigits ? Translation.tr("The phone checks the code, then the two are paired.")
                    : PhoneLink.connected ? Translation.tr("Connecting to the phone…")
                    : Translation.tr("No camera? Tap Enter code instead on the phone, and a code appears here.")
            }
            GlassText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                color: Qt.rgba(1, 1, 1, 0.5)
                font.pixelSize: 11
                font.weight: Font.Normal
                text: {
                    const left = Math.max(0, Math.round(PhoneLink.pairUntil - pairView.now))
                    return Math.floor(left / 60) + ":" + String(left % 60).padStart(2, "0") + " · " + Translation.tr("Cancel")
                }
                MouseArea { anchors.fill: parent; onClicked: PhoneLink.cancelPair() }
            }
        }

        // not connected: one tap here, one on the phone (or pairing, the first time)
        GlassPillButton {
            visible: !PhoneLink.connected && !PhoneLink.pairingActive
            width: col.width
            primary: !PhoneLink.looking
            label: PhoneLink.looking ? Translation.tr("Looking for the phone…")
                 : PhoneLink.wifiReady ? Translation.tr("Connect") : Translation.tr("Pair with phone…")
            onClicked: if (!PhoneLink.looking) { if (PhoneLink.wifiReady) PhoneLink.connectWifi(); else PhoneLink.pair() }
        }
        GlassText {
            visible: !PhoneLink.connected && !PhoneLink.pairingActive
            width: col.width
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            color: Qt.rgba(1, 1, 1, 0.66)
            font.pixelSize: 12
            font.weight: Font.Normal
            text: PhoneLink.wifiReady ? Translation.tr("On the phone, tap Connect in Kith or its Quick Settings tile. Wi-Fi must be on.")
                : Translation.tr("Then scan the code with Kith on the phone.")
        }
        GlassText {
            visible: !PhoneLink.connected && PhoneLink.wifiReady && !PhoneLink.pairingActive
            width: col.width
            horizontalAlignment: Text.AlignHCenter
            color: Qt.rgba(1, 1, 1, 0.5)
            font.pixelSize: 11
            font.weight: Font.Normal
            text: Translation.tr("Pair a different phone…")
            MouseArea { anchors.fill: parent; onClicked: PhoneLink.pair() }
        }

        Row {
            visible: PhoneLink.connected && !PhoneLink.pairingActive
            spacing: 8
            GlassPillButton { width: (col.width - 8) / 2; primary: true; label: Translation.tr("Send files…"); onClicked: { PhoneLink.pickFiles(); GlassPanels.close() } }
            GlassPillButton { width: (col.width - 8) / 2; label: Translation.tr("Send clipboard"); onClicked: PhoneLink.sendClipboard() }
        }

        DropArea {
            id: drop
            visible: PhoneLink.connected
            width: col.width
            height: 64
            onDropped: (d) => {
                if (!d.hasUrls) return
                PhoneLink.sendPaths(d.urls.map(u => decodeURIComponent(String(u).replace(/^file:\/\//, ""))))
                d.acceptProposedAction()
            }
            Rectangle {
                anchors.fill: parent
                radius: 19 // concentric with the panel's corner
                color: drop.containsDrag ? Qt.rgba(1, 1, 1, 0.1) : "transparent"
                border.width: 1.5
                border.color: drop.containsDrag ? "white" : Qt.rgba(1, 1, 1, 0.35)
            }
            GlassText {
                anchors.centerIn: parent
                color: drop.containsDrag ? "white" : Qt.rgba(1, 1, 1, 0.75)
                font.weight: Font.Normal
                text: drop.containsDrag ? Translation.tr("Drop to send") : Translation.tr("Drop files here to send")
            }
        }

        GlassText {
            visible: PhoneLink.connected
            width: col.width
            horizontalAlignment: Text.AlignHCenter
            color: Qt.rgba(1, 1, 1, 0.55)
            font.pixelSize: 12
            font.weight: Font.Normal
            text: Translation.tr("Disconnect")
            MouseArea { anchors.fill: parent; onClicked: { PhoneLink.disconnect(); GlassPanels.close() } }
        }
        Rectangle { visible: PhoneLink.transfers.length > 0; width: col.width; height: 1; color: Qt.rgba(1, 1, 1, 0.12) }
        GlassCaption {
            visible: PhoneLink.transfers.length > 0
            text: PhoneLink.transfers.some(t => t.status === "active") ? Translation.tr("Now") : Translation.tr("Recent")
        }
        Repeater {
            model: PhoneLink.transfers.slice(0, 4)
            MouseArea {
                id: tr
                required property var modelData
                readonly property bool active: modelData.status === "active"
                width: col.width
                height: active ? 50 : 42
                hoverEnabled: true
                enabled: modelData.status === "done" && (modelData.path ?? "").length > 0
                onClicked: { PhoneLink.openTransfer(modelData); GlassPanels.close() }
                // inset 2 like a GlassRow; radius 19 = the icon's 13 + its 6 gap, and the panel's 29 less 10
                Rectangle { anchors.fill: parent; anchors.topMargin: 2; anchors.bottomMargin: 2; radius: 19; color: Qt.rgba(1, 1, 1, tr.containsMouse ? 0.08 : 0) }
                Rectangle {
                    id: ic
                    x: 6; y: 8
                    width: 26; height: 26; radius: 13
                    color: Qt.rgba(1, 1, 1, 0.12)
                    GlassText { anchors.centerIn: parent; font.pixelSize: 12; text: tr.modelData.dir === "in" ? "↓" : "↑" }
                }
                Column {
                    anchors.left: ic.right
                    anchors.leftMargin: 10
                    anchors.right: right.left
                    anchors.rightMargin: 8
                    y: 4
                    GlassText { width: parent.width; text: tr.modelData.name }
                    GlassText {
                        width: parent.width
                        color: tr.modelData.status === "failed" ? "#ff8a80" : Qt.rgba(1, 1, 1, 0.66)
                        font.pixelSize: 11
                        font.weight: Font.Normal
                        text: {
                            const t = tr.modelData
                            const via = t.via === "wi-fi direct" ? "Wi-Fi Direct" : "Bluetooth"
                            if (t.status === "active") {
                                const left = t.rate > 0 ? Math.max(0, Math.round((t.size - t.done) / t.rate)) : -1
                                return via + " · " + PhoneLink.size(t.rate) + "/s" + (left >= 0 ? " · " + left + " s left" : "")
                            }
                            if (t.status === "failed") return Translation.tr("failed")
                            return (t.dir === "in" ? Translation.tr("from phone") : Translation.tr("to phone")) + " · " + via
                        }
                    }
                    GlassMeter {
                        visible: tr.active
                        width: parent.width
                        value: tr.modelData.size > 0 ? tr.modelData.done / tr.modelData.size : 0
                    }
                }
                GlassText {
                    id: right
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    y: 12
                    color: tr.active ? "white" : Qt.rgba(1, 1, 1, 0.6)
                    font.pixelSize: 12
                    text: tr.active && tr.modelData.size > 0 ? Math.round(100 * tr.modelData.done / tr.modelData.size) + "%" : PhoneLink.size(tr.modelData.size)
                }
            }
        }
    }
}
