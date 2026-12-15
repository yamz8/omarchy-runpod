// Parsing and arithmetic behind the Runpod plugin. Everything the plugin
// decides about Runpod's answers lives here, in plain JavaScript, so
// tests/runpod.test.mjs can check it without a shell running.
//
// Every answer comes from bin/runpod, which wraps Runpod's CLI (runpodctl).
// Its pods and endpoints are passed through as runpodctl sent them, so every
// field is read defensively: a missing or odd field gives a blank, never an
// exception.

.pragma library

var MAX_ITEMS = 100
var MAX_TEXT = 80

// Text from Runpod, made safe to show: strings and numbers only, control
// characters turned to spaces, and cut to a length a row can hold. The QML
// renders it as plain text as well.
function cleanText(value, max) {
  if (typeof value !== "string" && typeof value !== "number")
    return ""
  var limit = max || MAX_TEXT
  var text = String(value).replace(/[\u0000-\u001f\u007f-\u009f]/g, " ").replace(/\s+/g, " ").trim()
  return text.length > limit ? text.slice(0, limit - 1) + "…" : text
}

// A dollar amount, or null. Runpod sends some as strings.
function amount(value) {
  if (value === null || value === undefined || value === "" || typeof value === "boolean")
    return null
  var n = Number(value)
  if (!isFinite(n) || Math.abs(n) >= 1e9)
    return null
  return n
}

function parseEnvelope(text) {
  var parsed
  try {
    parsed = JSON.parse(text)
  } catch (e) {
    return { ok: false, code: "UNREADABLE", message: "" }
  }
  if (parsed === null || typeof parsed !== "object" || Array.isArray(parsed))
    return { ok: false, code: "UNREADABLE", message: "" }
  if (parsed.error && typeof parsed.error === "object")
    return { ok: false, code: cleanText(parsed.error.code, 40) || "ERROR", message: cleanText(parsed.error.message, 200) }
  if (parsed.data && typeof parsed.data === "object" && !Array.isArray(parsed.data))
    return { ok: true, data: parsed.data }
  return { ok: false, code: "UNREADABLE", message: "" }
}

// The i18n key that explains an error code.
function errorKey(code) {
  switch (code) {
  case "READ_ONLY": return "error.readOnly"
  case "DEMO": return "error.demo"
  case "NOT_FOUND": return "error.notFound"
  case "WRONG_STATE": return "error.wrongState"
  case "NO_CLI": return "error.noCli"
  case "NO_JQ": return "error.noJq"
  case "NO_KEY": return "error.noKey"
  case "UNAUTHORIZED": return "error.unauthorized"
  case "TIMEOUT": return "error.timeout"
  case "OVERSIZED": return "error.oversized"
  default: return "error.generic"
  }
}

// One of running, starting, stopped, error, unknown. runtimeStatus says what
// the pod is doing; desiredStatus is all an older answer may carry.
function podStatus(pod) {
  var runtime = String(pod.runtimeStatus || "").toLowerCase()
  if (runtime === "running") return "running"
  if (runtime === "initializing") return "starting"
  if (runtime === "stopped" || runtime === "terminated") return "stopped"
  if (runtime === "error") return "error"
  var desired = String(pod.desiredStatus || "").toUpperCase()
  if (desired === "RUNNING") return runtime === "" ? "running" : "unknown"
  if (desired === "EXITED" || desired === "TERMINATED") return "stopped"
  return "unknown"
}

var STATUS_ORDER = { error: 0, running: 1, starting: 2, unknown: 3, stopped: 4 }

// Names in reading order: numbers inside them compare as numbers, so
// "run-4" comes before "run-10"; letters compare without case.
function compareNames(a, b) {
  var x = String(a).toLowerCase().match(/\d+|\D+/g) || []
  var y = String(b).toLowerCase().match(/\d+|\D+/g) || []
  for (var i = 0; i < Math.min(x.length, y.length); i++) {
    if (x[i] === y[i])
      continue
    var nx = /^\d/.test(x[i]), ny = /^\d/.test(y[i])
    if (nx && ny && Number(x[i]) !== Number(y[i]))
      return Number(x[i]) - Number(y[i])
    return x[i] < y[i] ? -1 : 1
  }
  return x.length - y.length
}

