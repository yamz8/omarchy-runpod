import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

// Runpod.js is a QML JavaScript resource, not a module: run it in a context
// of its own, as QML does, and read its functions off that context.
const source = readFileSync(new URL("../Runpod.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "")
const r = vm.createContext({ Array, Date, JSON, Math, Number, String, isFinite })
vm.runInContext(source, r)

// Values made inside the context have its prototypes, so compare plain copies.
const plain = (value) => JSON.parse(JSON.stringify(value))

test("parseEnvelope reads data, errors, and refuses anything else", () => {
  assert.deepEqual(plain(r.parseEnvelope('{"data":{"balance":1}}')), { ok: true, data: { balance: 1 } })
  const error = r.parseEnvelope('{"error":{"code":"NO_KEY","message":"No key"}}')
  assert.equal(error.ok, false)
  assert.equal(error.code, "NO_KEY")
  assert.equal(r.parseEnvelope("").code, "UNREADABLE")
  assert.equal(r.parseEnvelope("not json").code, "UNREADABLE")
  assert.equal(r.parseEnvelope("[]").code, "UNREADABLE")
  assert.equal(r.parseEnvelope('{"data":[]}').code, "UNREADABLE")
  assert.equal(r.parseEnvelope('{"error":{}}').code, "ERROR")
})

test("error codes map to sentences, unknown ones to the generic one", () => {
  assert.equal(r.errorKey("NO_KEY"), "error.noKey")
  assert.equal(r.errorKey("UNAUTHORIZED"), "error.unauthorized")
  assert.equal(r.errorKey("NO_CLI"), "error.noCli")
  assert.equal(r.errorKey("SOMETHING_NEW"), "error.generic")
})

test("amounts accept numbers and numeric strings only", () => {
  assert.equal(r.amount(3.5), 3.5)
  assert.equal(r.amount("0.69"), 0.69)
  assert.equal(r.amount(null), null)
  assert.equal(r.amount(""), null)
  assert.equal(r.amount(true), null)
  assert.equal(r.amount("abc"), null)
  assert.equal(r.amount(1e12), null)
})

test("pod status prefers runtimeStatus and falls back to desiredStatus", () => {
  assert.equal(r.podStatus({ runtimeStatus: "running" }), "running")
  assert.equal(r.podStatus({ runtimeStatus: "initializing", desiredStatus: "RUNNING" }), "starting")
  assert.equal(r.podStatus({ runtimeStatus: "error" }), "error")
  assert.equal(r.podStatus({ runtimeStatus: "terminated" }), "stopped")
  assert.equal(r.podStatus({ desiredStatus: "RUNNING" }), "running")
  assert.equal(r.podStatus({ desiredStatus: "EXITED" }), "stopped")
  assert.equal(r.podStatus({ runtimeStatus: "unknown", desiredStatus: "RUNNING" }), "unknown")
  assert.equal(r.podStatus({}), "unknown")
})

test("summarize sorts pods, counts running and failed, and prices them", () => {
  const s = r.summarize({
    balance: 20,
    spendPerHr: 0.89,
    pods: [
      { id: "a", name: "zeta", desiredStatus: "EXITED", costPerHr: 0.2 },
      { id: "b", name: "alpha", runtimeStatus: "running", adjustedCostPerHr: "0.69", gpu: { displayName: "RTX 4090", count: 2 } },
      { id: "c", name: "broken", runtimeStatus: "error", machine: { gpuTypeId: "NVIDIA A40" } },
      { id: "d", runtimeStatus: "initializing", vcpuCount: 4 },
      "junk",
    ],
    endpoints: [{ id: "e1", name: "whisper", workersMin: 0, workersMax: 3 }],
  }, 5)
  assert.deepEqual(plain(s.pods.map((p) => [p.name, p.status, p.gpu])), [
    ["broken", "error", "A40"],
    ["alpha", "running", "2× RTX 4090"],
    ["d", "starting", "CPU"],
    ["zeta", "stopped", ""],
  ])
  assert.equal(s.pods[1].costPerHr, 0.69)
  assert.equal(s.runningPods, 2)
  assert.equal(s.failedPods, 1)
  assert.equal(s.alert, true)
  assert.equal(s.lowBalance, false)
  assert.equal(s.spending, true)
  assert.ok(Math.abs(s.hoursLeft - 20 / 0.89) < 1e-9)
  assert.deepEqual(plain(s.endpoints), [{ id: "e1", name: "whisper", workersMin: 0, workersMax: 3, gpus: [], gpuCount: null, cpu: false, idleTimeout: null, scaler: "", scalerValue: null, locations: "", workers: null }])
})

test("low balance needs a threshold above zero", () => {
  assert.equal(r.summarize({ balance: 3.64, spendPerHr: 0 }, 5).lowBalance, true)
  assert.equal(r.summarize({ balance: 3.64, spendPerHr: 0 }, 0).lowBalance, false)
  assert.equal(r.summarize({ balance: 3.64, spendPerHr: 0 }, 5).hoursLeft, null)
  assert.equal(r.summarize({ balance: null }, 5).lowBalance, false)
})

test("lists that failed stay null, so the card can say so", () => {
  const s = r.summarize({ balance: 1, pods: null, endpoints: "nope" }, 0)
  assert.equal(s.pods, null)
  assert.equal(s.endpoints, null)
  assert.equal(r.summarize(null, 0).balance, null)
})

test("text from Runpod is flattened and cut, markup is left inert", () => {
  assert.equal(r.cleanText("a\nb\u0007c"), "a b c")
  assert.equal(r.cleanText({ toString: () => "x" }), "")
  assert.equal(r.cleanText("x".repeat(200)).length, 80)
  // The QML renders names as PlainText; here they must arrive unchanged.
  const s = r.summarize({ pods: [{ name: '<img src="https://example.invalid/t">', runtimeStatus: "running" }] }, 0)
  assert.equal(s.pods[0].name, '<img src="https://example.invalid/t">')
})

test("collections are bounded", () => {
  const many = Array.from({ length: 500 }, (_, i) => ({ id: "p" + i, name: "p" + i, desiredStatus: "EXITED" }))
  assert.equal(r.summarize({ pods: many, endpoints: many }, 0).pods.length, 100)
  assert.equal(r.summarize({ pods: many, endpoints: many }, 0).endpoints.length, 100)
})

test("names sort with their numbers in order", () => {
  const names = ["experiment-10", "experiment-4", "Experiment-2", "experiment-11", "alpha", "experiment-4b"]
  assert.deepEqual(plain(names.slice().sort(r.compareNames)), ["alpha", "Experiment-2", "experiment-4", "experiment-4b", "experiment-10", "experiment-11"])
  const s = r.summarize({ pods: [{ name: "run-10", desiredStatus: "EXITED" }, { name: "run-9", desiredStatus: "EXITED" }] }, 0)
  assert.deepEqual(plain(s.pods.map((p) => p.name)), ["run-9", "run-10"])
})

test("the GPU board picks common cards, the console's price, and stock", () => {
  const gpus = [
    { displayName: "H100 SXM", memoryInGb: 80, communityPricePerHr: 2.69, securePricePerHr: 4.39, stockStatus: "High" },
    { displayName: "RTX 4090", memoryInGb: 24, communityPricePerHr: null, securePricePerHr: 0.89, stockStatus: "Low" },
    { displayName: "B300", memoryInGb: 288, securePricePerHr: 9.29, stockStatus: "High" },
    { displayName: "L40S", memoryInGb: 48, securePricePerHr: 1.09, stockStatus: "Medium", available: false },
    { displayName: "A100 SXM", memoryInGb: 80, stockStatus: "weird" }
  ]
  assert.deepEqual(plain(r.summarize({ gpus }, 0).gpus), [
    { name: "RTX 4090", memory: 24, price: 0.89, community: null, communityOnly: false, stock: "low" },
    { name: "L40S", memory: 48, price: 1.09, community: null, communityOnly: false, stock: "none" },
    { name: "A100 SXM", memory: 80, price: null, community: null, communityOnly: false, stock: "none" },
    // Secure Cloud's price, as the console's GPU card shows it, with Community's beside it.
    { name: "H100 SXM", memory: 80, price: 4.39, community: 2.69, communityOnly: false, stock: "high" }
  ])
  assert.deepEqual(plain(r.summarize({ gpus: null }, 0).gpus), [])
})

test("spend figures pass through, missing ones stay null", () => {
  const s = r.summarize({ spentMonth: 31.2, spentToday: 0, monthPods: "x" }, 0)
  assert.equal(s.spentMonth, 31.2)
  assert.equal(s.spentToday, 0)
  assert.equal(s.monthPods, null)
  assert.equal(s.monthStorage, null)
})

test("pods in runpodctl 3.2.0's own shape get their GPU name, cost and uptime", () => {
  // Field for field what `runpodctl pod list --all -o json` prints (cmd/pod/list.go at v3.2.0).
  const pods = [
    { id: "a1", name: "train", desiredStatus: "RUNNING", runtimeStatus: "running", imageName: "x", gpuId: "NVIDIA GeForce RTX 4090", gpuCount: 1, volumeInGb: 20, costPerHr: 0.69, createdAt: "2026-12-12T00:00:00Z", uptimeSeconds: 7260 },
    { id: "b2", name: "big", desiredStatus: "RUNNING", runtimeStatus: "initializing", imageName: "x", gpuId: "NVIDIA H100 80GB HBM3", gpuCount: 2, volumeInGb: 20, costPerHr: 5.38 },
    { id: "c3", name: "cpu-box", desiredStatus: "EXITED", runtimeStatus: "stopped", imageName: "x", gpuCount: 0, volumeInGb: 0 }
  ]
  const gpus = [{ gpuId: "NVIDIA GeForce RTX 4090", displayName: "RTX 4090" }]
  const s = r.summarize({ pods, gpus }, 0)
  assert.deepEqual(plain(s.pods.map((p) => [p.name, p.status, p.gpu, p.costPerHr, p.uptime])), [
    ["train", "running", "RTX 4090", 0.69, 7260],
    ["big", "starting", "2× H100 80GB HBM3", 5.38, null],
    ["cpu-box", "stopped", "CPU", null, null]
  ])
  assert.equal(s.runningPods, 2)
})

test("a GPU with only a Community Cloud price says so, and a dearer Community price is left out", () => {
  const only = r.gpuOffer({ displayName: "RTX 5090", communityPricePerHr: 0.69, securePricePerHr: null, stockStatus: "Medium" })
  assert.deepEqual(plain(only), { name: "RTX 5090", memory: null, price: 0.69, community: null, communityOnly: true, stock: "medium" })
  const dearer = r.gpuOffer({ displayName: "L40S", communityPricePerHr: 1.2, securePricePerHr: 0.99, stockStatus: "High" })
  assert.equal(dearer.price, 0.99)
  assert.equal(dearer.community, null)
  assert.equal(r.gpuOffer({ displayName: "X", securePricePerHr: 0, communityPricePerHr: "0.5" }).price, 0.5)
})

test("stock fills the console's three bars", () => {
  assert.deepEqual(["high", "medium", "low", "none", "odd"].map((s) => r.stockBars(s)), [3, 2, 1, 0, 0])
})

test("the bar label follows the barLabel setting", () => {
  const running = r.summarize({ balance: 3.64, spendPerHr: 0.16 }, 0)
  const idle = r.summarize({ balance: 3.64, spendPerHr: 0 }, 0)
  assert.deepEqual(plain(r.barText("Spend rate", running)), { kind: "perHour", value: 0.16 })
  assert.equal(r.barText("Spend rate", idle), null)
  assert.deepEqual(plain(r.barText("Balance", idle)), { kind: "money", value: 3.64 })
  assert.equal(r.barText("Balance", r.summarize({}, 0)), null)
  assert.equal(r.barText("Icon", running), null)
  // An unknown value, say from an older shell.json, falls back to the spend rate.
  assert.deepEqual(plain(r.barText("whatever", running)), { kind: "perHour", value: 0.16 })
})

test("network volumes get a monthly price from Runpod's catalog rates", () => {
  const s = r.summarize({ volumes: [
    { id: "v2", name: "models", size: 100, dataCenter: "EU-RO-1", type: "STANDARD" },
    { id: "v1", name: "big", size: 2048, dataCenter: "US-KS-2" },
    { id: "v3", name: "fast", size: 50, dataCenter: "US-TX-3", type: "HIGH_PERFORMANCE" },
    { id: "v4", name: "<b>odd</b>", size: "x" },
    "junk"
  ] }, 0)
  assert.deepEqual(plain(s.volumes.map((v) => [v.name, v.size, v.dataCenter, v.highPerformance, v.monthly === null ? null : +v.monthly.toFixed(2)])), [
    ["<b>odd</b>", null, "", false, null],
    ["big", 2048, "US-KS-2", false, 184.32],
    ["fast", 50, "US-TX-3", true, 7],
    ["models", 100, "EU-RO-1", false, 9]
  ])
  assert.equal(r.summarize({}, 0).volumes, null)
})

test("a stopped pod's volume disk costs $0.20/GB/month; running pods and empty disks show none", () => {
  const s = r.summarize({ pods: [
    { id: "a", name: "kept", desiredStatus: "EXITED", runtimeStatus: "stopped", volumeInGb: 50, costPerHr: 0.24 },
    { id: "b", name: "bare", desiredStatus: "EXITED", runtimeStatus: "stopped", volumeInGb: 0 },
    { id: "c", name: "live", desiredStatus: "RUNNING", runtimeStatus: "running", volumeInGb: 50 }
  ] }, 0)
  const by = Object.fromEntries(s.pods.map((p) => [p.name, p.storageMonthly]))
  assert.equal(by.kept, 10)
  assert.equal(by.bare, null)
  assert.equal(by.live, null)
})

test("a pod row offers stop while it runs, start once stopped, and nothing otherwise", () => {
  assert.equal(r.podAction({ id: "abc123", status: "running" }), "stop")
  assert.equal(r.podAction({ id: "abc123", status: "starting" }), "stop")
  assert.equal(r.podAction({ id: "abc123", status: "stopped" }), "start")
  assert.equal(r.podAction({ id: "abc123", status: "error" }), "")
  assert.equal(r.podAction({ id: "abc123", status: "unknown" }), "")
  assert.equal(r.podAction({ id: "BAD id", status: "running" }), "")
  assert.equal(r.podAction(null), "")
})

test("action errors have their own explanations", () => {
  assert.equal(r.errorKey("READ_ONLY"), "error.readOnly")
  assert.equal(r.errorKey("NOT_FOUND"), "error.notFound")
  assert.equal(r.errorKey("WRONG_STATE"), "error.wrongState")
})

const rows = [
  { kind: "pods", date: "2026-12-02", id: "abc123", amount: 0.43 },
  { kind: "storage", date: "2026-12-02", id: "v1", amount: 0.1 },
  { kind: "serverless", date: "2026-12-12", id: "e1", amount: "0.25" },
  { kind: "pods", date: "2026-12-12", id: "abc123", amount: 1 },
  { kind: "pods", date: "2026-12-12", id: "zzz999", amount: 2 },
  // Last month (in the last 30 days, not in the month), a day still to
  // come, odd kinds, ids and amounts: all dropped from the month.
  { kind: "pods", date: "2026-11-30", id: "abc123", amount: 5 },
  { kind: "pods", date: "2026-12-20", id: "abc123", amount: 5 },
  { kind: "gpu", date: "2026-12-02", amount: 5 },
  { kind: "pods", date: "2026-12-03", id: "BAD id", amount: 1 },
  { kind: "pods", date: "2026-12-04", id: "abc123", amount: -3 },
  { kind: "pods", date: "2026-12-04", id: "abc123", amount: true },
  null, "text",
]

test("the month comes by UTC day, every day of it, later days marked future", () => {
  const m = plain(r.monthBilling(rows, "2026-12-12"))
  assert.equal(m.count, 31)
  assert.equal(m.today, 12)
  assert.equal(m.days.length, 31)
  assert.deepEqual(m.days[1], { day: 2, pods: 0.43, serverless: 0, storage: 0.1, total: 0.53, future: false })
  assert.equal(m.days[11].total, 3.25)
  // A pod id that is not Runpod's shape counts toward the day, never as a pod.
  assert.equal(m.days[2].total, 1)
  assert.equal(m.days[12].future, true)
  assert.equal(m.days[19].total, 0)
  assert.equal(m.max, 3.25)
  assert.equal(r.monthBilling(rows, "2026-02-12").count, 28)
  assert.equal(r.monthBilling(rows, "2028-02-12").count, 29)
})

test("each pod's month is ranked, most first, day by day", () => {
  const m = r.monthBilling(rows, "2026-12-12")
  assert.deepEqual(plain(m.pods.map((p) => [p.id, p.total])), [["zzz999", 2], ["abc123", 1.43]])
  const pod = r.podMonth(m, "abc123")
  assert.equal(pod.days[1], 0.43)
  assert.equal(pod.days[11], 1)
  assert.equal(r.podMonth(m, "nope"), null)
  assert.equal(r.podMonth(null, "abc123"), null)
})

test("the last 30 days end today, reach back over the month's start, and count every kind", () => {
  const w = plain(r.recentBilling(rows, "2026-12-12"))
  assert.equal(w.count, 30)
  assert.equal(w.today, 30)
  assert.equal(w.days.length, 30)
  assert.equal(w.days[0].date, "2026-11-13")
  assert.equal(w.days[0].day, 13)
  assert.equal(w.days[29].date, "2026-12-12")
  // November 30 is in the window; December 20 is not yet.
  assert.equal(w.days[17].date, "2026-11-30")
  assert.equal(w.days[17].total, 5)
  assert.equal(w.days.some((d) => d.future), false)
  assert.equal(w.max, 5)
  assert.deepEqual(plain(w.pods.map((p) => [p.id, p.total])), [["abc123", 6.43], ["zzz999", 2]])
  assert.equal(r.podMonth(w, "abc123").days[17], 5)
  // Across a year's end, and a leap day.
  assert.equal(r.recentBilling([], "2027-01-05").days[0].date, "2026-12-07")
  assert.equal(r.recentBilling([], "2028-03-01").days[28].date, "2028-02-29")
  assert.equal(r.recentBilling(rows, "2026-02-30"), null)
  assert.equal(r.recentBilling(rows, undefined), null)
})

test("a missing or odd today gives no month", () => {
  assert.equal(r.monthBilling(rows, undefined), null)
  assert.equal(r.monthBilling(rows, "12/12/2026"), null)
  assert.equal(r.monthBilling(rows, "2026-13-01"), null)
  assert.equal(r.monthBilling(rows, "2026-02-30"), null)
  assert.equal(r.monthBilling("nope", "2026-12-12").max, 0)
})

test("how long the balance lasts turns warning under a day and urgent under two hours", () => {
  assert.equal(r.runwayLevel(100, false), "")
  assert.equal(r.runwayLevel(23, false), "warning")
  assert.equal(r.runwayLevel(1.5, false), "urgent")
  assert.equal(r.runwayLevel(100, true), "urgent")
  assert.equal(r.runwayLevel(null, false), "")
})

test("the Deploy board lists every GPU once, in stock first, cheapest first", () => {
  const board = plain(r.gpuBoard([
    { displayName: "B", securePricePerHr: 2, stockStatus: "High" },
    { displayName: "A", securePricePerHr: 1, available: false },
    { displayName: "C", securePricePerHr: 0.5, communityPricePerHr: 0.3, stockStatus: "Low" },
    { displayName: "C", securePricePerHr: 9, stockStatus: "Low" },
    { displayName: "D", communityPricePerHr: 0.4, stockStatus: "Medium" },
    { displayName: "", securePricePerHr: 1 },
    { displayName: "E" },
    null,
  ]))
  assert.deepEqual(board.map((g) => g.name), ["D", "C", "B", "A"])
  assert.equal(board[0].communityOnly, true)
  assert.equal(board[3].stock, "none")
  assert.deepEqual(plain(r.gpuBoard(null)), [])
})

test("a pod carries what its page shows, blank when runpodctl leaves it out", () => {
  const [pod] = r.normalizePods([{ id: "p1", name: "x", runtimeStatus: "running", dataCenterId: "EU-RO-1", containerDiskInGb: 20, volumeInGb: 50, vcpuCount: 16, memoryInGb: 62.4 }], {})
  assert.deepEqual([pod.dataCenter, pod.vcpus, pod.memory, pod.containerDisk, pod.volumeDisk], ["EU-RO-1", 16, 62, 20, 50])
  const [bare] = r.normalizePods([{ id: "p2", runtimeStatus: "running", containerDiskInGb: "lots", volumeInGb: 0 }], {})
  assert.deepEqual([bare.dataCenter, bare.vcpus, bare.containerDisk, bare.volumeDisk], ["", null, null, null])
})

test("a running pod carries how busy it is: CPU and RAM, and GPU with a GPU", () => {
  // On a GPU pod Runpod gives CPU as a share already, and its GPU memory
  // figure (the memory bus) is left out.
  const usage = { cpu: 38, memory: 22, gpu: 94, gpuMemory: 140 }
  const [gpuPod] = r.normalizePods([{ id: "p1", runtimeStatus: "running", gpuId: "NVIDIA A100-SXM4-80GB", gpuCount: 1, vcpuCount: 32, usage }], {})
  assert.deepEqual(plain(gpuPod.usage), { hasGpu: true, cpu: 38, memory: 22, gpu: 94 })
  // On a CPU pod it counts 100 for each busy vCPU: 304 on 4 vCPUs is 76%.
  const [cpuPod] = r.normalizePods([{ id: "p2", runtimeStatus: "running", vcpuCount: 4, gpuCount: 0, usage: { cpu: 304, memory: 22, gpu: 50 } }], {})
  assert.deepEqual(plain(cpuPod.usage), { hasGpu: false, cpu: 76, memory: 22, gpu: null })
  const [unsized] = r.normalizePods([{ id: "p6", runtimeStatus: "running", gpuCount: 0, usage: { cpu: 304, memory: 22 } }], {})
  assert.deepEqual(plain(unsized.usage), { hasGpu: false, cpu: null, memory: 22, gpu: null })
  const [stopped] = r.normalizePods([{ id: "p3", desiredStatus: "EXITED", gpuCount: 0, vcpuCount: 4, usage }], {})
  assert.equal(stopped.usage, null)
  const [junk] = r.normalizePods([{ id: "p4", runtimeStatus: "running", gpuCount: 0, vcpuCount: 4, usage: { cpu: "busy", memory: -3 } }], {})
  assert.equal(junk.usage, null)
  const [none] = r.normalizePods([{ id: "p5", runtimeStatus: "running", gpuCount: 0 }], {})
  assert.equal(none.usage, null)
})

test("a pod that cost under half a cent this month is left out of the ranking", () => {
  const m = r.monthBilling([
    { kind: "pods", date: "2026-12-02", id: "abc123", amount: 0.004 },
    { kind: "pods", date: "2026-12-02", id: "def456", amount: 0.02 },
  ], "2026-12-12")
  assert.deepEqual(plain(m.pods.map((p) => p.id)), ["def456"])
  assert.equal(m.days[1].total, 0.024)
})

test("an endpoint carries its GPUs, scaling and workers, counted by state", () => {
  const s = r.summarize({
    gpus: [{ gpuId: "NVIDIA GeForce RTX 4090", displayName: "RTX 4090" }],
    endpoints: [{
      id: "e1", name: "worker-vllm", workersMin: 0, workersMax: 3, gpuCount: 1, idleTimeout: 5,
      scalerType: "QUEUE_DELAY", scalerValue: 4, locations: "EU-RO-1,US-TX-3",
      gpuTypeIds: ["NVIDIA GeForce RTX 4090", "NVIDIA GeForce RTX 4090", "NVIDIA L40S"],
      workers: [
        { status: "RUNNING", gpuTypeId: "NVIDIA GeForce RTX 4090", uptimeSeconds: 300 },
        { status: "IDLE", gpuTypeId: "NVIDIA GeForce RTX 4090" },
        { status: "SOMETHING_NEW" }
      ]
    }]
  })
  const e = plain(s.endpoints[0])
  assert.deepEqual(e.gpus, ["RTX 4090", "L40S"])
  assert.equal(e.scaler, "QUEUE_DELAY")
  assert.equal(e.locations, "EU-RO-1, US-TX-3")
  assert.deepEqual([e.workers.busy, e.workers.idle, e.workers.total], [1, 1, 2])
  assert.deepEqual(e.workers.list[0], { state: "busy", gpu: "RTX 4090", uptime: 300 })
  assert.equal(r.summarize({ endpoints: [{ id: "e2", name: "x" }] }).endpoints[0].workers, null)
})

test("global volumes follow the network ones, with their date and no price", () => {
  const s = r.summarize({
    volumes: [{ id: "v1", name: "models", size: 100, dataCenter: "EU-RO-1", type: "STANDARD" }],
    globalVolumes: [{ id: "g1", name: "datasets", createdAt: "2026-12-01T10:00:00Z" }]
  })
  assert.deepEqual(plain(s.volumes).map((v) => [v.kind, v.name, v.monthly, v.created || ""]), [["network", "models", 9, ""], ["global", "datasets", null, "2026-12-01"]])
  assert.equal(s.volumesFailed, false)
  assert.equal(r.summarize({ volumes: [], globalVolumes: null }).volumesFailed, true)
  assert.equal(r.summarize({ volumes: null, globalVolumes: null }).volumes, null)
})

test("each endpoint's and volume's month is kept for its page", () => {
  const m = r.monthBilling([
    { kind: "serverless", date: "2026-12-02", id: "e1", amount: 0.5 },
    { kind: "serverless", date: "2026-12-03", id: "e1", amount: 0.25 },
    { kind: "storage", date: "2026-12-03", id: "v1", amount: 0.3 },
    { kind: "storage", date: "2026-12-03", id: "", amount: 0.1 }
  ], "2026-12-12")
  const e = plain(r.itemMonth(m, "serverless", "e1"))
  assert.equal(e.total, 0.75)
  assert.deepEqual(e.days.slice(0, 3), [0, 0.5, 0.25])
  assert.equal(r.itemMonth(m, "storage", "v1").total, 0.3)
  assert.equal(r.itemMonth(m, "storage", "e1"), null)
  assert.equal(r.itemMonth(null, "storage", "v1"), null)
})


test("a running pod's history fills 24 five-minute slots, oldest first", () => {
  const history = [null, { cpu: 100, memory: 20, gpu: 90, gpuMemory: 70 }, { cpu: 50, memory: 21, gpu: 95, gpuMemory: 71 }]
  const [pod] = r.normalizePods([{ id: "p1", runtimeStatus: "running", gpuId: "NVIDIA A100-SXM4-80GB", gpuCount: 1, vcpuCount: 32, history }], {})
  assert.equal(pod.history.gpu.length, 24)
  assert.deepEqual(plain(pod.history.gpu.slice(-3)), [null, 90, 95])
  assert.deepEqual(plain(pod.history.cpu.slice(-2)), [100, 50])
  assert.deepEqual(plain(pod.history.gpu.slice(0, 21)), new Array(21).fill(null))
  assert.equal(pod.history.gpuMemory, undefined)
  const long = Array.from({ length: 30 }, (_, i) => ({ memory: i }))
  const [cpuPod] = r.normalizePods([{ id: "p2", runtimeStatus: "running", gpuCount: 0, vcpuCount: 4, history: long }], {})
  assert.deepEqual(plain(cpuPod.history.memory.slice(0, 2)), [6, 7])
  assert.deepEqual(plain(cpuPod.history.gpu), new Array(24).fill(null))
  const [stopped] = r.normalizePods([{ id: "p3", desiredStatus: "EXITED", gpuCount: 0, history }], {})
  assert.equal(stopped.history, null)
  const [empty] = r.normalizePods([{ id: "p4", runtimeStatus: "running", gpuCount: 0, history: [null, "junk"] }], {})
  assert.equal(empty.history, null)
})
