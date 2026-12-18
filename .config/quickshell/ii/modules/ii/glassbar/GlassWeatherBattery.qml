import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.ii.bar

// The weather (click: locate and fetch; right-click: attach the place to this Wi-Fi) and the
// battery (click: the top power users; hover: details).
Row {
    id: wbRow
    spacing: 13

    // weather kinds to SF Symbol names (in GlassPanels.sf)
    readonly property var weatherGlyph: ({
        clear_day: "sun", clear_night: "moon", partly_cloudy_day: "cloudSun", cloud: "cloud", foggy: "fog", rainy: "rain",
        snowing: "snow", cloudy_snowing: "snow", snowing_heavy: "snow", weather_hail: "snow", thunderstorm: "storm"
    })

    MouseArea {
        id: weatherMouse
        visible: Config.options.bar.weather.enable
        width: weatherRow.implicitWidth
        height: parent.height
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        // click: find where you are and fetch; right-click: attach the location to this Wi-Fi, or detach it
        onClicked: (mouse) => mouse.button === Qt.RightButton ? Weather.toggleAttach() : Weather.refresh()
        Row {
            id: weatherRow
            height: parent.height
            spacing: 6
            GlassBarGlyph {
                height: parent.height
                code: GlassPanels.sf[wbRow.weatherGlyph[Weather.data.icon] ?? "cloud"]
                opacity: Weather.busy ? 0.45 : 1 // dims while a click's lookup and fetch are on their way
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }
            GlassBarLabel {
                anchors.verticalCenter: parent.verticalCenter
                text: (Weather.data?.temp ?? "--°").replace(/°[CF]$/, "°")
            }
        }
        // like the status icons: a short rest first, and never while a drop-down panel is open
        GlassHoverSense { id: weatherSense }
        GlassWeatherPopup { hoverTarget: weatherSense }
    }

    MouseArea {
        id: battMouse
        visible: Battery.available
        width: 34
        height: parent.height
        hoverEnabled: true
        property bool expanded: false
        onClicked: expanded = !expanded

        readonly property int pct: Math.round(Battery.percentage * 100)
        readonly property bool low: Battery.isLow && !Battery.isCharging
        readonly property color level: low ? "#ff453a" : Battery.isCharging ? "#30d158" : "white"
        readonly property color onLevel: low ? "#ffffff" : Battery.isCharging ? "#06260f" : GlassBackdrop.tint

        Item {
            id: batt
            anchors.verticalCenter: parent.verticalCenter
            width: 31
            height: 15.5

            Rectangle { id: battTrack; anchors.fill: parent; radius: 5.5; color: Qt.rgba(1, 1, 1, 0.36) }
            GlassBarLabel {
                id: battNum
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: 0.6 // letter spacing adds a gap after the last digit too
                font.pixelSize: 11
                font.letterSpacing: 1.2
                font.weight: Font.Bold
                text: battMouse.pct
            }
            Item { // the charged part, with the number recoloured where it overlaps
                clip: true
                width: batt.width * Math.min(Math.max(Battery.percentage, 0), 1)
                height: batt.height
                Rectangle { width: batt.width; height: batt.height; radius: 5.5; color: battMouse.level }
                GlassBarLabel {
                    x: battNum.x
                    y: battNum.y
                    font: battNum.font
                    color: battMouse.onLevel
                    text: battNum.text
                }
            }
            Rectangle {
                x: batt.width + 1
                anchors.verticalCenter: parent.verticalCenter
                width: 2
                height: 5.5
                radius: 1
                color: Qt.rgba(1, 1, 1, 0.45)
            }
        }
        GlassBatteryPopup { hoverTarget: battMouse; expanded: battMouse.expanded }
    }
}
