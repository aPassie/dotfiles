import QtQuick
import qs.services

// An SF Symbol in the bar, by code point (names in GlassPanels.sf).
Text {
    property int code: 0
    text: String.fromCodePoint(code)
    color: "white"
    font.family: GlassPanels.symbols
    font.pixelSize: 15
    verticalAlignment: Text.AlignVCenter
}