// runpodctl 3.x prints a flat gpuId ("NVIDIA GeForce RTX 4090") and
// gpuCount; Runpod's short name for it comes from the GPU list (`names`,
// gpuId to displayName), or the vendor words come off. The nested gpu and
// machine objects are what Runpod's other APIs return.
function shortGpu(id) {
  return String(id).replace(/^(NVIDIA|AMD)\s+/i, "").replace(/^(GeForce|Radeon)\s+/i, "")
}

function gpuLabel(pod, names) {
  var gpu = pod.gpu && typeof pod.gpu === "object" ? pod.gpu : {}
  var machine = pod.machine && typeof pod.machine === "object" ? pod.machine : {}
  var id = pod.gpuId || pod.gpuTypeId || gpu.id || machine.gpuTypeId || ""
  var known = names && typeof id === "string" && Object.prototype.hasOwnProperty.call(names, id) ? names[id] : ""
  var name = cleanText(gpu.displayName || machine.gpuDisplayName || known || (id ? shortGpu(id) : ""), 40)
  var count = Number(gpu.count !== undefined ? gpu.count : pod.gpuCount)
  if (name === "")
    return Number(pod.vcpuCount) > 0 || count === 0 ? "CPU" : ""
  return isFinite(count) && count > 1 && count < 1000 ? count + "× " + name : name
}

function gpuNames(list) {
  var names = {}
  if (Array.isArray(list))
    for (var i = 0; i < list.length; i++) {
      var g = list[i]
      if (g && typeof g.gpuId === "string" && typeof g.displayName === "string")
        names[g.gpuId] = g.displayName
    }
  return names
}

// A share in whole percent, 0 to 100, or null.
function percent(value) {
  var n = amount(value)
  return n === null || n < 0 ? null : Math.round(Math.min(100, n))
}

// How hard a running pod is working, from Runpod's usage read: CPU and RAM,
// and GPU when it has one. On a GPU pod Runpod gives CPU as a share of the
// pod's vCPUs already; on a CPU pod it counts 100 for each busy vCPU, so
// there it is shared out over the vCPUs, and without that count it cannot
// be told. Runpod's GPU memory figure is how busy the memory bus is, not
// how much VRAM is used, so it is left out. A share Runpod did not give is
// null; null as a whole when there is nothing to show.
function podUsage(usage, gpu, vcpus) {
  if (!usage || typeof usage !== "object")
    return null
  var hasGpu = gpu !== "" && gpu !== "CPU"
  var cpu = amount(usage.cpu)
  var out = {
    hasGpu: hasGpu,
    cpu: percent(cpu === null ? null : hasGpu ? cpu : vcpus !== null ? cpu / vcpus : null),
    memory: percent(usage.memory),
    gpu: hasGpu ? percent(usage.gpu) : null
  }
  if (out.cpu === null && out.memory === null && out.gpu === null)
    return null
  return out
}

// How busy a running pod was over the last two hours, as bin/runpod keeps
// it: 24 five-minute slots, oldest first, each a read or null. Out come the
// same shares as podUsage, each a list of 24 (null where no read),
// or null when there is no read at all.
var HISTORY_SLOTS = 24
function podHistory(history, gpu, vcpus) {
  if (!Array.isArray(history))
    return null
  var out = { cpu: [], memory: [], gpu: [] }, any = false
  var last = history.slice(-HISTORY_SLOTS), pad = HISTORY_SLOTS - last.length
  for (var i = 0; i < HISTORY_SLOTS; i++) {
    var u = i >= pad ? podUsage(last[i - pad], gpu, vcpus) : null
    out.cpu.push(u ? u.cpu : null)
    out.memory.push(u ? u.memory : null)
    out.gpu.push(u ? u.gpu : null)
    if (u)
      any = true
  }
  return any ? out : null
}

