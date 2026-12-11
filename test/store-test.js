// node test/store-test.js — our one change to stock Store.js: history keeps local images
var assert = require("assert")
var path = require("path")
var load = require("./qmljs.js").load

var Store = load(path.join(__dirname, "..", "Store.js"))
var Stock = load(path.join(__dirname, "..", "upstream", "Store.js"))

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

var copy = "/home/u/.local/state/omarchy/eduardo-notifications/images/n1"

test("a local image survives history and comes back", function() {
  var entry = Store.closedEntry({ key: "n1", app: "Slack", summary: "hi", body: "there", image: copy, ts: 1 }, "expired", 2)
  assert.strictEqual(entry.image, copy)
  assert.strictEqual(Store.restored(entry).image, copy)
  var parsed = Store.parseHistory(Store.serialise([entry]))
  assert.strictEqual(parsed[0].image, copy)
})

test("stock still drops it, so this is ours to carry on updates", function() {
  var entry = Stock.closedEntry({ key: "n1", app: "Slack", summary: "hi", image: copy, ts: 1 }, "expired", 2)
  assert.strictEqual(entry.image, undefined)
})

test("secrets and in-process pictures never persist", function() {
  var secret = Store.closedEntry({ key: "n2", app: "Bank", summary: "Your verification code is 482913",
                                   body: "code 482913", image: copy, ts: 1 }, "expired", 2)
  assert.strictEqual(secret.image, "")
  assert.strictEqual(secret.summary, "Verification notification")
  var pixels = Store.closedEntry({ key: "n3", app: "Chrome", summary: "a", image: "image://qsimage/1/2", ts: 1 }, "expired", 2)
  assert.strictEqual(pixels.image, "")
})

test("paths the image policy refuses are dropped", function() {
  var entry = Store.closedEntry({ key: "n4", app: "x", summary: "a", image: "/proc/self/environ", ts: 1 }, "expired", 2)
  assert.strictEqual(entry.image, "")
})

console.log(passed + " passed")
