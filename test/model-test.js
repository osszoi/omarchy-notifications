// node test/model-test.js
var assert = require("assert")
var M = require("../Model.js")

var passed = 0
function test(name, fn) {
  try {
    fn()
    passed++
  } catch (error) {
    console.error("FAIL " + name + "\n  " + error.message)
    process.exitCode = 1
  }
}

test("defaults come back for empty or broken settings", function() {
  assert.deepStrictEqual(M.parseSettingsText(""), M.normalizeSettings({}))
  assert.deepStrictEqual(M.parseSettingsText("{nope"), M.normalizeSettings({}))
  var s = M.normalizeSettings({})
  assert.strictEqual(s.style, "glass")
  assert.strictEqual(s.timer, "bar")
  assert.strictEqual(s.silenceFullscreen, false)
  assert.strictEqual(s.dndSchedule.enabled, false)
  assert.strictEqual(s.glassOpacity, 97)
  assert.strictEqual(s.groupByApp, undefined)
})

test("settings are clamped and filtered", function() {
  var s = M.normalizeSettings({
    hideAfter: 999, maxOnScreen: 0, timer: "spinner",
    footerActions: ["dismiss", "bogus", "open"], position: "middle",
    dndSchedule: { enabled: true, from: "25:00", to: "07:30" },
    rules: [{ app: "Slack", mode: "mute" }, { app: "slack", mode: "center" }, { mode: "center" }]
  })
  assert.strictEqual(s.hideAfter, 60)
  assert.strictEqual(s.maxOnScreen, 1)
  assert.strictEqual(s.timer, "bar")
  assert.deepStrictEqual(s.footerActions, ["open", "dismiss"])
  assert.strictEqual(s.position, "top-right")
  assert.deepStrictEqual(s.dndSchedule, { enabled: true, from: "23:00", to: "07:30" })
  assert.strictEqual(s.rules.length, 1)
  assert.strictEqual(s.rules[0].app, "slack")
  assert.strictEqual(s.rules[0].mode, "mute")
})

test("card width, padding and text size default to today's look and clamp", function() {
  var d = M.normalizeSettings({})
  assert.deepStrictEqual([d.cardWidth, d.padding, d.textSize], [513, 30, 2])
  var c = M.normalizeSettings({ cardWidth: 2000, padding: 1, textSize: -9 })
  assert.deepStrictEqual([c.cardWidth, c.padding, c.textSize], [800, 8, -4])
  assert.strictEqual(M.normalizeSettings({ cardWidth: "wide" }).cardWidth, 513)
})

test("style is glass or omarchy, old footer style migrates", function() {
  var old = M.normalizeSettings({ style: "footer" })
  assert.strictEqual(old.style, "glass")
  assert.strictEqual(old.footer, true)
  var om = M.normalizeSettings({ style: "omarchy" })
  assert.strictEqual(om.style, "omarchy")
  assert.strictEqual(om.footer, false)
  assert.strictEqual(M.normalizeSettings({ style: "omarchy", footer: true }).footer, true)
  assert.strictEqual(M.normalizeSettings({ style: "neon" }).style, "glass")
})

test("serialize round-trips", function() {
  var s = M.normalizeSettings({ timer: "ring", position: "bottom-left" })
  assert.deepStrictEqual(M.parseSettingsText(M.serializeSettings(s)), s)
})

test("schedule window wraps midnight", function() {
  assert.strictEqual(M.inWindow(23 * 60 + 30, "23:00", "08:00"), true)
  assert.strictEqual(M.inWindow(7 * 60 + 59, "23:00", "08:00"), true)
  assert.strictEqual(M.inWindow(8 * 60, "23:00", "08:00"), false)
  assert.strictEqual(M.inWindow(12 * 60, "23:00", "08:00"), false)
  assert.strictEqual(M.inWindow(13 * 60, "12:00", "14:00"), true)
  assert.strictEqual(M.inWindow(13 * 60, "12:00", "12:00"), false)
})