function normalizePods(list, names) {
  if (!Array.isArray(list))
    return null
  var pods = []
  for (var i = 0; i < list.length && pods.length < MAX_ITEMS; i++) {
    var p = list[i]
    if (!p || typeof p !== "object")
      continue
    var cost = amount(p.adjustedCostPerHr !== undefined && p.adjustedCostPerHr !== null ? p.adjustedCostPerHr : p.costPerHr)
    var gpu = gpuLabel(p, names)
    var status = podStatus(p)
    pods.push({
      id: cleanText(p.id, 40),
      name: cleanText(p.name) || cleanText(p.id, 40),
      status: status,
      gpu: gpu,
      // Only a running pod is working.
      usage: status === "running" ? podUsage(p.usage, gpu, gigabytes(p.vcpuCount)) : null,
      history: status === "running" ? podHistory(p.history, gpu, gigabytes(p.vcpuCount)) : null,
      costPerHr: cost !== null && cost >= 0 ? cost : null,
      // runpodctl gives it only while the container runs.
      uptime: amount(p.uptimeSeconds) !== null && p.uptimeSeconds >= 0 ? amount(p.uptimeSeconds) : null,
      // What a stopped pod keeps paying for: its volume disk.
      storageMonthly: stoppedDiskMonthly(p),
      // For the pod's own page header, blank when runpodctl leaves it out;
      // its vCPUs share out the CPU gauge.
      dataCenter: cleanText(p.dataCenterId || (p.machine && typeof p.machine === "object" ? p.machine.dataCenterId : ""), 20),
      vcpus: gigabytes(p.vcpuCount),
      memory: gigabytes(p.memoryInGb),
      containerDisk: gigabytes(p.containerDiskInGb),
      volumeDisk: gigabytes(p.volumeInGb)
    })
  }
  pods.sort(function (a, b) {
    var d = STATUS_ORDER[a.status] - STATUS_ORDER[b.status]
    return d !== 0 ? d : compareNames(a.name, b.name)
  })
  return pods
}

// A whole number of gigabytes (or vCPUs) worth showing, or null.
function gigabytes(value) {
  var n = amount(value)
  return n !== null && n > 0 && n < 1000000 ? Math.round(n) : null
}

// A worker's state as Runpod names it, in the words the panel uses.
var WORKER_STATES = { RUNNING: "busy", IDLE: "idle", INITIALIZING: "starting", THROTTLED: "throttled", UNHEALTHY: "unhealthy" }

function wholeNumber(value) {
  var n = Number(value)
  return value !== null && value !== undefined && value !== "" && isFinite(n) && n >= 0 && n < 100000 ? Math.round(n) : null
}

// An endpoint's workers, from `serverless list --include-workers`: each one
// with its state, GPU and uptime, and how many are in each state. null when
// they could not be read, which is not the same as none.
function endpointWorkers(list, names) {
  if (!Array.isArray(list))
    return null
  var out = { busy: 0, idle: 0, starting: 0, throttled: 0, unhealthy: 0, total: 0, list: [] }
  for (var i = 0; i < list.length && i < 30; i++) {
    var w = list[i]
    if (!w || typeof w !== "object")
      continue
    var state = WORKER_STATES[String(w.status || "").toUpperCase()]
    if (!state)
      continue
    out[state]++
    out.total++
    var id = typeof w.gpuTypeId === "string" ? w.gpuTypeId : ""
    var known = names && Object.prototype.hasOwnProperty.call(names, id) ? names[id] : ""
    out.list.push({
      state: state,
      gpu: cleanText(known || (id ? shortGpu(id) : ""), 40),
      uptime: wholeNumber(w.uptimeSeconds)
    })
  }
  return out
}

