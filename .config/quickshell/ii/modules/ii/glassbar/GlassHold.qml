import QtQuick

// When to close a panel the pointer has been using: a moment (`closeDelay`) after it has left
// both the panel and what opened it, or after `untouchedDelay` if it never came onto the panel.
Item {
    id: hold
    property bool held: false      // the pointer is on the panel or on what opened it
    property bool wanted: false    // the panel is open
    property int closeDelay: 650
    property int untouchedDelay: 5000
    property bool leaveBeforeEntering: false   // close on leaving even if it never came onto the panel
    property bool entered: false
    signal close()

    onHeldChanged: {
        if (held) { entered = true; leave.stop() }
        else if (entered || leaveBeforeEntering) leave.restart()
    }
    Timer {
        id: leave
        interval: hold.closeDelay
        onTriggered: if (!hold.held && hold.wanted) hold.close()
    }
    Timer {
        interval: hold.untouchedDelay
        running: true
        onTriggered: if (!hold.entered && !hold.held && hold.wanted) hold.close()
    }
}
