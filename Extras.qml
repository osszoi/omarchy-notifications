// Everything eduardo.notifications adds on top of the stock 4.6 daemon in
// Service.qml: settings, the center behind the bell, per-app rules, snooze,
// the DND schedule, web app names/icons, images kept in history, positions
// and the upstream watcher. Service.qml only calls in here from a few hooks.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons

import "components"
import "Model.js" as Model
import "Store.js" as Store
import "Security.js" as Security
import "Markup.js" as Markup
import "Layout.js" as Layout
import "Delivery.js" as Delivery

Item {
  id: extras

  property var service: null

  readonly property string home: Quickshell.env("HOME")
  readonly property string pluginDir: String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/+$/, "")
  readonly property string ownDir: home + "/.local/state/omarchy/eduardo-notifications"
  readonly property string imagesDir: ownDir + "/images"
  readonly property string statePath: ownDir + "/state.json"
  readonly property string legacyStatePath: home + "/.local/state/omarchy/notifications.json"
  readonly property string cfgPath: home + "/.config/omarchy/notifications.json"
  readonly property string faviconDir: home + "/.cache/eduardo-notifications/favicons/"
  readonly property string stockDir: "/usr/share/omarchy/shell/plugins/notifications"

  property var cfg: Model.normalizeSettings({})
  property bool cfgLoaded: false

  readonly property var placement: Model.edges(cfg.position)
  readonly property bool atBottom: placement.bottom
  readonly property string align: placement.align

  Theme {
    id: glassTheme
    style: extras.cfg.style
    glassOpacity: extras.cfg.glassOpacity / 100
  }
  readonly property alias theme: glassTheme
  // glass cards carry more padding and bigger text, so they get more room
  readonly property real widthScale: cfg.style === "glass" ? 1.35 : 1

  FileView {
    id: cfgFile
    path: extras.cfgPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: extras.adoptSettings(Model.parseSettingsText(text()))
    onLoadFailed: extras.adoptSettings(Model.normalizeSettings({}))
  }

  Timer {
    id: cfgSaveTimer
    interval: 250
    onTriggered: cfgFile.setText(Model.serializeSettings(extras.cfg))
  }

  function adoptSettings(next) {
    var hyprChanged = cfgLoaded && next.blur !== cfg.blur
    cfg = next
    cfgLoaded = true
    if (hyprChanged) applyHypr(cfg.shortcut, true)
  }

  function updateSettings(patch) {
    var next = {}
    for (var k in cfg) next[k] = cfg[k]
    for (var p in patch) next[p] = patch[p]
    var normalized = Model.normalizeSettings(next)
    var blurChanged = normalized.blur !== cfg.blur
    cfg = normalized
    cfgSaveTimer.restart()
    if (blurChanged) applyHypr(cfg.shortcut, true)
    if (patch.rules !== undefined || patch.siteIcons !== undefined) redecorate()
  }

  function setRule(key, label, patch) {
    var rules = cfg.rules.slice()
    var found = -1
    for (var i = 0; i < rules.length; i++) if (rules[i].app === key) found = i
    var rule = found >= 0 ? Object.assign({}, rules[found]) : { app: key, label: label, mode: "normal", hideBody: false }
    for (var p in patch) rule[p] = patch[p]
    if (found >= 0) rules[found] = rule
    else rules.push(rule)
    rules = rules.filter(function(r) { return r.mode !== "normal" || r.hideBody })
    updateSettings({ rules: rules })
  }


  property string shortcutStatus: ""
  property bool shortcutConflict: false
  property string pendingShortcut: ""

  function applyShortcut(chord, force) {
    if (!chord) return
    pendingShortcut = chord
    shortcutStatus = "checking…"
    shortcutConflict = false
    applyHypr(chord, force)
  }

  function applyHypr(chord, force) {
    var argv = [pluginDir + "/bin/eduardo-notifications-hypr", "apply", "--shortcut", chord, "--blur", cfg.blur ? "1" : "0"]
    if (force) argv.push("--force")
    hyprProc.command = argv
    hyprProc.running = true
  }

  Process {
    id: hyprProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: extras.hyprDone(text)
    }
  }

  function hyprDone(raw) {
    var res = {}
    try { res = JSON.parse(String(raw || "").trim() || "{}") } catch (e) { res = { ok: false, error: "helper failed" } }
    if (res.ok) {
      shortcutStatus = ""
      shortcutConflict = false
      if (res.shortcut && res.shortcut !== cfg.shortcut) updateSettings({ shortcut: res.shortcut })
    } else if (res.conflict) {
      shortcutStatus = "used by: " + res.conflict
      shortcutConflict = true
    } else {
      shortcutStatus = res.error || "couldn't apply"
      shortcutConflict = false
    }
  }


  property var scheduleState: null

  Timer {
    interval: 30000
    repeat: true
    triggeredOnStart: true
    running: extras.cfgLoaded && extras.cfg.dndSchedule.enabled
    onRunningChanged: if (!running) extras.scheduleState = null
    onTriggered: {
      var d = new Date()
      var inside = Model.inWindow(d.getHours() * 60 + d.getMinutes(), extras.cfg.dndSchedule.from, extras.cfg.dndSchedule.to)
      if (extras.scheduleState !== inside && (extras.scheduleState !== null || inside)) extras.service.setDoNotDisturb(inside)
      extras.scheduleState = inside
    }
  }


  readonly property bool doNotDisturb: service ? service.doNotDisturb : false
  function setDoNotDisturb(value) { service.setDoNotDisturb(value) }


  function displayFor(name) {
    if (cfg.monitor === "primary" && Quickshell.screens.length > 0) return String(Quickshell.screens[0].name)
    return name
  }

  function margins(barPosition, thickness, gap) {
    var edge = Number(gap) || 0
    var bar = Number(thickness) || 0
    return {
      top: (barPosition === "top" ? bar : 0) + edge,
      right: (barPosition === "right" ? bar : 0) + edge,
      bottom: (barPosition === "bottom" ? bar : 0) + edge,
      left: (barPosition === "left" ? bar : 0) + edge
    }
  }

  function durationFor(urgency, requested) {
    return Model.durationFor(cfg, urgency, requested, false)
  }

  function ruleOf(row) {
    return Model.ruleFor(cfg.rules, Model.identity(row, webapps).key)
  }

  // "muted" never reaches history; center-only goes there like DND does
  function quietReason(row, stockReason) {
    if (Delivery.bypassesQuiet(row)) return stockReason
    var rule = ruleOf(row)
    if (rule && rule.mode === "mute") return "muted"
    if (rule && rule.mode === "center") return stockReason || "silenced"
    return stockReason
  }

  function labelFor(row) {
    var _ = webapps
    return Model.identity(row, webapps).label
  }

  function hidesText(row) {
    var rule = ruleOf(row)
    return !!(rule && rule.hideBody)
  }

  function arrived(row) {
    var ident = Model.identity(row, webapps)
    if (cfg.siteIcons && ident.host && !ident.icon) ensureFavicon(ident.host)
    var src = Security.localImagePath(row.image)
    if (src && src.indexOf(imagesDir + "/") !== 0) copyImage(src, imagesDir + "/" + row.key)
  }

  // stock drops images from history, ours keeps a copy made when it arrived
  function keepImage(entry) {
    var src = Security.localImagePath(entry.image)
    if (src && src.indexOf(imagesDir + "/") !== 0) entry.image = imagesDir + "/" + entry.key
    return entry
  }

  // only the first maxOnScreen decks get laid out, the rest wait hidden and paused
  function onScreen(rows) {
    var decks = []
    var out = []
    for (var i = 0; i < rows.length; i++) {
      var key = Layout.groupKeyFor(rows[i])
      if (decks.indexOf(key) < 0) {
        if (decks.length >= cfg.maxOnScreen) continue
        decks.push(key)
      }
      out.push(rows[i])
    }
    return out
  }

  property int deckRevision: 0
  Connections {
    target: extras.service ? extras.service.toastModel : null
    function onCountChanged() { extras.deckRevision++ }
  }

  readonly property int overflowCount: {
    var _ = deckRevision
    if (!service) return 0
    var placed = service.layout.placements
    var m = service.toastModel
    var n = 0
    for (var i = 0; i < m.count; i++) {
      var key = m.get(i).key
      if (!placed[key] && !service.leaving[key]) n++
    }
    return n
  }
  readonly property int overflowHeight: overflowCount > 0 ? Style.space(30) : 0

  function cardX(deckWidth, width) {
    return Model.alignX(align, deckWidth, width, 0)
  }

  function cardY(y, height, deckHeight) {
    return Model.flipY(atBottom, y, height, deckHeight)
  }

  function clipperX(surfaceWidth, width) {
    return Model.alignX(align, surfaceWidth, width, 0)
  }

  function sideMargin(m) {
    return align === "left" ? m.left : align === "right" ? m.right : 0
  }


  property var webapps: ({})
  property var faviconState: ({})
  property var faviconRev: ({})
  property var faviconQueue: []

  Process {
    id: webappsProc
    command: [extras.pluginDir + "/bin/eduardo-notifications-webapps"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { extras.webapps = JSON.parse(text || "{}") } catch (e) { extras.webapps = {} }
        extras.redecorate()
      }
    }
  }

  function iconUrl(icon) {
    var value = String(icon || "")
    if (!value) return ""
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    return Quickshell.iconPath(value, true) || ""
  }

  function siteIconFor(row) {
    var _ = faviconRev
    if (!cfg.siteIcons) return ""
    var ident = Model.identity(row, webapps)
    if (!ident.host) return ""
    if (ident.icon) return iconUrl(ident.icon)
    if (faviconState[ident.host] !== "done") return ""
    var rev = faviconRev[ident.host]
    return "file://" + faviconDir + ident.host + ".png" + (rev ? "?v=" + rev : "")
  }

  function ensureFavicon(host) {
    if (faviconState[host]) return
    faviconState[host] = "pending"
    faviconQueue = faviconQueue.concat([host])
    nextFavicon()
  }

  function nextFavicon() {
    if (faviconProc.running || faviconQueue.length === 0) return
    var host = faviconQueue[0]
    faviconQueue = faviconQueue.slice(1)
    faviconProc.host = host
    faviconProc.command = [pluginDir + "/bin/eduardo-notifications-favicon", host, faviconDir + host + ".png"]
    faviconProc.running = true
  }

  Process {
    id: faviconProc
    property string host: ""
    running: false
    onExited: function(exitCode) {
      var host = faviconProc.host
      var states = {}
      for (var k in extras.faviconState) states[k] = extras.faviconState[k]
      states[host] = exitCode === 0 ? "done" : "failed"
      extras.faviconState = states
      if (exitCode === 0) {
        var revs = {}
        for (var r in extras.faviconRev) revs[r] = extras.faviconRev[r]
        revs[host] = Date.now()
        extras.faviconRev = revs
      }
      extras.redecorate()
      extras.nextFavicon()
    }
  }

  // favicons already on disk from an earlier session count as done
  Process {
    id: faviconScan
    command: ["bash", "-c", "mkdir -p \"$1\" && cd \"$1\" && ls -1 -- *.png 2>/dev/null", "--", extras.faviconDir]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var states = {}
        var names = String(text || "").split("\n")
        for (var i = 0; i < names.length; i++)
          if (/\.png$/.test(names[i])) states[names[i].replace(/\.png$/, "")] = "done"
        for (var k in extras.faviconState) states[k] = extras.faviconState[k]
        extras.faviconState = states
        extras.redecorate()
      }
    }
  }


  readonly property string copyImagesScript:
    "mkdir -p -- \"$1\" || exit 0\n" +
    "shift\n" +
    "while (( $# >= 2 )); do\n" +
    "  if [[ -f $1 ]] && timeout 5 head -c 5242881 -- \"$1\" > \"$2.tmp\" 2>/dev/null &&\n" +
    "     (( $(stat -c%s -- \"$2.tmp\") <= 5242880 )); then mv -f -- \"$2.tmp\" \"$2\"; else rm -f -- \"$2.tmp\"; fi\n" +
    "  shift 2\n" +
    "done\n"

  property var copyQueue: []

  function copyImage(from, to) {
    copyQueue = copyQueue.concat([from, to])
    if (!copyProc.running) runCopies()
  }

  function runCopies() {
    if (copyQueue.length === 0) return
    copyProc.command = ["bash", "-c", copyImagesScript, "--", imagesDir].concat(copyQueue)
    copyQueue = []
    copyProc.running = true
  }

  Process {
    id: copyProc
    running: false
    onExited: extras.runCopies()
  }

  // copies nothing in history, on screen or snoozed points at anymore
  function sweepImages() {
    var keep = []
    var lists = [service.historyEntries || [], service.liveEntries || []]
    for (var l = 0; l < lists.length; l++)
      for (var i = 0; i < lists[l].length; i++) keep.push(String(lists[l][i].key))
    for (var s = 0; s < snoozed.length; s++) keep.push(String(snoozed[s].entry.key))
    var m = service.toastModel
    for (var t = 0; t < m.count; t++) keep.push(String(m.get(t).key))
    sweepProc.command = ["bash", "-c",
      "cd -- \"$1\" 2>/dev/null || exit 0\n" +
      "shift\n" +
      "declare -A keep\n" +
      "for k in \"$@\"; do keep[$k]=1; done\n" +
      "for f in *; do [[ -f $f && -z ${keep[$f]:-} ]] && rm -f -- \"$f\"; done\n",
      "--", imagesDir].concat(keep)
    sweepProc.running = true
  }

  Process { id: sweepProc; running: false }

  Timer {
    interval: 600000
    repeat: true
    triggeredOnStart: true
    running: extras.service && extras.service.historyLoaded && extras.service.liveLoaded
    onTriggered: extras.sweepImages()
  }


  property var snoozed: []

  function snooze(key) {
    var at = service.rowIndexFor(key)
    if (at < 0) return
    var entry = Store.persistable(service.toastModel.get(at))
    snoozed = snoozed.concat([{ entry: entry, at: Date.now() + cfg.snoozeMinutes * 60000 }])
    service.closeToast(key, "snoozed")
  }

  // the 4.6.1 dismiss-by-summary fix, for cards still waiting to come back
  function dropSnoozed(summary) {
    var needle = String(summary || "")
    if (!needle) return false
    var keep = snoozed.filter(function(s) { return String(s.entry.summary || "").indexOf(needle) === -1 })
    var hit = keep.length !== snoozed.length
    snoozed = keep
    return hit
  }

  Timer {
    interval: 15000
    repeat: true
    running: extras.snoozed.length > 0
    onTriggered: {
      var t = Date.now()
      var keep = []
      var due = []
      for (var i = 0; i < extras.snoozed.length; i++) {
        if (extras.snoozed[i].at > t) keep.push(extras.snoozed[i])
        else due.push(extras.snoozed[i].entry)
      }
      extras.snoozed = keep
      if (due.length) extras.service.restoreRows(due, true)
    }
  }


  readonly property var footerLabels: ({ app: "App", open: "Open", snooze: "Snooze", dismiss: "Dismiss" })
  readonly property var footerDeeds: {
    if (!cfg.footer) return []
    return cfg.footerActions.map(function(which) {
      return { kind: "footer", value: which, label: extras.footerLabels[which] || which }
    })
  }

  function footer(key, which) {
    if (which === "open") service.activate(key)
    else if (which === "snooze") snooze(key)
    else if (which === "dismiss") service.closeToast(key, "dismissed")
    else if (which === "app") {
      var at = service.rowIndexFor(key)
      if (at >= 0) focusApp(service.toastModel.get(at))
      service.closeToast(key, "activated")
    }
  }

  function focusApp(row) {
    var win = service.windowForPid(row.senderPid) || service.windowForSource(row.source)
    if (win) service.focusWindow(win)
    else if (String(row.app || "")) Util.execArgv(["omarchy-hyprland-focus-app", String(row.app)])
  }

  // same chain as stock activate(), for history rows that have no card on screen
  function activateStored(row) {
    var argv = Security.parseExecArgv(row.execArgv)
    if (argv) {
      Util.execArgv(argv)
      return
    }
    var win = service.windowForPid(row.senderPid) || service.windowForSource(row.source)
    if (win) service.focusWindow(win)
    else if (Markup.hostname(row.source))
      Security.openExternalUrl("https://" + Markup.hostname(row.source) + "/")
    else if (String(row.link || "")) Security.openExternalUrl(String(row.link))
    else if (String(row.app || "")) Util.execArgv(["omarchy-hyprland-focus-app", String(row.app)])
  }


  property double lastSeen: 0
  property string upstreamAck: ""
  property bool stateLoaded: false

  readonly property var unreadState: {
    var _ = deckRevision
    if (!service) return { count: 0, critical: false }
    var rows = []
    var m = service.toastModel
    for (var i = 0; i < m.count; i++) rows.push(m.get(i))
    return Model.unread(rows.concat(service.historyEntries || []), lastSeen)
  }
  readonly property int unread: centerOpen ? 0 : unreadState.count
  readonly property bool unreadCritical: !centerOpen && unreadState.critical

  property bool dirReady: false

  Process {
    id: dirProc
    command: ["mkdir", "-p", "--", extras.imagesDir]
    running: false
    onExited: extras.dirReady = true
  }

  FileView {
    id: stateFile
    path: extras.dirReady ? extras.statePath : ""
    atomicWrites: true
    printErrors: false
    onLoaded: extras.loadState(text(), false)
    onLoadFailed: legacyState.path = extras.legacyStatePath
  }

  // 4.0-era state lived in notifications.json next to stock's folder
  FileView {
    id: legacyState
    path: ""
    printErrors: false
    onLoaded: extras.loadState(text(), true)
    onLoadFailed: extras.loadState("", true)
  }

  function loadState(raw, legacy) {
    if (stateLoaded) return
    var s = {}
    try { s = JSON.parse(String(raw || "").trim() || "{}") } catch (e) { s = {} }
    lastSeen = Number(s.lastSeen || 0) || Date.now()
    upstreamAck = String(s.upstreamAck || "")
    if (legacy && s.dnd === true) service.setDoNotDisturb(true)
    stateLoaded = true
    if (legacy || !(Number(s.lastSeen) > 0)) saveState()
    upstreamProc.running = true
  }

  function saveState() {
    if (!stateLoaded) return
    stateSaveTimer.restart()
  }

  Timer {
    id: stateSaveTimer
    interval: 200
    onTriggered: stateFile.setText(JSON.stringify({ lastSeen: extras.lastSeen, upstreamAck: extras.upstreamAck }, null, 2) + "\n")
  }


  property string upstreamVersion: ""

  FileView {
    path: extras.pluginDir + "/upstream.version"
    printErrors: false
    onLoaded: extras.upstreamVersion = String(text() || "").trim()
  }

  Process {
    id: upstreamProc
    running: false
    command: ["bash", "-c",
      "[[ -d $2 ]] || exit 0\n" +
      "diff -rq -- \"$1/upstream\" \"$2\" >/dev/null 2>&1 && { echo same; exit 0; }\n" +
      "cd -- \"$2\" && find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16",
      "--", extras.pluginDir, extras.stockDir]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: extras.upstreamChecked(String(text || "").trim())
    }
  }

  function upstreamChecked(result) {
    if (!result || result === "same" || result === upstreamAck) return
    upstreamAck = result
    saveState()
    notifyProc.command = ["omarchy-notification-send", "--sticky", "-g", "\u{f0d9b}",
      "omarchy.notifications changed in this update",
      "eduardo.notifications is based on omarchy " + (upstreamVersion || "?") + ". Click to see what changed upstream.",
      "--exec", "omarchy-launch-floating-terminal-with-presentation", pluginDir + "/bin/eduardo-notifications-upstream-diff"]
    notifyProc.running = true
  }

  Process { id: notifyProc; running: false }


  property bool centerOpen: false
  property string centerScreenName: ""
  property var centerExpanded: ({})
  property var knownApps: []
  property int centerCount: 0
  property real centerProgress: centerOpen ? 1 : 0
  readonly property bool centerVisible: centerOpen || centerProgress > 0.001
  property double now: Date.now()

  Behavior on centerProgress {
    NumberAnimation {
      duration: Style.duration(extras.centerOpen ? 220 : 140)
      easing.type: extras.centerOpen ? Easing.OutCubic : Easing.InCubic
    }
  }

  Timer {
    interval: 30000
    repeat: true
    running: extras.centerOpen
    onTriggered: extras.now = Date.now()
  }

  readonly property alias centerModel: centerModel
  ListModel { id: centerModel }

  Connections {
    target: centerModel
    function onCountChanged() { extras.recountCenter() }
    function onDataChanged() { extras.recountCenter() }
  }

  function recountCenter() {
    var n = 0
    for (var i = 0; i < centerModel.count; i++) if (!centerModel.get(i).leaving) n++
    centerCount = n
  }

  signal settingsRequested()

  function openCenter() {
    if (centerOpen) return
    centerScreenName = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
    now = Date.now()
    lastSeen = Date.now()
    saveState()
    centerOpen = true
    refreshCenter()
  }

  function closeCenter() {
    centerOpen = false
  }

  function toggleCenter() {
    if (centerOpen) closeCenter()
    else openCenter()
  }

  function openSettings() {
    openCenter()
    settingsRequested()
  }

  property bool refreshQueued: false

  function refreshCenter() {
    if (refreshQueued) return
    refreshQueued = true
    Qt.callLater(buildCenter)
  }

  Connections {
    target: extras.service
    function onHistoryEntriesChanged() { if (extras.centerOpen) extras.refreshCenter() }
  }

  onDeckRevisionChanged: if (centerOpen) refreshCenter()

  function decorate(row, live) {
    var ident = Model.identity(row, webapps)
    row.duration = 0
    row.appKey = ident.key
    row.appLabel = ident.label
    row.siteIcon = siteIconFor(row)
    row.live = live
    row.leaving = false
    return row
  }

  function buildCenter() {
    refreshQueued = false
    if (!service) return
    var rows = []
    var seen = {}
    var m = service.toastModel
    for (var i = 0; i < m.count; i++) {
      var t = m.get(i)
      if (service.leaving[t.key] || seen[t.key]) continue
      seen[t.key] = true
      var live = Store.normalise(t)
      live.image = String(t.image || "")
      rows.push(decorate(live, true))
    }
    var history = service.currentHistory()
    for (var h = 0; h < history.length; h++) {
      if (seen[history[h].key]) continue
      var row = Store.restored(history[h])
      if (!row) continue
      seen[row.key] = true
      rows.push(decorate(row, false))
    }
    rows.sort(function(a, b) { return b.ts - a.ts })

    var want = {}
    for (var w = 0; w < rows.length; w++) want[rows[w].key] = true
    for (var r = centerModel.count - 1; r >= 0; r--) {
      var cur = centerModel.get(r)
      if (cur.leaving || !want[cur.key]) centerModel.remove(r)
    }
    for (var j = 0; j < rows.length; j++) {
      var at = indexOfKey(rows[j].key)
      if (at === j) {
        if (centerModel.get(j).live !== rows[j].live) centerModel.setProperty(j, "live", rows[j].live)
        continue
      }
      if (at > j) centerModel.move(at, j, 1)
      else centerModel.insert(j, rows[j])
    }
    refreshKnownApps()
  }

  function indexOfKey(key) {
    for (var i = 0; i < centerModel.count; i++) if (centerModel.get(i).key === key) return i
    return -1
  }

  // names and icons can arrive after a row exists
  function redecorate() {
    for (var i = 0; i < centerModel.count; i++) {
      var row = centerModel.get(i)
      var ident = Model.identity(row, webapps)
      var icon = siteIconFor(row)
      if (row.appKey !== ident.key) centerModel.setProperty(i, "appKey", ident.key)
      if (row.appLabel !== ident.label) centerModel.setProperty(i, "appLabel", ident.label)
      if (row.siteIcon !== icon) centerModel.setProperty(i, "siteIcon", icon)
    }
    refreshKnownApps()
  }

  function refreshKnownApps() {
    var seen = {}
    var apps = []
    function add(key, label) {
      if (!key || seen[key]) return
      seen[key] = true
      apps.push({ key: key, label: label || key })
    }
    for (var i = 0; i < cfg.rules.length; i++) add(cfg.rules[i].app, cfg.rules[i].label)
    for (var k = 0; k < centerModel.count; k++) add(centerModel.get(k).appKey, centerModel.get(k).appLabel)
    var m = service ? service.toastModel : null
    for (var t = 0; m && t < m.count; t++) {
      var ident = Model.identity(m.get(t), webapps)
      add(ident.key, ident.label)
    }
    knownApps = apps
  }

  function forgetHistory(keys) {
    var drop = {}
    for (var i = 0; i < keys.length; i++) drop[keys[i]] = true
    service.historyEntries = service.historyEntries.filter(function(e) { return !drop[e.key] })
    service.saveSoon("history")
  }

  function leave(index) {
    if (index >= 0 && index < centerModel.count) centerModel.setProperty(index, "leaving", true)
    leaveTimer.restart()
  }

  Timer {
    id: leaveTimer
    interval: 180
    onTriggered: {
      for (var i = centerModel.count - 1; i >= 0; i--) if (centerModel.get(i).leaving) centerModel.remove(i)
    }
  }

  // a live card goes without a history entry, like a dismissed history row
  function discard(key) {
    if (service.rowIndexFor(key) >= 0) {
      service.storeDrop(key)
      service.closeToast(key, "dismissed")
    }
    forgetHistory([key])
  }

  function centerActivate(index) {
    var row = centerModel.get(index)
    if (!row || row.leaving) return
    var key = row.key
    if (row.live && service.rowIndexFor(key) >= 0) {
      service.storeDrop(key)
      service.activate(key)
    } else {
      activateStored(row)
    }
    forgetHistory([key])
    leave(index)
    closeCenter()
  }

  function centerDeed(index, deed) {
    var row = centerModel.get(index)
    if (!row || row.leaving) return
    var key = row.key
    var kind = String(deed.kind || "")
    var live = row.live && service.rowIndexFor(key) >= 0
    if (kind === "code") {
      service.copyCode(String(deed.value), key)
      return
    }
    if (kind === "exec") {
      if (live) {
        service.storeDrop(key)
        service.runExecAction(key, Number(deed.value))
      } else {
        var actions = Security.parseExecActions(row.execActions) || []
        var action = actions[Number(deed.value)]
        if (action) Util.execArgv(action.argv)
      }
    } else if (kind === "action" && live) {
      service.storeDrop(key)
      service.invokeAction(key, String(deed.value))
    } else {
      return
    }
    forgetHistory([key])
    leave(index)
    closeCenter()
  }

  function centerDismiss(index) {
    var row = centerModel.get(index)
    if (!row || row.leaving) return
    discard(row.key)
    leave(index)
  }

  function centerClearGroup(key) {
    var keys = []
    for (var i = centerModel.count - 1; i >= 0; i--) {
      var row = centerModel.get(i)
      if (row.leaving || row.appKey !== key) continue
      if (service.rowIndexFor(row.key) >= 0) {
        service.storeDrop(row.key)
        service.closeToast(row.key, "dismissed")
      }
      keys.push(row.key)
      centerModel.setProperty(i, "leaving", true)
    }
    forgetHistory(keys)
    leaveTimer.restart()
    centerToggleGroup(key)
  }

  function centerClearAll() {
    var m = service.toastModel
    var keys = []
    for (var i = 0; i < m.count; i++) keys.push(String(m.get(i).key))
    for (var k = 0; k < keys.length; k++) service.storeDrop(keys[k])
    service.clearAll("dismissed", true)
    service.historyEntries = []
    service.saveSoon("history")
    for (var c = 0; c < centerModel.count; c++) centerModel.setProperty(c, "leaving", true)
    leaveTimer.restart()
    centerExpanded = ({})
    snoozed = []
    Qt.callLater(sweepImages)
  }

  function centerToggleGroup(key) {
    var next = {}
    for (var k in centerExpanded) next[k] = centerExpanded[k]
    if (next[key]) delete next[key]
    else next[key] = true
    centerExpanded = next
  }

  function centerActions(key) {
    return service ? service.actionsOf(key, service.refsRevision) : []
  }


  readonly property int barThickness: service ? Delivery.barThickness(service.barRef, centerScreenName, service.defaultBarSize) : 0

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: centerWindow
      required property var modelData
      screen: modelData
      visible: extras.centerVisible && (!extras.centerScreenName || modelData.name === extras.centerScreenName)

      WlrLayershell.namespace: "eduardo-notifications-center"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: extras.centerOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"

      anchors { top: true; bottom: true; left: true; right: true }

      CenterView {
        id: centerView
        host: extras
        theme: glassTheme
        progress: extras.centerProgress
        topMargin: (extras.service && extras.service.barPosition === "top" ? extras.barThickness : 0) + Style.gapsOut
        rightMargin: (extras.service && extras.service.barPosition === "right" ? extras.barThickness : 0) + Style.gapsOut

        Connections {
          target: extras
          function onCenterOpenChanged() {
            if (extras.centerOpen) {
              centerView.view = "list"
              centerView.forceActiveFocus()
            }
          }
          function onSettingsRequested() { centerView.view = "settings" }
        }
      }
    }
  }


  Component.onCompleted: {
    dirProc.running = true
    webappsProc.running = true
    faviconScan.running = true
  }
}