function normalizeEndpoints(list, names) {
  if (!Array.isArray(list))
    return null
  var endpoints = []
  for (var i = 0; i < list.length && endpoints.length < MAX_ITEMS; i++) {
    var e = list[i]
    if (!e || typeof e !== "object")
      continue
    var gpus = []
    if (Array.isArray(e.gpuTypeIds))
      for (var g = 0; g < e.gpuTypeIds.length && g < 10; g++) {
        var id = e.gpuTypeIds[g]
        if (typeof id !== "string")
          continue
        var label = cleanText(names && Object.prototype.hasOwnProperty.call(names, id) ? names[id] : shortGpu(id), 40)
        if (label !== "" && gpus.indexOf(label) < 0)
          gpus.push(label)
      }
    var scaler = String(e.scalerType || "").toUpperCase()
    endpoints.push({
      id: cleanText(e.id, 40),
      name: cleanText(e.name) || cleanText(e.id, 40),
      workersMin: wholeNumber(e.workersMin),
      workersMax: wholeNumber(e.workersMax),
      gpus: gpus,
      gpuCount: wholeNumber(e.gpuCount),
      cpu: String(e.computeType || "").toUpperCase() === "CPU",
      idleTimeout: wholeNumber(e.idleTimeout),
      scaler: scaler === "QUEUE_DELAY" || scaler === "REQUEST_COUNT" ? scaler : "",
      scalerValue: amount(e.scalerValue) !== null && e.scalerValue >= 0 ? amount(e.scalerValue) : null,
      locations: cleanText(String(e.locations || "").split(",").join(", "), 120),
      workers: endpointWorkers(e.workers, names)
    })
  }
  endpoints.sort(function (a, b) { return compareNames(a.name, b.name) })
  return endpoints
}
// Storage prices from Runpod's data-center catalog (GET /v2/datacenters,
// read 2026-12-13): every data center charges the same. A stopped pod's
// volume disk is $0.20/GB/month (its container disk goes with it); a network
// volume is $0.09/GB/month on standard storage and $0.14 on high-performance,
// flat at any size. runpodctl does not return these, so they live here.
var STOPPED_DISK_PER_GB = 0.20
var VOLUME_PER_GB = 0.09
var VOLUME_FAST_PER_GB = 0.14

function stoppedDiskMonthly(pod) {
  var gb = amount(pod.volumeInGb)
  if (podStatus(pod) !== "stopped" || gb === null || gb <= 0 || gb > 100000)
    return null
  return gb * STOPPED_DISK_PER_GB
}

function volumeMonthly(gb, type) {
  var kind = String(type || "STANDARD").toUpperCase()
  if (gb === null || gb <= 0)
    return null
  if (kind === "STANDARD")
    return gb * VOLUME_PER_GB
  if (kind === "HIGH_PERFORMANCE")
    return gb * VOLUME_FAST_PER_GB
  return null
}

function normalizeVolumes(list) {
  if (!Array.isArray(list))
    return null
  var volumes = []
  for (var i = 0; i < list.length && volumes.length < MAX_ITEMS; i++) {
    var v = list[i]
    if (!v || typeof v !== "object")
      continue
    var gb = amount(v.size)
    gb = gb !== null && gb > 0 && gb < 1000000 ? Math.round(gb) : null
    var type = String(v.type || "").toUpperCase()
    volumes.push({
      id: cleanText(v.id, 40),
      name: cleanText(v.name) || cleanText(v.id, 40),
      size: gb,
      dataCenter: cleanText(v.dataCenter, 20),
      kind: "network",
      highPerformance: type === "HIGH_PERFORMANCE",
      monthly: volumeMonthly(gb, type || "STANDARD")
    })
  }
  volumes.sort(function (a, b) { return compareNames(a.name, b.name) })
  return volumes
}

// Global volumes: no size and no data center, billed by what they hold.
// Only the date they were made, as YYYY-MM-DD.
function normalizeGlobalVolumes(list) {
  if (!Array.isArray(list))
    return null
  var volumes = []
  for (var i = 0; i < list.length && volumes.length < MAX_ITEMS; i++) {
    var v = list[i]
    if (!v || typeof v !== "object")
      continue
    var made = /^\d{4}-\d{2}-\d{2}/.exec(typeof v.createdAt === "string" ? v.createdAt : "")
    volumes.push({
      id: cleanText(v.id, 40),
      name: cleanText(v.name) || cleanText(v.id, 40),
      size: null,
      dataCenter: "",
      kind: "global",
      highPerformance: false,
      monthly: null,
      created: made ? made[0] : ""
    })
  }
  volumes.sort(function (a, b) { return compareNames(a.name, b.name) })
  return volumes
}

