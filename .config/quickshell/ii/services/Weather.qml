pragma Singleton

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

// Weather from Open-Meteo (open-meteo.com: free, no key, readings for exact coordinates every 15 min).
//
// Where: after a left-click, where your internet address puts you (city-level); otherwise the
// location attached to the Wi-Fi in use (right-click the weather to attach / detach),
// else bar.weather.place / latitude / longitude in config.json (no GPS on this laptop, and
// internet-based location only gets the region: Jodhpur, ~240 km out, when he was in Bikaner).
//
// When: once per login (for the attached / config place), and when you click the weather in the bar,
// which also looks up where you are (refresh); never on a timer (his rule, to save battery). Shell reloads show the cached reading. A failed fetch is not retried; the pop-up says so. If the network isn't up yet at
// login, the fetch waits for it.
Singleton {
    id: root

    readonly property bool enabled: Config.options?.bar?.weather?.enable ?? false
    readonly property bool useUSCS: Config.options?.bar?.weather?.useUSCS ?? false

    property var data: ({
        city: "", temp: "--°", tempFeelsLike: "--°", icon: "cloud", kind: "overcast", what: "", uvWord: "",
        uv: "--", windDir: "", wind: "--", precip: "--", humidity: "--", visib: "--", press: "--",
        sunrise: "--:--", sunset: "--:--"
    })

    // ── place: the current Wi-Fi's attached location, else the one in the config ──
    readonly property var configPlace: {
        const w = Config.options?.bar?.weather
        return (w && w.latitude !== 0 && w.longitude !== 0) ? { name: w.place, lat: w.latitude, lon: w.longitude } : null
    }
    // A left-click looks you up by internet address (located) and that wins for the rest of the login.
    property var located: null         // { name, lat, lon } from the last left-click
    readonly property var place: located ?? (isAttached ? attached[wifi] : configPlace)
    onPlaceChanged: maybeLoginFetch() // the config can arrive after the login check

    // ── Wi-Fi attachments (right-click the weather in the bar) ────────────
    // Right-click attaches the location in use to the Wi-Fi network you're on; right-click again
    // detaches it. Networks are told apart by name. Saved in weather-wifi.json; no fetch on either.
    property string wifi: ""           // the Wi-Fi connection in use, "" when none
    property bool wifiChecked: false   // the first look at the network has finished
    property var attached: ({})        // Wi-Fi name -> { name, lat, lon }
    readonly property bool isAttached: wifi.length > 0 && !!attached[wifi]

    // What the last right-click did, shown on the card for 3 s: a green tick, or a red cross
    property string badge: ""          // "attached" or "detached" (kept while it fades out)
    property bool badgeOn: false
    Timer { id: badgeTimer; interval: 3000; onTriggered: root.badgeOn = false }
    function showBadge(kind) { root.badge = kind; root.badgeOn = true; badgeTimer.restart() }

    function toggleAttach() {
        if (root.wifi.length === 0) return // not on Wi-Fi: nothing to attach to
        const all = Object.assign({}, root.attached)
        if (all[root.wifi]) {
            delete all[root.wifi]
            root.attached = all
            root.showBadge("detached")
        } else {
            const p = root.place
            if (!p) return
            all[root.wifi] = { name: p.name, lat: p.lat, lon: p.lon }
            root.attached = all
            root.showBadge("attached")
        }
        attachFile.setText(JSON.stringify(root.attached, null, 2))
    }
    IpcHandler { // qs -c ii ipc call weather attach | refresh (same as right-click / click on the weather)
        target: "weather"
        function attach(): void { root.toggleAttach() }
        function refresh(): void { root.refresh() }
    }
    FileView {
        id: attachFile
        path: Quickshell.env("HOME") + "/.local/state/quickshell/user/weather-wifi.json"
        onLoaded: { try { root.attached = JSON.parse(text()) ?? {} } catch (e) {} }
    }
    Process { // which Wi-Fi connection is up (its name), if any
        id: wifiProc
        running: true
        command: ["sh", "-c", "nmcli -t -f TYPE,STATE,CONNECTION device | awk -F: '$1==\"wifi\" && $2==\"connected\" { print $3; exit }'"]
        stdout: StdioCollector {
            onStreamFinished: { root.wifi = text.trim(); root.wifiChecked = true; root.maybeLoginFetch() }
        }
    }
    Timer { id: wifiCheck; interval: 1500; onTriggered: wifiProc.running = true }
    Connections {
        target: Network
        function onRawWifiStatusChanged() { wifiCheck.restart() }
        function onNetworkNameChanged() { wifiCheck.restart() }
    }

    // ── the one automatic fetch: once per login ──────────────────────────
    // A marker in $XDG_RUNTIME_DIR (/run/user/1000, emptied at logout and reboot) tells a login apart
    // from a shell reload; reloads show the last reading from the cache instead of fetching.
    property bool loginFetch: false
    function maybeLoginFetch() { // after the Wi-Fi check, so the login fetch uses an attached location
        if (root.loginFetch && root.place && root.wifiChecked) { root.loginFetch = false; root.fetchNow() }
    }
    Process {
        running: true
        command: ["sh", "-c", 'm="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/glass-weather-login"; [ -e "$m" ] && echo reload || { : > "$m"; echo login; }']
        stdout: StdioCollector {
            onStreamFinished: if (text.trim() === "login") { root.loginFetch = true; root.maybeLoginFetch() }
        }
    }
    FileView {
        id: cacheFile // the last reading, so a reload shows it without fetching
        path: Quickshell.env("HOME") + "/.cache/quickshell/glassbar/weather.json"
        onLoaded: { try { const d = JSON.parse(text()); if (d && d.temp) root.data = d } catch (e) {} }
    }

    // ── fetching ──────────────────────────────────────────────────────────
    readonly property bool online: Network.ethernet || Network.wifiStatus === "connected"
    property bool fetching: false
    property bool locating: false      // a left-click's location lookup is on its way
    readonly property bool busy: fetching || locating
    property bool failed: false        // the last fetch didn't work (shown in the pop-up)
    property bool waiting: false       // a fetch was asked for while offline: do it when back online

    // No timers: the login fetch, and a click on the weather in the bar.
    // Click: find where you are from your internet address (ipinfo.io: no key, city-level; there is no
    // GPS, and the Wi-Fi database doesn't know these networks), then fetch the weather there. If the
    // lookup fails, it still fetches for the place already in use.
    function refresh() {
        if (!root.enabled || root.busy) return
        if (!root.online) { root.waiting = true; return }
        root.locating = true
        const xhr = new XMLHttpRequest()
        xhr.open("GET", "https://ipinfo.io/json")
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            root.locating = false
            try {
                if (xhr.status !== 200) throw "status " + xhr.status
                const j = JSON.parse(xhr.responseText)
                const [lat, lon] = String(j.loc ?? "").split(",").map(Number)
                if (!isFinite(lat) || !isFinite(lon)) throw "no coordinates"
                root.located = { name: j.city || j.region || "", lat: lat, lon: lon }
            } catch (e) { console.log("[Weather] location lookup failed: " + e) }
            root.fetchNow()
        }
        try { xhr.send() } catch (e) { root.locating = false; root.fetchNow() }
    }
    function fetchNow() {
        if (!root.enabled || !root.place || root.fetching) return
        if (!root.online) { root.waiting = true; return }
        root.waiting = false
        root.fetch()
    }
    onOnlineChanged: if (online && waiting) fetchNow()
    function failNow(why) { console.log("[Weather] " + why); root.failed = true }

    function fetch() {
        const p = root.place
        const units = root.useUSCS ? "&temperature_unit=fahrenheit&wind_speed_unit=mph&precipitation_unit=inch" : ""
        const url = "https://api.open-meteo.com/v1/forecast?latitude=" + p.lat + "&longitude=" + p.lon +
            "&current=temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,weather_code,is_day," +
            "wind_speed_10m,wind_direction_10m,pressure_msl,uv_index,visibility" +
            "&daily=sunrise,sunset&timezone=auto&forecast_days=1" + units
        root.fetching = true
        const xhr = new XMLHttpRequest()
        xhr.open("GET", url)
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            root.fetching = false
            if (xhr.status !== 200) { root.failNow("request failed: " + xhr.status); return }
            try {
                const j = JSON.parse(xhr.responseText)
                root.data = root.mapResponse(j)
                root.failed = false
                cacheFile.setText(JSON.stringify(root.data))
            } catch (e) { root.failNow("parse error: " + e) }
        }
        try { xhr.send() } catch (e) { root.fetching = false; root.failNow("send error: " + e) }
    }

    // ── colours: the pop-up's glass takes on the sky of the weather; one accent per condition
    // colours the sun arc and the bar's weather icon (his pick: the "Rich" mock-up, more vibrant)
    readonly property var palettes: ({
        clear_day:   { sky: "#1e78e6", haze: "#3fa3f5", accent: "#ffc23d" },
        clear_night: { sky: "#1a2370", haze: "#3446a8", accent: "#e9ecff" },
        partly:      { sky: "#2f7fd0", haze: "#79b6e8", accent: "#ffd27a" },
        overcast:    { sky: "#56657a", haze: "#8693a4", accent: "#e2e8ef" },
        rain:        { sky: "#0e5e86", haze: "#2a8db5", accent: "#7fdbff" },
        storm:       { sky: "#3a1f7a", haze: "#6a44b8", accent: "#ffdd4a" },
        fog:         { sky: "#8a8172", haze: "#b8ae9c", accent: "#f4ebd8" },
        snow:        { sky: "#5e9bd1", haze: "#a9cdeb", accent: "#ffffff" }
    })
    readonly property var palette: palettes[data.kind] ?? palettes.overcast
    readonly property color accent: palette.accent

    function kindFor(code, day) {
        if (code === 0) return day ? "clear_day" : "clear_night"
        if (code === 1 || code === 2) return day ? "partly" : "clear_night"
        if (code === 3) return "overcast"
        if (code === 45 || code === 48) return "fog"
        if (code >= 95) return "storm"
        if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "snow"
        if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) return "rain"
        return "overcast"
    }
    readonly property var wmoWords: ({
        0: "Clear", 1: "Mostly clear", 2: "Partly cloudy", 3: "Overcast", 45: "Fog", 48: "Freezing fog",
        51: "Light drizzle", 53: "Drizzle", 55: "Heavy drizzle", 56: "Freezing drizzle", 57: "Freezing drizzle",
        61: "Light rain", 63: "Moderate rain", 65: "Heavy rain", 66: "Freezing rain", 67: "Freezing rain",
        71: "Light snow", 73: "Snow", 75: "Heavy snow", 77: "Snow grains",
        80: "Light showers", 81: "Showers", 82: "Heavy showers", 85: "Snow showers", 86: "Snow showers",
        95: "Thunderstorm", 96: "Thunderstorm with hail", 99: "Thunderstorm with hail"
    })
    function uvWord(uv) {
        return uv < 3 ? "" : uv < 6 ? "moderate" : uv < 8 ? "high" : uv < 11 ? "very high" : "extreme"
    }

    // WMO weather code -> the bar's glyph names
    function iconFor(code, day) {
        if (code === 0) return day ? "clear_day" : "clear_night"
        if (code === 1 || code === 2) return day ? "partly_cloudy_day" : "cloud"
        if (code === 3) return "cloud"
        if (code === 45 || code === 48) return "foggy"
        if (code >= 95) return "thunderstorm"
        if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "snowing"
        if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) return "rainy"
        return "cloud"
    }
    function compass(deg) {
        const d = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        return d[Math.round(((deg % 360) + 360) % 360 / 22.5) % 16]
    }

    function mapResponse(j) {
        const c = j.current ?? {}
        const u = j.current_units ?? {}
        const d = j.daily ?? {}
        const uscs = root.useUSCS
        const deg = uscs ? "°F" : "°C"
        const visKm = (c.visibility ?? 0) / 1000
        const hhmm = (s) => (s ?? "").slice(11, 16) || "--:--"
        return {
            city: root.place?.name ?? "",
            temp: Math.round(c.temperature_2m) + deg,
            tempFeelsLike: Math.round(c.apparent_temperature) + deg,
            icon: root.iconFor(c.weather_code, c.is_day === 1),
            kind: root.kindFor(c.weather_code, c.is_day === 1),
            what: root.wmoWords[c.weather_code] ?? "",
            uvWord: root.uvWord(Math.round(c.uv_index ?? 0)),
            uv: String(Math.round(c.uv_index ?? 0)),
            windDir: root.compass(c.wind_direction_10m ?? 0),
            wind: Math.round(c.wind_speed_10m) + " " + (u.wind_speed_10m ?? "km/h"),
            precip: (c.precipitation ?? 0) + " " + (u.precipitation ?? "mm"),
            humidity: Math.round(c.relative_humidity_2m) + "%",
            visib: uscs ? (visKm / 1.609).toFixed(1) + " mi" : visKm.toFixed(1) + " km",
            press: uscs ? (c.pressure_msl * 0.02953).toFixed(2) + " inHg" : Math.round(c.pressure_msl) + " hPa",
            sunrise: hhmm(d.sunrise?.[0]),
            sunset: hhmm(d.sunset?.[0])
        }
    }
}
