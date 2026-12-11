// loads qml `.pragma library` js files in node, resolving their `.import "X.js" as Y`
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const cache = {}

function load(file) {
  const full = path.resolve(file)
  if (cache[full]) return cache[full]
  const src = fs.readFileSync(full, "utf8")
  const ctx = { console }
  const body = src.split("\n").map(line => {
    const m = line.match(/^\.import\s+"([^"]+\.js)"\s+as\s+(\w+)/)
    if (m) {
      ctx[m[2]] = load(path.join(path.dirname(full), m[1]))
      return ""
    }
    return /^\.pragma\b/.test(line) ? "" : line
  }).join("\n")
  vm.createContext(ctx)
  vm.runInContext(body, ctx, { filename: full })
  cache[full] = ctx
  return ctx
}

module.exports = { load }