// Hours the balance lasts at the current spend, or null when nothing is
// being spent.
// How the hours left should look: "urgent" under two hours or when the
// balance is already low, "warning" under a day, otherwise "".
function runwayLevel(hours, low) {
  if (low || (hours !== null && hours < 2))
    return "urgent"
  return hours !== null && hours < 24 ? "warning" : ""
}

function hoursLeft(balance, spendPerHr) {
  if (balance === null || spendPerHr === null || spendPerHr <= 0)
    return null
  return Math.max(0, balance / spendPerHr)
}

// Everything the bar and the card show, from bin/runpod's data.

// The GPUs worth a glance, in this order, by Runpod's display name.
var GPU_PICKS = ["RTX 4090", "RTX 5090", "L40S", "A100 SXM", "H100 SXM", "H200 SXM"]

function positive(value) {
  var n = amount(value)
  return n !== null && n > 0 ? n : null
}

// One GPU as the console's Deploy page shows it. The price is Secure Cloud's,
// as on the console's GPU cards and runpodctl's default, so the panel and the
// page it opens agree; Community Cloud's comes beside it when it is cheaper,
// and stands alone when Secure Cloud has none. Stock is the console's three
// bars: high 3, medium 2, low 1, none for sold out.
function gpuOffer(gpu) {
  var secure = positive(gpu.securePricePerHr)
  var community = positive(gpu.communityPricePerHr)
  var stock = gpu.available === false ? "none" : String(gpu.stockStatus || "").toLowerCase()
  return {
    name: cleanText(gpu.displayName, 40),
    memory: amount(gpu.memoryInGb),
    price: secure !== null ? secure : community,
    community: secure !== null && community !== null && community < secure ? community : null,
    communityOnly: secure === null && community !== null,
    stock: ["high", "medium", "low"].indexOf(stock) >= 0 ? stock : "none"
  }
}

function stockBars(stock) {
  return stock === "high" ? 3 : stock === "medium" ? 2 : stock === "low" ? 1 : 0
}

function normalizeGpus(list) {
  if (!Array.isArray(list))
    return []
  var byName = {}
  for (var i = 0; i < list.length; i++) {
    var g = list[i]
    if (g && typeof g.displayName === "string")
      byName[g.displayName] = g
  }
  var out = []
  for (var k = 0; k < GPU_PICKS.length; k++) {
    var gpu = byName[GPU_PICKS[k]]
    if (!gpu)
      continue
    out.push(gpuOffer(gpu))
  }
  return out
}

// What the bar shows beside the icon, by the barLabel setting: the spend
// rate while pods run (the default), the balance always, as the console's
// top bar does, or nothing.
function barText(mode, summary) {
  if (!summary)
    return null
  if (mode === "Balance")
    return summary.balance !== null ? { kind: "money", value: summary.balance } : null
  if (mode === "Icon")
    return null
  return summary.spending ? { kind: "perHour", value: summary.spendPerHr } : null
}

// Every GPU Runpod lists, for the Deploy page: in stock first, then by
// price, cheapest first, each name once.
function gpuBoard(list) {
  if (!Array.isArray(list))
    return []
  var seen = {}, out = []
  for (var i = 0; i < list.length && out.length < 60; i++) {
    var g = list[i]
    if (!g || typeof g !== "object")
      continue
    var offer = gpuOffer(g)
    if (offer.name === "" || offer.price === null || seen[offer.name])
      continue
    seen[offer.name] = true
    out.push(offer)
  }
  out.sort(function (a, b) {
    var x = a.stock === "none" ? 1 : 0, y = b.stock === "none" ? 1 : 0
    return x !== y ? x - y : a.price - b.price
  })
  return out
}

var KINDS = ["pods", "serverless", "storage"]

