// Invoked by check-v13.py with the frozen reference cases on standard input.
// Keep Node globals and browser polyfills out of the production script's realm.
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const zlib = require('node:zlib')
const {performance} = require('node:perf_hooks')
const assert = require('node:assert/strict')

const assets = path.join(__dirname, '..', 'Evermind', 'V13Assets')
const rows = JSON.parse(fs.readFileSync(0, 'utf8'))
assert(rows.length > 0, 'No parity inputs')
const started = performance.now()
const context = vm.createContext({}, {codeGeneration: {strings: false, wasm: false}})
const source = fs.readFileSync(path.join(assets, 'EvermindV13.js'), 'utf8')
vm.runInContext(source, context, {filename: 'EvermindV13.js'})
function loadWeights() {
  const bundle = fs.readFileSync(path.join(assets, 'EvermindV13.weights'))
  const weights = zlib.inflateRawSync(bundle)
  assert.equal(context.initializeV13(weights.toString('utf8')), true)
  return [bundle.length, weights.length]
}
const [compressed, expanded] = loadWeights()
const load = performance.now() - started

const elapsed = []
let readyCount = 0, scores = 0, maxError = 0
for (const [id, text, expected] of rows) {
  const start = performance.now()
  const result = JSON.parse(context.predictV13(text))
  elapsed.push(performance.now() - start)
  for (const key of ['intent', 'event', 'ready', 'item', 'paid']) {
    assert.deepEqual(result[key], expected[key], id + ' ' + key)
  }
  if (result.ready) {
    assert(result.event, id + ' ready without an event')
    readyCount++
  }
  const score = result.readyScore
  assert(Number.isFinite(score) && score >= 0 && score <= 1, id + ' invalid readyScore')
  if (expected.readyScore !== undefined) {
    scores++
    const error = Math.abs(score - expected.readyScore)
    maxError = Math.max(maxError, error)
    assert(error <= 2e-6, id + ' readyScore drift of ' + error)
  }
}
const first = elapsed.shift()
elapsed.sort((a, b) => a - b)
const percentile = fraction => elapsed[Math.ceil(elapsed.length * fraction) - 1].toFixed(2)
console.log('V13 matched %d messages (%d ready) and %d reference scores, max error %s',
            rows.length, readyCount, scores, maxError.toExponential(2))
console.log('Bundle %d bytes JS + %d bytes weights (%d expanded)',
            Buffer.byteLength(source), compressed, expanded)
console.log('Node %s on %s/%s, load %s ms, first %s ms, warm p50 %s ms, p95 %s ms, peak process RSS %s MiB',
            process.version, process.platform, process.arch, load.toFixed(1), first.toFixed(2),
            percentile(.50), percentile(.95), (process.resourceUsage().maxRSS / 1024).toFixed(1))
