import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common

// The Control Centre's calendar: the month with today marked, and buttons to step through months.
GlassPiece {
    id: cal
    radius: 23 // its 22 px round month buttons sit 12 in: 11 + 12
    height: calCol.height + 24
    property date shownMonth: new Date(DateTime.clock.date.getFullYear(), DateTime.clock.date.getMonth(), 1)
    readonly property var cells: {
        const first = new Date(shownMonth.getFullYear(), shownMonth.getMonth(), 1)
        const lead = (first.getDay() + 6) % 7 // Monday first
        const out = []
        for (let i = 0; i < 42; i++) {
            const d = new Date(first.getFullYear(), first.getMonth(), 1 - lead + i)
            out.push({ day: d.getDate(), inMonth: d.getMonth() === first.getMonth(), today: d.toDateString() === DateTime.clock.date.toDateString() })
        }
        return out.slice(0, out[35].inMonth ? 42 : 35)
    }
    function step(n) { shownMonth = new Date(shownMonth.getFullYear(), shownMonth.getMonth() + n, 1) }

    Column {
        id: calCol
        x: 12
        y: 12
        width: parent.width - 24
        spacing: 4

        Item {
            width: parent.width
            height: 22
            GlassText { anchors.verticalCenter: parent.verticalCenter; x: 4; text: Qt.locale().toString(cal.shownMonth, "MMMM yyyy"); font.weight: Font.DemiBold }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: [{ g: GlassPanels.sf.left, n: -1 }, { g: GlassPanels.sf.right, n: 1 }]
                    MouseArea {
                        id: nav
                        required property var modelData
                        width: 22
                        height: 22
                        hoverEnabled: true
                        onClicked: cal.step(nav.modelData.n)
                        Rectangle { anchors.fill: parent; radius: 11; color: Qt.rgba(1, 1, 1, nav.containsMouse ? 0.16 : 0) }
                        Text { anchors.centerIn: parent; text: String.fromCodePoint(nav.modelData.g); color: "white"; font.family: GlassPanels.symbols; font.pixelSize: 10 }
                    }
                }
            }
        }
        Grid {
            columns: 7
            Repeater {
                model: ["M", "T", "W", "T", "F", "S", "S"]
                GlassText {
                    required property string modelData
                    width: calCol.width / 7
                    height: 20
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    color: Qt.rgba(1, 1, 1, 0.55)
                    font.pixelSize: 10
                    text: modelData
                }
            }
            Repeater {
                model: cal.cells
                Item {
                    id: cell
                    required property var modelData
                    width: calCol.width / 7
                    height: 27
                    Rectangle {
                        visible: cell.modelData.today
                        anchors.centerIn: parent
                        width: 25
                        height: 25
                        radius: 12.5
                        color: "white"
                    }
                    GlassText {
                        anchors.centerIn: parent
                        font.pixelSize: 12
                        font.weight: cell.modelData.today ? Font.Bold : Font.Medium
                        color: cell.modelData.today ? GlassBackdrop.tint : Qt.rgba(1, 1, 1, cell.modelData.inMonth ? 1 : 0.35)
                        text: cell.modelData.day
                    }
                }
            }
        }
    }
}