// This month by UTC day, as Runpod bills it: every day of the month, each
// with what pods, serverless and storage cost that day (days still to come
// are marked future), and what each pod cost, day by day. From the helper's
// billDays rows and its today (YYYY-MM-DD, UTC). Null when today is unusable.
function monthBilling(rows, today) {
  var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(typeof today === "string" ? today : "")
  if (!m)
    return null
  var year = Number(m[1]), month = Number(m[2]), day = Number(m[3])
  if (month < 1 || month > 12)
    return null
  var count = new Date(Date.UTC(year, month, 0)).getUTCDate()
  if (day < 1 || day > count)
    return null
  var prefix = m[1] + "-" + m[2] + "-"
  var days = []
  for (var i = 0; i < count; i++)
    days.push({ day: i + 1, pods: 0, serverless: 0, storage: 0, total: 0, future: i + 1 > day })
  var byPod = {}, podList = []
  // Every endpoint's and volume's month too, for their own pages.
  var items = {}
  if (Array.isArray(rows))
    for (var k = 0; k < rows.length && k < 5000; k++) {
      var r = rows[k]
      if (!r || typeof r !== "object" || KINDS.indexOf(r.kind) < 0 || typeof r.date !== "string" || r.date.indexOf(prefix) !== 0)
        continue
      var d = Number(r.date.slice(8, 10))
      var value = amount(r.amount)
      if (!(d >= 1 && d <= day) || value === null || value <= 0 || value > 1000000)
        continue
      days[d - 1][r.kind] += value
      days[d - 1].total += value
      if (r.kind !== "pods" && /^[A-Za-z0-9_-]{1,40}$/.test(String(r.id))) {
        var key = r.kind + ":" + r.id
        if (!items[key]) {
          var line = []
          for (var q = 0; q < count; q++) line.push(0)
          items[key] = { id: r.id, total: 0, days: line }
        }
        items[key].total += value
        items[key].days[d - 1] += value
      }
      if (r.kind === "pods" && /^[a-z0-9]{1,40}$/.test(String(r.id))) {
        if (!byPod[r.id]) {
          var series = []
          for (var j = 0; j < count; j++) series.push(0)
          byPod[r.id] = { id: r.id, total: 0, days: series }
          podList.push(byPod[r.id])
        }
        byPod[r.id].total += value
        byPod[r.id].days[d - 1] += value
      }
    }
  // Under half a cent shows as $0.00, which says nothing; leave it out.
  podList = podList.filter(function (p) { return p.total >= 0.005 })
  podList.sort(function (a, b) { return b.total - a.total })
  var max = 0
  for (var n = 0; n < count; n++) max = Math.max(max, days[n].total)
  return { year: year, month: month, today: day, count: count, days: days, max: max, pods: podList.slice(0, 50), items: items }
}

// The last 30 UTC days, today last, in the same shape as monthBilling:
// each day (with its date, "YYYY-MM-DD", and its day of the month), what
// each pod, endpoint and volume cost, and the most any day cost. The charts
// draw this, so they are always full; the totals stay this month's.
var RECENT_DAYS = 30

function recentBilling(rows, today) {
  var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(typeof today === "string" ? today : "")
  if (!m)
    return null
  var end = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]))
  if (new Date(end).toISOString().slice(0, 10) !== today)
    return null
  var days = [], index = {}
  for (var i = 0; i < RECENT_DAYS; i++) {
    var date = new Date(end - (RECENT_DAYS - 1 - i) * 86400000).toISOString().slice(0, 10)
    index[date] = i
    days.push({ date: date, day: Number(date.slice(8, 10)), pods: 0, serverless: 0, storage: 0, total: 0, future: false })
  }
  function zeros() {
    var line = []
    for (var z = 0; z < RECENT_DAYS; z++) line.push(0)
    return line
  }
  var byPod = {}, podList = [], items = {}, total = 0
  if (Array.isArray(rows))
    for (var k = 0; k < rows.length && k < 5000; k++) {
      var r = rows[k]
      if (!r || typeof r !== "object" || KINDS.indexOf(r.kind) < 0 || typeof r.date !== "string" || !Object.prototype.hasOwnProperty.call(index, r.date))
        continue
      var d = index[r.date]
      var value = amount(r.amount)
      if (value === null || value <= 0 || value > 1000000)
        continue
      days[d][r.kind] += value
      days[d].total += value
      total += value
      if (r.kind !== "pods" && /^[A-Za-z0-9_-]{1,40}$/.test(String(r.id))) {
        var key = r.kind + ":" + r.id
        if (!items[key])
          items[key] = { id: r.id, total: 0, days: zeros() }
        items[key].total += value
        items[key].days[d] += value
      }
      if (r.kind === "pods" && /^[a-z0-9]{1,40}$/.test(String(r.id))) {
        if (!byPod[r.id]) {
          byPod[r.id] = { id: r.id, total: 0, days: zeros() }
          podList.push(byPod[r.id])
        }
        byPod[r.id].total += value
        byPod[r.id].days[d] += value
      }
    }
  podList = podList.filter(function (p) { return p.total >= 0.005 })
  podList.sort(function (a, b) { return b.total - a.total })
  var max = 0
  for (var n = 0; n < RECENT_DAYS; n++) max = Math.max(max, days[n].total)
  return { count: RECENT_DAYS, today: RECENT_DAYS, days: days, max: max, total: total, pods: podList.slice(0, 50), items: items }
}

