// node test/logic-test.js
var assert = require("assert")
var L = require("../NotificationLogic.js")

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

var file = "/home/u/Pictures/Screenshots/shot.png"
var open = ["xdg-open", file]
var edit = ["/usr/bin/omasnap", "--recent", "f6b1281a30fc4b67a7559f8a67ca5b3c", file]
var hints = {
  "omarchy-actions": JSON.stringify([{ label: "Abrir", argv: open }, { label: "Editar", argv: edit }]),
  "omarchy-exec-argv": JSON.stringify(open)
}

test("omasnap card click runs Edit, whatever the labels say", function() {
  assert.deepStrictEqual(JSON.parse(L.execArgvFromHints(hints, "omasnap")), edit)
  assert.deepStrictEqual(L.parseExecArgv(L.snapshotOf({ appName: "omasnap", hints: hints }).execArgv), edit)
})

test("other apps keep the sender's click", function() {
  assert.deepStrictEqual(JSON.parse(L.execArgvFromHints(hints, "omarchy-action")), open)
})

test("omasnap without a usable Edit falls back to the sender's click", function() {
  var openOnly = { "omarchy-actions": JSON.stringify([{ label: "Open", argv: open }]), "omarchy-exec-argv": JSON.stringify(open) }
  var broken = { "omarchy-actions": "{nope", "omarchy-exec-argv": JSON.stringify(open) }
  var noActions = { "omarchy-exec-argv": JSON.stringify(open) }
  assert.deepStrictEqual(JSON.parse(L.execArgvFromHints(openOnly, "omasnap")), open)
  assert.deepStrictEqual(JSON.parse(L.execArgvFromHints(broken, "omasnap")), open)
  assert.deepStrictEqual(JSON.parse(L.execArgvFromHints(noActions, "omasnap")), open)
  assert.strictEqual(L.execArgvFromHints({}, "omasnap"), "")
})

var run = ["omarchy-launch-editor", "/tmp/x"]

test("actions parse into label + argv, at most 3", function() {
  var four = [1, 2, 3, 4].map(function(n) { return { label: "A" + n, argv: ["echo", String(n)] } })
  assert.deepStrictEqual(L.parseActions(JSON.stringify(four)).map(function(a) { return a.label }), ["A1", "A2", "A3"])
  assert.deepStrictEqual(L.parseActions(JSON.stringify([{ label: "Edit", argv: run }])), [{ label: "Edit", argv: run }])
})

test("bad actions json gives no buttons", function() {
  assert.deepStrictEqual(L.parseActions("{nope"), [])
  assert.deepStrictEqual(L.parseActions(""), [])
  assert.deepStrictEqual(L.parseActions(undefined), [])
  assert.deepStrictEqual(L.parseActions(JSON.stringify({ label: "Edit", argv: run })), [])
  assert.deepStrictEqual(L.parseActions("null"), [])
  assert.strictEqual(L.normalizeActions("{nope"), "")
})

test("bad action entries are dropped one by one", function() {
  var mixed = [
    { label: "", argv: run },
    { label: "   ", argv: run },
    { label: 7, argv: run },
    { label: "Empty", argv: [] },
    { label: "Number", argv: ["echo", 1] },
    { label: "Dash", argv: ["-rf", "/"] },
    { label: "Blank program", argv: ["", "x"] },
    { label: "String argv", argv: "echo hi" },
    null,
    "Open"
  ]
  assert.deepStrictEqual(L.parseActions(JSON.stringify(mixed)), [])
  var some = [{ label: "", argv: run }, { label: "Ok", argv: run }, { label: "Dash", argv: ["-x"] }]
  assert.deepStrictEqual(L.parseActions(JSON.stringify(some)), [{ label: "Ok", argv: run }])
})

test("long labels are cut, not dropped, and kept as sent", function() {
  var long = new Array(60).join("x")
  var parsed = L.parseActions(JSON.stringify([{ label: long, argv: run }, { label: " Abrir ", argv: run }]))
  assert.strictEqual(parsed[0].label.length, 40)
  assert.strictEqual(parsed[1].label, " Abrir ")
})

test("actions come from the omarchy-actions hint", function() {
  assert.deepStrictEqual(JSON.parse(L.actionsFromHints(hints)), [{ label: "Abrir", argv: open }, { label: "Editar", argv: edit }])
  assert.strictEqual(L.actionsFromHints({}), "")
  assert.strictEqual(L.actionsFromHints(null), "")
  assert.strictEqual(L.actionsFromHints({ "omarchy-actions": "[]" }), "")
  var snap = L.snapshotOf({ appName: "omarchy-action", hints: hints })
  assert.deepStrictEqual(JSON.parse(snap.actions)[1].argv, edit)
})

test("sticky only for true or 1", function() {
  assert.strictEqual(L.stickyFromHints({ "omarchy-sticky": true }), true)
  assert.strictEqual(L.stickyFromHints({ "omarchy-sticky": 1 }), true)
  assert.strictEqual(L.stickyFromHints({ "omarchy-sticky": "true" }), false)
  assert.strictEqual(L.stickyFromHints({ "omarchy-sticky": false }), false)
  assert.strictEqual(L.stickyFromHints({}), false)
  assert.strictEqual(L.stickyFromHints(null), false)
  assert.strictEqual(L.snapshotOf({ hints: { "omarchy-sticky": true } }).sticky, true)
  assert.strictEqual(L.snapshotOf({ hints: {} }).sticky, false)
})

test("sticky popups never expire", function() {
  var old = { timestamp: 1000, sticky: true }
  assert.strictEqual(L.popupExpired(old, 5000, 1000000), false)
  assert.strictEqual(L.popupExpired({ timestamp: 1000, sticky: true, deadline: 2000 }, 5000, 1000000), false)
  assert.strictEqual(L.popupExpired({ timestamp: 1000 }, 5000, 1000000), true)
})

test("actions and sticky survive the popup file round trip", function() {
  var snap = L.snapshotOf({ id: 4, appName: "omarchy-action", summary: "Agent ready",
                            hints: { "omarchy-actions": hints["omarchy-actions"], "omarchy-sticky": true } }, 1234)
  var back = L.parsePopupFiles(L.serializePopup(snap, 1) + "\n", 1)[0]
  assert.strictEqual(back.sticky, true)
  assert.strictEqual(back.actions, snap.actions)
  var hist = L.historyRows(L.serializePopup(snap, 1), [], 1, 10)[0]
  assert.strictEqual(hist.sticky, true)
  assert.strictEqual(hist.actions, snap.actions)
  var plain = L.parsePopupFiles(L.serializePopup(L.snapshotOf({ id: 5, hints: {} }, 99), 1), 1)[0]
  assert.strictEqual(plain.sticky, false)
  assert.strictEqual(plain.actions, "")
})

test("tampered persisted actions are re-checked on read", function() {
  var raw = JSON.stringify({ id: 1, timestamp: 5, sticky: "yes",
                             actions: JSON.stringify([{ label: "Bad", argv: ["-x"] }, { label: "Ok", argv: run }]) })
  var entry = L.parsePopupFiles(raw, 1)[0]
  assert.strictEqual(entry.sticky, false)
  assert.deepStrictEqual(JSON.parse(entry.actions), [{ label: "Ok", argv: run }])
})

test("in-place updates write actions and sticky through", function() {
  var roles = L.popupRoles()
  assert.ok(roles.indexOf("actions") >= 0 && roles.indexOf("sticky") >= 0)
  assert.strictEqual(L.popupRowChanged({ actions: "", sticky: false }, { actions: "", sticky: true }), true)
})

console.log(passed + " passed")
