pragma Singleton
pragma ComponentBehavior: Bound

// Took many bits from https://github.com/caelestia-dots/shell (GPLv3)

import Quickshell
import Quickshell.Io
import QtQuick
import qs.services.network

/**
 * Network service with nmcli.
 */
Singleton {
    id: root

    property bool rawWifi: true
    readonly property bool wifi: rawWifi && !wifiLinkLost
    property bool ethernet: false

    property bool wifiEnabled: false
    property bool wifiScanning: false
    property bool wifiConnecting: connectProc.running || passwordConnectProc.running
    property WifiAccessPoint wifiConnectTarget
    readonly property list<WifiAccessPoint> wifiNetworks: []
    readonly property WifiAccessPoint active: wifiNetworks.find(n => n.active) ?? null
    readonly property list<var> friendlyWifiNetworks: [...wifiNetworks].sort((a, b) => {
        if (a.active && !b.active)
            return -1;
        if (!a.active && b.active)
            return 1;
        return b.strength - a.strength;
    })
    property string rawWifiStatus: "disconnected" // as NetworkManager reports it
    // NetworkManager keeps a connection "connected" for up to a minute after its access point has
    // gone (a hotspot switched off) while it tries to get back on. The scan list stops marking the
    // network active at once, so while the two disagree, call it connecting.
    readonly property bool wifiLinkLost: rawWifiStatus === "connected" && active === null && wifiNetworks.length > 0
    readonly property string wifiStatus: wifiLinkLost ? "connecting" : rawWifiStatus
    // The access point vanishing produces no NetworkManager event, so look again now and then.
    Timer {
        interval: 5000
        repeat: true
        running: root.rawWifiStatus === "connected"
        onTriggered: getNetworks.running = true
    }
    // Every saved Wi-Fi profile: { ssid, uuid, ts, iface }, most recently used first.
    property var savedAll: []
    property var wifiDevices: [] // this machine's Wi-Fi cards, by name (wlo1; Kith's plink0)
    // A profile tied to a card that no longer exists can't be started. Profiles saved under iwd were
    // tied to "wlan0", the card has been "wlo1" since the switch to wpa_supplicant. Offering
    // them made every such network fail with "Couldn't connect" and never ask for a password.
    function usable(p): bool {
        return p.iface.length === 0 || root.wifiDevices.length === 0 || root.wifiDevices.includes(p.iface);
    }
    function bySsid(list): var {
        const map = {};
        for (const p of list) (map[p.ssid] = map[p.ssid] ?? []).push(p.uuid);
        return map;
    }
    // SSID -> UUIDs of the profiles that can be used, most recently used first. Profiles are matched
    // by the SSID inside them (their names can differ) and used by UUID (names can repeat).
    readonly property var savedProfiles: bySsid(savedAll.filter(p => usable(p)))
    readonly property var allProfiles: bySsid(savedAll) // Forget removes the unusable ones too
    readonly property var savedSsids: Object.keys(savedProfiles) // networks this machine can rejoin
    property string savedUuidKey: ""
    function profileFor(ssid: string): string {
        return root.savedProfiles[ssid]?.[0] ?? "";
    }

    function refreshList(): void {
        getNetworks.running = true;
    }
    function quietRescan(): void { // ask for a fresh scan without showing "looking for networks"
        quietRescanProc.running = true;
    }
    function forgetWifiNetwork(ssid: string): void {
        const uuids = root.allProfiles[ssid] ?? [];
        if (uuids.length > 0) forgetProc.exec(["nmcli", "connection", "delete", ...uuids]);
    }

    property string networkName: ""
    property int networkStrength
    property string materialSymbol: root.ethernet
        ? "lan"
        : (root.wifiEnabled && root.wifiStatus === "connected")
            ? (
                (root.active?.strength ?? 0) > 83 ? "signal_wifi_4_bar" :
                (root.active?.strength ?? 0) > 67 ? "network_wifi" :
                (root.active?.strength ?? 0) > 50 ? "network_wifi_3_bar" :
                (root.active?.strength ?? 0) > 33 ? "network_wifi_2_bar" :
                (root.active?.strength ?? 0) > 17 ? "network_wifi_1_bar" :
                "signal_wifi_0_bar"
            )
            : (root.wifiStatus === "connecting")
                ? "signal_wifi_statusbar_not_connected"
                : (root.wifiStatus === "disconnected")
                    ? "wifi_find"
                    : (root.wifiStatus === "disabled")
                        ? "signal_wifi_off"
                        : "signal_wifi_bad"

    // Control
    function enableWifi(enabled = true): void {
        const cmd = enabled ? "on" : "off";
        enableWifiProc.exec(["nmcli", "radio", "wifi", cmd]);
    }

    function toggleWifi(): void {
        enableWifi(!wifiEnabled);
    }

    function rescanWifi(): void {
        wifiScanning = true;
        rescanProcess.running = true;
    }

    // The Wi-Fi profile in use before an attempt; if the attempt fails, go back to it.
    // -w bounds each attempt (nmcli would otherwise wait 90 s on a network that is out of range).
    readonly property string prevScript: 'PREV=$(nmcli -t -f UUID,TYPE connection show --active | awk -F: \'$2=="802-11-wireless"{print $1; exit}\'); ' +
        // the Wi-Fi card to use (not Kith's plink0); it used to be a fixed "wlan0", which no longer exists
        'DEV=$(nmcli -t -f DEVICE,TYPE device | awk -F: \'$2=="wifi" && $1 !~ /^plink/ {print $1; exit}\'); '
    readonly property string fallbackScript: 'rc=$?; if [ $rc -ne 0 ] && [ -n "$PREV" ] && [ "$PREV" != "$UUID" ]; then nmcli -w 30 connection up uuid "$PREV" >/dev/null 2>&1; fi; exit $rc'

    function connectToWifiNetwork(accessPoint: WifiAccessPoint): void {
        accessPoint.error = "";
        const uuid = root.profileFor(accessPoint.ssid);
        const saved = uuid.length > 0;
        // A protected network we have no password for: ask first. Trying to join without one
        // would only drop the current connection and then fail.
        if (accessPoint.isSecure && !saved) {
            accessPoint.askingPassword = true;
            return;
        }
        accessPoint.askingPassword = false;
        root.wifiConnectTarget = accessPoint;
        connectProc.exec({
            "environment": { "SSID": accessPoint.ssid, "UUID": uuid, "LANG": "C", "LC_ALL": "C" },
            "command": ["bash", "-c", root.prevScript +
                'if [ -n "$UUID" ]; then nmcli -w 45 connection up uuid "$UUID"; else nmcli -w 45 device wifi connect "$SSID" ${DEV:+ifname "$DEV"}; fi; ' + root.fallbackScript]
        })
    }

    // Connect with a password typed by the user. Works for a network that has never been joined
    // (creates its profile) and for a saved one whose password changed (updates the profile in
    // place, so its other settings are kept).
    function connectWithPassword(accessPoint: WifiAccessPoint, password: string): void {
        accessPoint.error = "";
        root.wifiConnectTarget = accessPoint;
        passwordConnectProc.exec({
            "environment": { "PASSWORD": password, "SSID": accessPoint.ssid, "UUID": root.profileFor(accessPoint.ssid), "LANG": "C", "LC_ALL": "C" },
            "command": ["bash", "-c", root.prevScript +
                // psk-flags 0: NetworkManager keeps the password itself instead of asking a desktop agent each time
                'if [ -n "$UUID" ] && nmcli connection modify uuid "$UUID" 802-11-wireless-security.psk "$PASSWORD" 802-11-wireless-security.psk-flags 0 2>/dev/null; then ' +
                'nmcli -w 45 connection up uuid "$UUID"; ' +
                // no profile, or one that cannot hold a password (saved as an open network): start a new one
                'else [ -n "$UUID" ] && nmcli connection delete uuid "$UUID" >/dev/null 2>&1; UUID=""; ' +
                // a failed first join leaves a profile with the wrong password behind: remove it
                'nmcli -w 45 device wifi connect "$SSID" ${DEV:+ifname "$DEV"} password "$PASSWORD" || { rc=$?; nmcli connection delete id "$SSID" >/dev/null 2>&1; (exit $rc); }; fi; ' +
                root.fallbackScript]
        })
    }

    function failureText(msg: string): string {
        if (/No network with SSID|ssid-not-found|not found/i.test(msg)) return "Out of range";
        if (/timeout|timed out/i.test(msg)) return "Timed out";
        return "Couldn't connect";
    }

    function disconnectWifiNetwork(): void {
        if (active) disconnectProc.exec(["bash", "-c", 'nmcli -t -f UUID,TYPE connection show --active | awk -F: \'$2=="802-11-wireless"{print $1}\' | xargs -r nmcli connection down uuid']);
    }

    function openPublicWifiPortal() {
        Quickshell.execDetached(["xdg-open", "https://nmcheck.gnome.org/"]) // From some StackExchange thread, seems to work
    }

    function changePassword(network: WifiAccessPoint, password: string, username = ""): void {
        // TODO: enterprise wifi with username
        network.askingPassword = false;
        changePasswordProc.exec({
            "environment": {
                "PASSWORD": password,
                "UUID": root.profileFor(network.ssid)
            },
            "command": ["bash", "-c", '[ -n "$UUID" ] && nmcli connection modify uuid "$UUID" 802-11-wireless-security.psk "$PASSWORD" 802-11-wireless-security.psk-flags 0']
        })
    }

    Process {
        id: enableWifiProc
    }

    Process {
        id: quietRescanProc
        command: ["nmcli", "dev", "wifi", "rescan"]
        onExited: getNetworks.running = true
    }
    Process {
        id: forgetProc
        onExited: {
            savedProc.running = true
            getNetworks.running = true
        }
    }
    Process {
        id: savedProc
        running: true
        command: ["nmcli", "-t", "-f", "UUID,TYPE", "connection", "show"]
        environment: ({ LANG: "C", LC_ALL: "C" })
        stdout: StdioCollector {
            onStreamFinished: {
                const uuids = text.split("\n").filter(l => l.endsWith(":802-11-wireless")).map(l => l.split(":")[0])
                const key = uuids.join(" ")
                if (key === root.savedUuidKey) return // runs on every NetworkManager event: only look inside when profiles change
                root.savedUuidKey = key
                if (uuids.length === 0) { root.savedAll = []; return }
                savedDetailProc.exec(["nmcli", "-g", "802-11-wireless.ssid,connection.uuid,connection.timestamp,connection.interface-name", "connection", "show", ...uuids])
            }
        }
    }
    Process {
        id: savedDetailProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        stdout: StdioCollector {
            onStreamFinished: {
                // one block per profile: ssid, uuid, timestamp, interface (often empty), then a blank line
                root.savedAll = text.split("\n\n").map(b => b.split("\n")).filter(b => b.length >= 3 && b[1].length > 0)
                    .map(b => ({ ssid: b[0], uuid: b[1], ts: parseInt(b[2]) || 0, iface: b[3] ?? "" }))
                    .sort((a, b) => b.ts - a.ts)
            }
        }
    }

    Process {
        id: connectProc
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        stdout: SplitParser {
            onRead: line => {
                // print(line)
                getNetworks.running = true
            }
        }
        stderr: StdioCollector { id: connectErr }
        onExited: (exitCode, exitStatus) => {
            const target = root.wifiConnectTarget
            if (target) {
                // Ask for the password only when that is what failed; otherwise say what happened.
                const needsPassword = exitCode !== 0 && target.isSecure && /Secrets were required|no-secrets|802-1x|4-way|psk/i.test(connectErr.text)
                target.askingPassword = needsPassword
                target.error = exitCode === 0 || needsPassword ? "" : root.failureText(connectErr.text)
            }
            root.wifiConnectTarget = null
            getNetworks.running = true
        }
    }

    Process {
        id: passwordConnectProc
        stderr: StdioCollector { id: passwordConnectErr }
        onExited: (exitCode, exitStatus) => {
            const target = root.wifiConnectTarget
            if (target) {
                if (exitCode === 0) {
                    target.askingPassword = false
                    target.error = ""
                } else {
                    target.askingPassword = true
                    const msg = passwordConnectErr.text
                    target.error = /Secrets were required|no-secrets|psk|password|802-1x|4-way/i.test(msg) ? "Wrong password" : root.failureText(msg)
                }
            }
            root.wifiConnectTarget = null
            getNetworks.running = true
        }
    }

    Process {
        id: disconnectProc
        stdout: SplitParser {
            onRead: getNetworks.running = true
        }
    }

    Process {
        id: changePasswordProc
        onExited: { // Re-attempt connection after changing password
            connectProc.running = false
            connectProc.running = true
        }
    }

    Process {
        id: rescanProcess
        command: ["nmcli", "dev", "wifi", "list", "--rescan", "yes"]
        stdout: SplitParser {
            onRead: {
                wifiScanning = false;
                getNetworks.running = true;
            }
        }
    }

    // Status update
    function update() {
        updateConnectionType.startCheck();
        wifiStatusProcess.running = true
        updateNetworkName.running = true;
        updateNetworkStrength.running = true;
        getNetworks.running = true; // the list (and which network is active) follows every change too
        savedProc.running = true;
    }

    Process {
        id: subscriber
        running: true
        command: ["nmcli", "monitor"]
        stdout: SplitParser {
            onRead: root.update()
        }
    }

    Process {
        id: updateConnectionType
        property string buffer
        command: ["sh", "-c", "nmcli -t -f DEVICE,TYPE,STATE d status && nmcli -t -f CONNECTIVITY g"]
        running: true
        function startCheck() {
            buffer = "";
            updateConnectionType.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                updateConnectionType.buffer += data + "\n";
            }
        }
        onExited: (exitCode, exitStatus) => {
            const lines = updateConnectionType.buffer.trim().split('\n');
            const connectivity = lines.pop() // none, limited, full
            let hasEthernet = false;
            let hasWifi = false;
            let wifiStatus = "";
            const wifiDevs = [];
            // Several Wi-Fi devices can exist (Kith's plink0 next to wlo1), so the best state wins.
            const rank = { disabled: 0, disconnected: 1, connecting: 2, limited: 3, connected: 4 };
            lines.forEach(line => {
                const [dev, type, state] = line.split(":");
                if (type === "ethernet" && state === "connected")
                    hasEthernet = true;
                else if (type === "wifi") {
                    wifiDevs.push(dev);
                    let s = "disconnected";
                    if (state.startsWith("connected"))
                        s = connectivity === "limited" ? "limited" : "connected";
                    else if (state.startsWith("connecting"))
                        s = "connecting";
                    else if (state === "unavailable")
                        s = "disabled";
                    if (!wifiStatus || rank[s] > rank[wifiStatus])
                        wifiStatus = s;
                    if (s === "connected")
                        hasWifi = true;
                }
            });
            root.rawWifiStatus = wifiStatus || "disconnected";
            if (wifiDevs.join() !== root.wifiDevices.join()) root.wifiDevices = wifiDevs;
            root.ethernet = hasEthernet;
            root.rawWifi = hasWifi;
        }
    }

    Process {
        id: updateNetworkName
        command: ["sh", "-c", "nmcli -t -f NAME c show --active | head -1"]
        running: true
        stdout: SplitParser {
            onRead: data => {
                root.networkName = data;
            }
        }
    }

    Process {
        id: updateNetworkStrength
        running: true
        command: ["sh", "-c", "nmcli -f IN-USE,SIGNAL,SSID device wifi | awk '/^\\*/{if (NR!=1) {print $2}}'"]
        stdout: StdioCollector {
            onStreamFinished: root.networkStrength = parseInt(text) || 0 // nothing in use: 0, not the last value
        }
    }

    Process {
        id: wifiStatusProcess
        command: ["nmcli", "radio", "wifi"]
        Component.onCompleted: running = true
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        stdout: StdioCollector {
            onStreamFinished: {
                root.wifiEnabled = text.trim() === "enabled";
            }
        }
    }

    Process {
        id: getNetworks
        running: true
        command: ["nmcli", "-g", "ACTIVE,SIGNAL,FREQ,SSID,BSSID,SECURITY", "d", "w"]
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        stdout: StdioCollector {
            onStreamFinished: {
                const PLACEHOLDER = "STRINGWHICHHOPEFULLYWONTBEUSED";
                const rep = new RegExp("\\\\:", "g");
                const rep2 = new RegExp(PLACEHOLDER, "g");

                const allNetworks = text.trim().split("\n").map(n => {
                    const net = n.replace(rep, PLACEHOLDER).split(":");
                    return {
                        active: net[0] === "yes",
                        strength: parseInt(net[1]),
                        frequency: parseInt(net[2]),
                        ssid: net[3],
                        bssid: net[4]?.replace(rep2, ":") ?? "",
                        security: net[5] || ""
                    };
                }).filter(n => n.ssid && n.ssid.length > 0);

                // Group networks by SSID and prioritize connected ones
                const networkMap = new Map();
                for (const network of allNetworks) {
                    const existing = networkMap.get(network.ssid);
                    if (!existing) {
                        networkMap.set(network.ssid, network);
                    } else {
                        // Prioritize active/connected networks
                        if (network.active && !existing.active) {
                            networkMap.set(network.ssid, network);
                        } else if (!network.active && !existing.active) {
                            // If both are inactive, keep the one with better signal
                            if (network.strength > existing.strength) {
                                networkMap.set(network.ssid, network);
                            }
                        }
                        // If existing is active and new is not, keep existing
                    }
                }

                const wifiNetworks = Array.from(networkMap.values());

                const rNetworks = root.wifiNetworks;

                const destroyed = rNetworks.filter(rn => !wifiNetworks.find(n => n.ssid === rn.ssid));
                for (const network of destroyed)
                    rNetworks.splice(rNetworks.indexOf(network), 1).forEach(n => n.destroy());

                for (const network of wifiNetworks) {
                    const match = rNetworks.find(n => n.ssid === network.ssid);
                    if (match) {
                        match.lastIpcObject = network;
                    } else {
                        rNetworks.push(apComp.createObject(root, {
                            lastIpcObject: network
                        }));
                    }
                }
            }
        }
    }

    Component {
        id: apComp

        WifiAccessPoint {}
    }
}