// What one pod cost this month (or in the last 30 days, given
// recentBilling's answer), day by day, or null when it cost nothing.
function podMonth(month, id) {
  if (!month)
    return null
  for (var i = 0; i < month.pods.length; i++)
    if (month.pods[i].id === id)
      return month.pods[i]
  return null
}

// What one endpoint ("serverless") or volume ("storage") cost this month,
// day by day, or null when it cost nothing.
function itemMonth(month, kind, id) {
  if (!month || !month.items)
    return null
  var key = kind + ":" + id
  return Object.prototype.hasOwnProperty.call(month.items, key) ? month.items[key] : null
}

function summarize(data, lowBalance) {
  var d = data && typeof data === "object" ? data : {}
  var balance = amount(d.balance)
  var spend = amount(d.spendPerHr)
  if (spend !== null && spend < 0)
    spend = null
  var names = gpuNames(d.gpus)
  var pods = normalizePods(d.pods, names)
  var endpoints = normalizeEndpoints(d.endpoints, names)
  // Network volumes first, then global ones. A list that failed stays null
  // only when both did; one that read shows on its own.
  var network = normalizeVolumes(d.volumes)
  var global = normalizeGlobalVolumes(d.globalVolumes)
  var volumes = network === null && global === null ? null : (network || []).concat(global || [])
  var volumesFailed = network === null || global === null
  var running = 0, failed = 0
  if (pods)
    for (var i = 0; i < pods.length; i++) {
      if (pods[i].status === "running" || pods[i].status === "starting") running++
      if (pods[i].status === "error") failed++
    }
  var month = monthBilling(d.billDays, d.today)
  var spentMonth = amount(d.spentMonth)
  var threshold = Number(lowBalance)
  var low = balance !== null && isFinite(threshold) && threshold > 0 && balance < threshold
  return {
    balance: balance,
    spendPerHr: spend,
    spending: spend !== null && spend > 0,
    hoursLeft: hoursLeft(balance, spend),
    pods: pods,
    endpoints: endpoints,
    volumes: volumes,
    volumesFailed: volumesFailed,
    runningPods: running,
    failedPods: failed,
    lowBalance: low,
    alert: low || failed > 0,
    spentToday: amount(d.spentToday),
    spentMonth: spentMonth,
    monthPods: amount(d.monthPods),
    monthServerless: amount(d.monthServerless),
    monthStorage: amount(d.monthStorage),
    month: month,
    recent: recentBilling(d.billDays, d.today),
    gpus: normalizeGpus(d.gpus),
    board: gpuBoard(d.gpus)
  }
}

// Which action a pod row offers, if any: stop while it runs or starts,
// start once it has stopped. Nothing for a failed or unknown pod: the
// console is the place to sort those out.
function podAction(pod) {
  if (!pod || !/^[a-z0-9]{1,40}$/.test(pod.id || ""))
    return ""
  if (pod.status === "running" || pod.status === "starting")
    return "stop"
  if (pod.status === "stopped")
    return "start"
  return ""
}
