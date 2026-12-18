import QtQuick
import Quickshell
import Quickshell.Wayland

// A see-through overlay window for the bar's glass (panels, pop-ups, OSD…): it floats over
// everything and takes no room from windows. Set anchors, size and anything else per use.
PanelWindow {
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    WlrLayershell.namespace: "quickshell:glass"
    WlrLayershell.layer: WlrLayer.Overlay
}
