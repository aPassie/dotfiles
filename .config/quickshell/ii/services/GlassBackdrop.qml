pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

// Decides which wallpaper each desktop (niri workspace) shows and derives the glass
// bar's dark tint from the strip of wallpaper behind the bar. The pictures come from
// background.wallpapers in the shell config; swaybg-desktops draws them. Bars watch
// `revision` to know when to regenerate their backdrop strips.
Singleton {
    id: root

    readonly property list<string> wallpapers: Config.options.background.wallpapers
    // workspace id -> index into `wallpapers`. A new desktop takes the picture after the one
    // above it and keeps it, so closing another desktop never changes the one being looked at.
    property var assigned: ({})
    function indexFor(output) {
        const w = Niri.workspaces.find(w => w.output === output && w.is_active)
        return (w ? assigned[w.id] : 0) ?? 0
    }
    property var lastActive: ({}) // output -> workspace id, at the previous assign()
    function assign() {
        const n = wallpapers.length
        if (n === 0 || Niri.workspaces.length === 0) return
        const next = {}
        const active = {}
        const outputs = [...new Set(Niri.workspaces.map(w => w.output))]
        for (const output of outputs) {
            const list = Niri.workspacesForOutput(output)
            // A niri with workspace-wallpaper.patch goes by the same rule itself, and says so
            if (list.every(w => typeof w.wallpaper === "number")) {
                for (const w of list) next[w.id] = w.wallpaper % n
                continue
            }
            for (let i = 0; i < list.length; i++) {
                const w = list[i]
                if (w.is_active) active[output] = w.id
                // Only the spare empty desktop at the end may still change its picture, and
                // not while it is the one just left: that is still sliding out of view.
                const settled = i < list.length - 1 || w.is_active || w.id === lastActive[output]
                    || Niri.windows.some(o => o.workspace_id === w.id)
                if (settled && assigned[w.id] !== undefined) next[w.id] = assigned[w.id] % n
                else if (i > 0) next[w.id] = (next[list[i - 1].id] + 1) % n
                else { // new desktop at the very top: differ from the one below it
                    const below = list.length > 1 ? assigned[list[1].id] : undefined
                    next[w.id] = below === undefined ? 0 : (below + n - 1) % n
                }
            }
        }
        lastActive = active
        assigned = next
        tellWallpaper()
    }

    // The assignment is kept for this niri session, so a shell restart does not reshuffle it
    FileView {
        id: savedFile
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/glass-wallpaper-desktops.json"
        blockLoading: true
        printErrors: false
    }
    property string savedText: ""
    function saved(n) {
        try {
            const s = JSON.parse(savedFile.text())
            if (s.niri === Quickshell.env("NIRI_SOCKET") && s.pictures === n) return s.assigned
        } catch (e) {}
        return {}
    }
    onAssignedChanged: {
        if (Object.keys(assigned).length === 0) return
        const text = JSON.stringify({ niri: Quickshell.env("NIRI_SOCKET"), pictures: assignedFor, assigned: assigned })
        if (text === savedText) return
        savedText = text
        savedFile.setText(text)
    }

    property string listKey: ""
    property int assignedFor: 0 // how many pictures `assigned` was made for
    function listChanged() {
        const key = JSON.stringify(Array.from(wallpapers))
        if (!Config.ready || key === listKey) return
        listKey = key
        if (wallpapers.length !== assignedFor) {
            assignedFor = wallpapers.length
            assigned = saved(assignedFor)
        }
        assign()
        ensureWallpaper()
        Qt.callLater(root.refresh) // once tintProc.command has the new list too
    }
    onWallpapersChanged: listChanged()
    Connections {
        target: Config
        function onReadyChanged() { root.listChanged() }
    }

    // ── swaybg-desktops: holds every picture and slides them along with niri's desktops.
    // It is told, per output, the active desktop and the picture of each one, top to bottom.
    property var told: ({})
    function tellWallpaper() {
        if (!wallpaperSocket.connected) return
        for (const output of new Set(Niri.workspaces.map(w => w.output))) {
            const list = Niri.workspacesForOutput(output)
            const active = list.find(w => w.is_active)
            if (!output || !active) continue
            const line = `${output} ${active.id} ` + list.map(w => `${w.id}:${assigned[w.id] ?? 0}`).join(" ")
            if (told[output] === line) continue
            told[output] = line
            wallpaperSocket.write(line + "\n")
        }
        wallpaperSocket.flush()
    }
    Socket {
        id: wallpaperSocket
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/swaybg-desktops.sock"
        onConnectedChanged: {
            root.told = {}
            if (connected) root.tellWallpaper()
        }
    }
    // glass-wallpaper starts it, or restarts it if the pictures or niri's animation changed
    property bool ensureAgain: false
    function ensureWallpaper() {
        if (wallpaperProc.running) ensureAgain = true
        else wallpaperProc.running = true
    }
    Process {
        id: wallpaperProc
        command: ["glass-wallpaper"]
        onExited: code => {
            if (root.ensureAgain) {
                root.ensureAgain = false
                Qt.callLater(root.ensureWallpaper)
            } else if (code === 0 && root.wallpapers.length > 0) {
                wallpaperSocket.connected = true
            }
        }
    }
    property int attempts: 0 // without a lasting connection; each one waits longer, up to 5 min
    Timer {
        interval: Math.min(500 * Math.pow(2, root.attempts), 300000)
        running: Config.ready && root.wallpapers.length > 0 && !wallpaperSocket.connected && !wallpaperProc.running
        repeat: true
        onTriggered: {
            root.attempts++
            root.ensureWallpaper()
        }
    }
    Timer {
        interval: 60000
        running: wallpaperSocket.connected && root.attempts > 0
        onTriggered: root.attempts = 0
    }

    Connections {
        target: Niri
        function onWorkspacesChanged() { root.assign() }
        function onConfigLoaded() { if (Config.ready) root.ensureWallpaper() }
    }

    property var tints: []
    property color tint: tints[indexFor(Niri.focusedMonitor.name)] ?? Qt.rgba(0.11, 0.09, 0.06, 1)
    Behavior on tint { ColorAnimation { duration: root.fadeMs } }
    readonly property int fadeMs: 350
    property real tintStrength: 0.55
    // the tint as the glass shaders take it: rgb = colour, a = how opaque the glass body is
    function glassTint(alpha) { return Qt.vector4d(tint.r, tint.g, tint.b, alpha) }
    property int revision: 0
    // Shared with the now-playing panel so it can drop out of the media island
    property real mediaAnchorRight: 0
    property real mediaAnchorLeft: 0     // left edge of the media island (the media panel pours out of it)
    property bool mediaIslandHovered: false
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/quickshell/glassbar"

    function refresh() {
        if (wallpapers.length === 0) return
        if (tintProc.running) tintStale = true
        else tintProc.running = true
    }

    property bool tintStale: false
    Process {
        id: tintProc
        onExited: {
            if (!root.tintStale) return
            root.tintStale = false
            Qt.callLater(root.refresh)
        }
        command: ["sh", "-c", "for f; do magick \"$f\" -gravity North -crop 100%x3%+0+0 +repage -resize '1x1!' " +
                  "-format '%[fx:r] %[fx:g] %[fx:b]\\n' info: || echo; done", "sh", ...root.wallpapers]
        stdout: StdioCollector {
            onStreamFinished: {
                root.tints = text.split("\n").slice(0, root.wallpapers.length).map(line => {
                    const v = line.trim().split(/\s+/).map(Number)
                    if (v.length !== 3 || v.some(x => isNaN(x))) return undefined
                    const avg = Qt.rgba(v[0], v[1], v[2], 1)
                    return Qt.hsla(Math.max(avg.hslHue, 0), Math.min(avg.hslSaturation * 1.3, 0.55), 0.085, 1)
                })
                root.revision++
            }
        }
    }

    Component.onCompleted: listChanged()

    IpcHandler {
        target: "glassbar"
        // which picture each desktop has: [desktop number, workspace id, picture index]
        function wallpapers(): string {
            return JSON.stringify(Niri.workspaces.map(w => [w.idx, w.id, root.assigned[w.id]]).sort((a, b) => a[0] - b[0]))
        }
        function refresh(): void {
            root.refresh()
        }
    }
}
