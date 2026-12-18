// Asterisk — SDDM login theme.
// Pitch black. Typing drops big asterisks into the middle of the screen; a
// wrong password jiggles them red and says "try again dear" (same words as
// hyprlock). Esc blacks everything out until the next key or mouse move.
//
// Context properties provided by SDDM: sddm, userModel, sessionModel,
// keyboard, primaryScreen.

import QtQuick

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#000000"

    // ── palette (matches the mockup / hyprlock) ──────────────────────────
    readonly property color ink:   "#f2f2f2"
    readonly property color err:   "#ff5a5f"
    readonly property color paper: "#EDE4D2"   // hyprlock $paper
    readonly property color dim:   "#5a5a5a"

    // Only the primary screen gets the password row; others stay black.
    readonly property bool isPrimary: typeof primaryScreen === "undefined" ? true : primaryScreen

    // ── sizing: 56px stars / 78px pitch on a 900px-tall screen, scaled ──
    readonly property real basePitch: height * 0.087
    readonly property real pitch: Math.min(basePitch, width * 0.86 / Math.max(alive, 1))
    readonly property real s: pitch * 0.72

    // ── state ────────────────────────────────────────────────────────────
    property int alive: 0          // asterisks currently shown (not dying)
    property int uidSeq: 0
    property bool busy: false      // waiting for PAM / shaking
    property bool shaking: false
    property bool syncing: false
    property bool blank: false     // Esc veil
    property var failTimes: []
    property real lockedUntil: 0
    property real now: Date.now()
    readonly property bool locked: lockedUntil > now
    property string message: ""
    property bool messageDim: false

    // faillock defaults (/etc/security/faillock.conf): deny=3, fail_interval=900, unlock_time=600
    readonly property int maxTries: 3
    readonly property int failWindowMs: 900000
    readonly property int lockMs: 600000

    function userName() {
        if (userModel.lastUser && userModel.lastUser.length > 0)
            return userModel.lastUser;
        if (userModel.rowCount() > 0)
            return userModel.data(userModel.index(0, 0), 257);   // NameRole
        return "";
    }

    // Always log into niri (there is no session picker); fall back to last used.
    function sessionIndex() {
        for (var i = 0; i < sessionModel.rowCount(); i++) {
            var idx = sessionModel.index(i, 0);
            var tag = String(sessionModel.data(idx, 258) || "") + " " + String(sessionModel.data(idx, 260) || "");
            if (/niri/i.test(tag))
                return i;
        }
        return sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0;
    }

    ListModel { id: stars }

    function addStar() {
        stars.append({ uid: uidSeq++, slot: alive, dying: false, delay: 0 });
        alive++;
    }

    function killLast() {
        for (var i = stars.count - 1; i >= 0; i--) {
            if (!stars.get(i).dying) {
                stars.setProperty(i, "delay", 0);
                stars.setProperty(i, "dying", true);
                alive--;
                return;
            }
        }
    }

    function removeUid(uid) {
        for (var i = 0; i < stars.count; i++)
            if (stars.get(i).uid === uid) { stars.remove(i); return; }
    }

    // collapse every star back into the middle, outermost first
    function clearAll() {
        var mid = (alive - 1) / 2;
        var step = Math.min(28, 220 / Math.max(mid, 1));
        for (var i = 0; i < stars.count; i++) {
            var st = stars.get(i);
            if (st.dying) continue;
            stars.setProperty(i, "delay", (mid - Math.abs(st.slot - mid)) * step);
            stars.setProperty(i, "dying", true);
        }
        alive = 0;
        syncing = true;
        pw.text = "";
        syncing = false;
    }

    function syncStars() {
        if (syncing) return;
        var n = pw.text.length;
        while (alive < n) addStar();
        while (alive > n) killLast();
        if (n > 0 && !locked) message = "";
    }

    function submit() {
        if (pw.text.length === 0 || busy || locked) return;
        busy = true;
        message = "";
        sddm.login(userName(), pw.text, sessionIndex());
    }

    function startLock(ms) {
        lockedUntil = Date.now() + ms;
        now = Date.now();
        failTimes = [];
        updateLockMessage();
    }

    function updateLockMessage() {
        var left = Math.ceil((lockedUntil - now) / 1000);
        if (left <= 0) {
            lockedUntil = 0;
            message = "";
            return;
        }
        var m = Math.floor(left / 60), sec = left % 60;
        message = "too many tries dear, wait " + m + ":" + (sec < 10 ? "0" : "") + sec;
        messageDim = false;
    }

    Connections {
        target: sddm

        function onLoginFailed() {
            if (root.locked) {          // faillock already told us; keep the countdown
                root.shaking = true;
                shake.restart();
                return;
            }
            var t = Date.now();
            var recent = root.failTimes.filter(function (x) { return t - x < root.failWindowMs; });
            recent.push(t);
            root.failTimes = recent;

            root.messageDim = false;
            if (recent.length >= root.maxTries)
                root.message = "";
            else if (recent.length === root.maxTries - 1)
                root.message = "try again dear · last try";
            else
                root.message = "try again dear";

            root.shaking = true;
            shake.restart();
        }

        function onLoginSucceeded() {
            root.message = "";
            fadeOut.start();
        }

        // pam_faillock reports real lockouts here (also catches failures made
        // on the hyprlock screen, which this greeter can't count).
        function onInformationMessage(msg) {
            if (!/locked/i.test(msg)) return;
            var m = /(\d+)\s*minute/i.exec(msg);
            root.startLock(m ? parseInt(m[1]) * 60000 : root.lockMs);
        }
    }

    // safety net: if the daemon never answers, don't stay frozen
    Timer {
        interval: 20000
        running: root.busy && !root.shaking && fade.opacity === 0
        onTriggered: { root.clearAll(); root.busy = false; pw.forceActiveFocus(); }
    }

    Timer {
        interval: 250
        repeat: true
        running: root.lockedUntil > 0
        onTriggered: { root.now = Date.now(); root.updateLockMessage(); }
    }

    // ── password field: invisible, it only feeds the asterisks ───────────
    TextInput {
        id: pw
        width: 1; height: 1
        opacity: 0
        focus: root.isPrimary
        echoMode: TextInput.Password
        readOnly: root.busy || root.locked
        onTextChanged: root.syncStars()

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function (event) {
            if (root.blank) {           // any key wakes, and is swallowed
                root.blank = false;
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Escape) {
                root.blank = true;
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.submit();
                event.accepted = true;
            }
        }
    }

    Component.onCompleted: if (isPrimary) pw.forceActiveFocus()

    // ── the asterisk row ─────────────────────────────────────────────────
    Item {
        id: field
        width: root.width
        height: root.s * 1.6
        y: (root.height - height) / 2
        visible: root.isPrimary

        Repeater {
            model: stars

            delegate: Item {
                id: star
                required property int uid
                required property int slot
                required property bool dying
                required property real delay

                property real frozenX: -1
                readonly property real liveX: root.width / 2 + (slot - (root.alive - 1) / 2) * root.pitch - width / 2

                width: root.s
                height: root.s
                y: (field.height - height) / 2
                x: frozenX >= 0 ? frozenX : liveX
                Behavior on x { enabled: star.frozenX < 0; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                scale: 0
                opacity: 0
                rotation: -90

                Component.onCompleted: enter.start()
                onDyingChanged: if (dying) { frozenX = x; enter.stop(); leave.start(); }

                ParallelAnimation {
                    id: enter
                    NumberAnimation { target: star; property: "scale";    to: 1; duration: 320; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
                    NumberAnimation { target: star; property: "rotation"; to: 0; duration: 320; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
                    NumberAnimation { target: star; property: "opacity";  to: 1; duration: 180 }
                }

                SequentialAnimation {
                    id: leave
                    PauseAnimation { duration: star.delay }
                    ParallelAnimation {
                        NumberAnimation { target: star; property: "scale";    to: 0;   duration: 260; easing.type: Easing.InBack }
                        NumberAnimation { target: star; property: "rotation"; to: -90; duration: 260; easing.type: Easing.InCubic }
                        NumberAnimation { target: star; property: "opacity";  to: 0;   duration: 220 }
                    }
                    ScriptAction { script: { var u = star.uid; Qt.callLater(function () { root.removeUid(u); }); } }
                }

                // three rounded bars = a six-armed asterisk
                Repeater {
                    model: [0, 60, -60]
                    Rectangle {
                        required property var modelData
                        anchors.centerIn: parent
                        width: star.width * 0.09
                        height: star.width * 0.76
                        radius: width / 2
                        rotation: modelData
                        antialiasing: true
                        color: root.shaking ? root.err : root.ink
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                }
            }
        }

        SequentialAnimation {
            id: shake
            NumberAnimation { target: field; property: "x"; to: -22; duration: 62; easing.type: Easing.OutQuad }
            NumberAnimation { target: field; property: "x"; to: 19;  duration: 73; easing.type: Easing.InOutQuad }
            NumberAnimation { target: field; property: "x"; to: -14; duration: 73; easing.type: Easing.InOutQuad }
            NumberAnimation { target: field; property: "x"; to: 10;  duration: 73; easing.type: Easing.InOutQuad }
            NumberAnimation { target: field; property: "x"; to: -6;  duration: 73; easing.type: Easing.InOutQuad }
            NumberAnimation { target: field; property: "x"; to: 3;   duration: 73; easing.type: Easing.InOutQuad }
            NumberAnimation { target: field; property: "x"; to: 0;   duration: 93; easing.type: Easing.OutQuad }
            PauseAnimation { duration: 40 }
            ScriptAction {
                script: {
                    root.shaking = false;
                    root.clearAll();
                    root.busy = false;
                    if (root.failTimes.length >= root.maxTries)
                        root.startLock(root.lockMs);
                    pw.forceActiveFocus();
                }
            }
        }
    }

    // ── blinking caret while empty ───────────────────────────────────────
    Rectangle {
        id: caret
        visible: root.isPrimary
        width: Math.max(2, root.basePitch * 0.04)
        height: root.basePitch * 0.44
        radius: width / 2
        anchors.centerIn: parent
        color: root.ink
        property bool on: true
        opacity: (root.alive === 0 && !root.busy && !root.locked && on) ? 0.55 : 0
        Behavior on opacity { NumberAnimation { duration: 120 } }
        Timer { interval: 550; repeat: true; running: true; onTriggered: caret.on = !caret.on }
    }

    // ── messages (same voice as hyprlock: lowercase italic Rubik) ─────────
    Text {
        id: msg
        visible: root.isPrimary
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.height / 2 + root.basePitch * 0.58 + root.height * 0.031 + (opacity < 1 ? -6 * (1 - opacity) : 0)
        text: root.message
        color: root.messageDim ? root.dim : root.paper
        font.family: "Rubik"
        font.weight: Font.Medium
        font.italic: true
        font.pixelSize: Math.round(root.height * 0.019)
        opacity: root.message.length > 0 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 250 } }
    }

    Text {
        visible: root.isPrimary
        anchors.horizontalCenter: parent.horizontalCenter
        y: msg.y + root.height * 0.034
        text: "caps lock is on dear"
        color: root.dim
        font.family: "Rubik"
        font.weight: Font.Medium
        font.italic: true
        font.pixelSize: Math.round(root.height * 0.0155)
        opacity: keyboard.capsLock ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
    }

    // ── fade to black on success ─────────────────────────────────────────
    Rectangle {
        id: fade
        anchors.fill: parent
        color: "#000000"
        opacity: 0
        NumberAnimation { id: fadeOut; target: fade; property: "opacity"; to: 1; duration: 600 }
    }

    // ── Esc veil: everything black until the next key / mouse move ───────
    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: root.blank ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 350 } }
    }

    // hide the pointer; mouse movement lifts the Esc veil
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.BlankCursor
        onPositionChanged: root.blank = false
        onPressed: { root.blank = false; if (root.isPrimary) pw.forceActiveFocus(); }
    }
}
