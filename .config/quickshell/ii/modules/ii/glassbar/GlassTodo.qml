import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common

// The Control Centre's to-do list: open tasks (click one to tick it off) and a field to add one.
GlassPiece {
    id: todo
    height: todoCol.height + 22
    readonly property var open: Todo.list.map((t, i) => ({ text: t.content, done: t.done, index: i })).filter(t => !t.done)

    Column {
        id: todoCol
        x: 12
        y: 10
        width: parent.width - 24
        spacing: 2

        GlassCaption { leftPadding: 4; topPadding: 0; text: todo.open.length > 0 ? Translation.tr("To do · %1 left").arg(todo.open.length) : Translation.tr("To do") }
        Repeater {
            model: ScriptModel { values: todo.open.slice(0, 5) }
            MouseArea {
                id: task
                required property var modelData
                width: todoCol.width
                height: 26
                hoverEnabled: true
                onClicked: Todo.markDone(task.modelData.index)
                Rectangle {
                    x: 4
                    anchors.verticalCenter: parent.verticalCenter
                    width: 15
                    height: 15
                    radius: 7.5
                    color: Qt.rgba(1, 1, 1, task.containsMouse ? 0.5 : 0)
                    border.width: 1.5
                    border.color: Qt.rgba(1, 1, 1, 0.6)
                }
                GlassText {
                    x: 28
                    width: parent.width - 30
                    anchors.verticalCenter: parent.verticalCenter
                    font.weight: Font.Normal
                    text: task.modelData.text
                }
            }
        }
        Rectangle { // add a task
            width: todoCol.width
            height: 28
            radius: 12 // 12 above the to-do card's bottom edge: 24 - 12
            color: Qt.rgba(1, 1, 1, 0.10)
            Text { x: 9; anchors.verticalCenter: parent.verticalCenter; text: String.fromCodePoint(GlassPanels.sf.plus); color: Qt.rgba(1, 1, 1, 0.7); font.family: GlassPanels.symbols; font.pixelSize: 10 }
            TextInput {
                id: newTask
                anchors.fill: parent
                anchors.leftMargin: 28
                anchors.rightMargin: 8
                verticalAlignment: TextInput.AlignVCenter
                color: "white"
                font.family: Appearance.font.family.main
                font.pixelSize: 13
                clip: true
                onAccepted: { if (text.trim().length > 0) Todo.addTask(text.trim()); text = "" }
            }
            GlassText {
                visible: newTask.text.length === 0
                anchors.fill: newTask
                verticalAlignment: Text.AlignVCenter
                color: Qt.rgba(1, 1, 1, 0.5)
                font.weight: Font.Normal
                text: Translation.tr("New task, then Enter")
            }
        }
    }
}