test("identity: a site for browser rows, the app otherwise", function() {
  var web = { app: "Google Chrome", source: "app.slack.com", groupKey: "web:app.slack.com" }
  assert.deepStrictEqual(M.identity(web, {}), { key: "web:app.slack.com", label: "app.slack.com", host: "app.slack.com", icon: "" })
  var known = M.identity(web, { "app.slack.com": { name: "Slack", icon: "slack" } })
  assert.strictEqual(known.label, "Slack")
  assert.strictEqual(known.icon, "slack")
  assert.deepStrictEqual(M.identity({ app: "Google Chrome", groupKey: "app:google-chrome" }, {}),
                         { key: "app:google-chrome", label: "Chrome", host: "", icon: "" })
  var action = M.identity({ app: "omarchy-action", groupKey: "toast:n123" }, {})
  assert.strictEqual(action.key, "app:omarchy-action")
  assert.strictEqual(action.label, "Omarchy")
  assert.strictEqual(M.identity({ app: "kitty", groupKey: "app:kitty" }, {}).label, "Kitty")
})

test("rules match on identity keys", function() {
  var s = M.normalizeSettings({ rules: [{ app: "web:app.slack.com", mode: "center" }] })
  var key = M.identity({ app: "Google Chrome", groupKey: "web:app.slack.com" }, {}).key
  assert.strictEqual(M.ruleFor(s.rules, key).mode, "center")
  assert.strictEqual(M.ruleFor(s.rules, "app:kitty"), null)
})

test("durations follow hide after, critical and the sender's ask", function() {
  var cfg = M.normalizeSettings({ hideAfter: 4 })
  assert.strictEqual(M.durationFor(cfg, 1, 0, false), 4000)
  assert.strictEqual(M.durationFor(cfg, 0, 0, false), 4000)
  assert.strictEqual(M.durationFor(cfg, 1, 10000, false), 10000)
  assert.strictEqual(M.durationFor(cfg, 1, 999999, false), 120000)
  assert.strictEqual(M.durationFor(cfg, 2, 0, false), 0)
  assert.strictEqual(M.durationFor(M.normalizeSettings({ hideAfter: 4, critical: "auto" }), 2, 0, false), 8000)
  assert.strictEqual(M.durationFor(cfg, 1, 0, true), 0)
})

test("groups keep newest-first order", function() {
  var rows = [{ appKey: "slack" }, { appKey: "kitty" }, { appKey: "slack" }, { appKey: "zen" }]
  var g = M.groupRows(rows, true)
  assert.deepStrictEqual(g.map(function(x) { return x.key }), ["slack", "kitty", "zen"])
  assert.deepStrictEqual(g[0].indices, [0, 2])
  var flat = M.groupRows(rows, false)
  assert.strictEqual(flat.length, 4)
})

test("collapsed deck stacks slivers behind the front card", function() {
  var rows = [{ appKey: "slack" }, { appKey: "slack" }, { appKey: "slack" }, { appKey: "slack" }, { appKey: "kitty" }]
  var out = M.layout({ rows: rows, heights: [80, 120, 60, 60, 50], groupByApp: true, gap: 10, sliver: 8 })
  assert.strictEqual(out.cards[0].y, 0)
  assert.strictEqual(out.cards[1].y, 8)
  assert.strictEqual(out.cards[2].y, 16)
  assert.strictEqual(out.cards[3].visible, false)
  assert.strictEqual(out.cards[1].h, 80)
  assert.strictEqual(out.cards[4].y, 80 + 16 + 10)
  assert.strictEqual(out.height, 80 + 16 + 10 + 50)
})

