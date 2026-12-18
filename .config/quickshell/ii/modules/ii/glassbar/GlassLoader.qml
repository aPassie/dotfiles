import QtQuick
import Quickshell

// A LazyLoader that keeps its window for `keepFor` ms after `wanted` turns false, so the closing
// animation can play. `alive` is set from a handler, never bound to `wanted`: a binding could drop
// the window before the timer had started, and the close would never be seen.
LazyLoader {
    id: loader
    property bool wanted: false
    property int keepFor: 700   // ms the window stays after closing
    property bool alive: false
    onWantedChanged: { if (wanted) { unload.stop(); alive = true } else unload.restart() }
    Component.onCompleted: if (wanted) alive = true
    property Timer unload: Timer { interval: loader.keepFor; onTriggered: if (!loader.wanted) loader.alive = false }
    active: alive
}
