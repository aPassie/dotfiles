import QtQuick

// The easing the glass uses for small fades and grows: `Behavior on x { GlassEase { duration: 140 } }`.
NumberAnimation {
    duration: 140
    easing.type: Easing.OutCubic
}
