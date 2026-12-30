// No V7 outputs reach the frozen V13 classifier. The exporter verifies
// the zero-weight edges. V8 still consumes V6 event/intent and V7 tokenization.
function extractionTester(base) {
  const unused = () => ({scores: []})
  const prior = v6Predictor(base, unused, unused)
  return text => ({v6: prior(text), evidence: {single: singleNumber(text), report: 0, clear: 0}})
}

// JavaScriptCore supplies typed arrays without browser or Node APIs.
function modelBytes(text) {
  // Use the native decoder when available. Older systems need the fallback.
  if (typeof Uint8Array.fromBase64 === 'function') return Uint8Array.fromBase64(text)
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
  const code = new Uint8Array(128).fill(255)
  for (let i = 0; i < chars.length; i++) code[chars.charCodeAt(i)] = i
  const padding = text.endsWith('==') ? 2 : text.endsWith('=') ? 1 : 0
  if (text.length % 4) throw new Error('Invalid base64 length')
  const bytes = new Uint8Array(text.length / 4 * 3 - padding)
  let cur = 0, bits = 0, pos = 0
  for (let i = 0; i < text.length - padding; i++) {
    const value = code[text.charCodeAt(i)]
    if (!(value < 64)) throw new Error('Invalid model encoding')
    cur = cur << 6 | value
    bits += 6
    if (bits >= 8) {
      bits -= 8
      bytes[pos++] = cur >>> bits
    }
  }
  return bytes
}

// Look up feature rows without materializing hundreds of thousands of JS
// objects. The original keys are compared on every hit, including collisions.
function v13Table({keys, width, scale, values}) {
  const stride = width || 1
  const bytes = modelBytes(values)
  const data = new DataView(bytes.buffer)
  const count = bytes.length / (scale ? 4 : 8) / stride
  if (!Number.isInteger(count) || count <= 0) throw new Error('Invalid weight table')
  const starts = new Uint32Array(count + 1)
  const slots = new Uint32Array(2 ** Math.ceil(Math.log2(count * 1.5)))
  const mask = slots.length - 1
  function bucket(text, from, to) {
    let hash = 0
    for (let i = from; i < to; i++) hash = Math.imul(hash, 31) + text.charCodeAt(i)
    return (hash ^ (hash >>> 16)) & mask
  }
  for (let i = 0; i < count; i++) {
    const start = starts[i]
    const end = i === count - 1 ? keys.length : keys.indexOf('\n', start)
    if (end <= start) throw new Error('Invalid table key')
    starts[i + 1] = end + 1
    let slot = bucket(keys, start, end)
    while (slots[slot]) slot = (slot + 1) & mask
    slots[slot] = i + 1
  }
  function row(key) {
    if (typeof key !== 'string') return -1
    let slot = bucket(key, 0, key.length)
    while (slots[slot]) {
      const i = slots[slot] - 1
      if (starts[i + 1] - starts[i] === key.length + 1 && keys.startsWith(key, starts[i])) return i
      slot = (slot + 1) & mask
    }
    return -1
  }
  function coefficient(i) {
    return scale ? data.getInt32(i * 4, true) / scale : data.getFloat64(i * 8, true)
  }
  // The frozen classifier only reads weights[key] and Object.hasOwn().
  return new Proxy(Object.create(null), {
    getOwnPropertyDescriptor(_, key) {
      if (row(key) >= 0) return {configurable: true, enumerable: true}
    },
    get(_, key) {
      const i = row(key)
      if (i < 0) return undefined
      if (!width) return coefficient(i)
      const vector = new Array(width)
      for (let j = 0; j < width; j++) vector[j] = coefficient(i * width + j)
      return vector
    }
  })
}

let runV13
function initializeV13(jsonString) {
  runV13 = undefined
  const {format, models, tables} = JSON.parse(jsonString)
  if (format !== 'evermind-v13-1') throw new Error('Unsupported model format')
  for (const path of tables) {
    const steps = path.split('.')
    const key = steps.pop()
    let target = models
    for (const name of steps) {
      if (!Object.hasOwn(target, name)) throw new Error('Missing model component')
      target = target[name]
    }
    target[key] = v13Table(target[key])
  }
  const {base, v8, v9, v10, hybrid11, hybrid12, hybrid13} = models
  const infer = v13Tester(base, null, v8, v9, v10, hybrid11, hybrid12, hybrid13)
  // Neural predictors have already copied the decoded Float32 parameters.
  for (const net of [v9, v10, hybrid11]) delete net.networks
  runV13 = infer
  return true
}

// Return thresholded intent (which can be 'abstain') and only ready spans.
// Endpoints are half-open Unicode scalar offsets in the untouched input.
function predictV13(text) {
  if (!runV13 || typeof text !== 'string') throw new Error('No model or invalid input')
  const {ready, event, readyScore, decision, spans} = runV13(text).hybrid13
  function interval(span) {
    return ready ? {start: span.start, end: span.end} : null
  }
  return JSON.stringify({ready, event, readyScore, intent: decision, item: interval(spans.item), paid: interval(spans.paid)})
}