test("expanded deck lists every card under a header", function() {
  var rows = [{ appKey: "slack", appLabel: "Slack" }, { appKey: "slack", appLabel: "Slack" }, { appKey: "kitty" }]
  var out = M.layout({ rows: rows, heights: [80, 60, 50], groupByApp: true, expanded: { slack: true },
                       gap: 10, sliver: 8, headerHeight: 32 })
  assert.deepStrictEqual(out.headers, [{ key: "slack", label: "Slack", count: 2, y: 0 }])
  assert.strictEqual(out.cards[0].y, 42)
  assert.strictEqual(out.cards[1].y, 132)
  assert.strictEqual(out.cards[2].y, 202)
})

test("groups past the limit fold into the overflow pill", function() {
  var rows = [{ appKey: "a" }, { appKey: "b" }, { appKey: "c" }, { appKey: "c" }]
  var out = M.layout({ rows: rows, heights: [50, 50, 50, 50], groupByApp: true, maxGroups: 2,
                       gap: 10, sliver: 8, overflowHeight: 28 })
  assert.strictEqual(out.cards[2].visible, false)
  assert.strictEqual(out.cards[3].visible, false)
  assert.deepStrictEqual(out.overflow, { y: 120, count: 2 })
  assert.strictEqual(out.height, 148)
})

test("relative times", function() {
  var now = new Date(2026, 9, 13, 20, 0, 0).getTime()
  assert.strictEqual(M.relativeTime(now - 10000, now), "now")
  assert.strictEqual(M.relativeTime(now - 5 * 60000, now), "5m")
  assert.strictEqual(M.relativeTime(now - 3 * 3600000, now), "3h")
  assert.strictEqual(M.relativeTime(new Date(2026, 9, 12, 21, 0).getTime(), now), "yesterday")
  assert.strictEqual(M.dayLabel(now - 1000, now), "Today")
})

test("chords need a modifier and a nameable key", function() {
  assert.strictEqual(M.chordFromKey(0x10000000, 0x4e), "SUPER + N")
  assert.strictEqual(M.chordFromKey(0x10000000 | 0x02000000, 0x2c), "SUPER + SHIFT + comma")
  assert.strictEqual(M.chordFromKey(0x14000000, 0x01000031), "SUPER + CTRL + F2")
  assert.strictEqual(M.chordFromKey(0, 0x4e), "")
  assert.strictEqual(M.chordFromKey(0x10000000, 0x01000022), "")
  assert.deepStrictEqual(M.chordParts("SUPER + SHIFT + N"), ["SUPER", "SHIFT", "N"])
})

test("unread: once per key, after last seen, ephemeral senders skipped", function() {
  var rows = [
    { key: "a", ts: 20, app: "Slack", urgency: 1 },
    { key: "a", ts: 20, app: "Slack", urgency: 1 },
    { key: "b", ts: 5, app: "Slack", urgency: 2 },
    { key: "c", ts: 30, app: "notify-send", urgency: 2 },
    { key: "d", ts: 40, app: "kitty", urgency: 2, transient: true },
    { key: "e", ts: 50, app: "Battery", urgency: 2 }
  ]
  assert.deepStrictEqual(M.unread(rows, 10000), { count: 2, critical: true })
  assert.deepStrictEqual(M.unread(rows.slice(0, 2), 10000), { count: 1, critical: false })
  assert.deepStrictEqual(M.unread([], 0), { count: 0, critical: false })
})

test("positions: edges, alignment and the bottom flip", function() {
  assert.deepStrictEqual(M.edges("top-center"), { bottom: false, align: "center" })
  assert.deepStrictEqual(M.edges("bottom-left"), { bottom: true, align: "left" })
  assert.deepStrictEqual(M.edges("nowhere"), { bottom: false, align: "right" })
  assert.strictEqual(M.alignX("left", 1000, 400, 12), 12)
  assert.strictEqual(M.alignX("center", 1000, 400, 12), 300)
  assert.strictEqual(M.alignX("right", 1000, 400, 12), 588)
  assert.strictEqual(M.flipY(false, 10, 50, 300), 10)
  assert.strictEqual(M.flipY(true, 0, 50, 300), 250)
  assert.strictEqual(M.flipY(true, 250, 50, 300), 0)
})

console.log(passed + " passed")
