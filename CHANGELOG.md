# Changelog

## 0.8.12 — 2026-12-14

- A running pod shows how hard it is working with the console's gauges,
  open at the bottom with its percent inside (the LOAD and MEM heads name them). A gauge stays quiet
  until its share reaches 85%, then takes the accent colour, so colour
  means busy.
  - On the overview, two per pod, under LOAD and MEM heads beside PODS: GPU
    and RAM, or CPU and RAM on a CPU pod. They take the place of the pod's
    price (its page and the spend rate still give it), and its detail line
    drops the word "Running" (the gauges say it).
  - Disk has no gauge: Runpod's API does not report it.
- A running pod's page graphs how busy it has been over the last two hours
  (or since its first read), every share a line on one 0–100% graph, read
  every five minutes: GPU in the accent, CPU in the text colour, RAM
  fainter. Above it, each named with its value now,
  or at the moment under the pointer, which a rule and a dot on each line
  mark and whose time shows on the axis below. Nothing in it changes size,
  so hovering never moves the panel.
  Runpod reports only the share now, so `bin/runpod` keeps each read, for
  two hours, in `~/.local/state/yamz8.runpod/usage-history.json`, which
  never leaves the machine. A stopped pod shows its last 30 days' spend
  instead. The demo's running pods come with two made-up hours of it.
- Under the graph, two quiet lines with no heading: vCPU and memory, and
  Disk. The header
  says it all in one line: `A100 SXM · $2.19/hr · up 1 h` while it runs,
  `Stopped · L40S · $8.00/mo` while it does not. Its stats, image, id and
  data center are gone; the console, a click away, has them.
- Every page opens the same way: the header, then the last 30 days' chart
  at one height and in one place, so only what is under it changes as you
  move between pages. Its corner always means the same: the 30 days' total,
  or the day under the pointer (on Billing, also the day the arrow keys or
  a click picked).
  - The overview's chart takes the place of its three numbers. Its header
    gives the balance and how long it lasts at the running pods' rate
    (with nothing running, when it was read). The spend rate stays in the
    bar's tooltip; a click on the chart opens Billing.
  - An endpoint's and a volume's stats move under the chart.
  - No rule under the chart: space alone parts it from what follows.
- On the Billing chart only today and the day in hand stand at full
  strength, the rest faded.
- runpodctl 3.2.0 does not report usage, so this is the one read that goes
  around it: a read-only query to Runpod's GraphQL API with the same key,
  sent to `https://api.runpod.io/graphql` only, the key in a header through
  stdin, and only while a pod runs. If it fails, the rings are left out.
- On a CPU pod Runpod counts CPU as 100% per busy vCPU; the panel shares it
  out over the pod's vCPUs, which `pod get` now passes on. On a GPU pod the
  figure is a share already (checked against the console on a live pod).
- No VRAM gauge or line: Runpod's API gives GPU memory as how busy the
  memory bus is, not how much VRAM is used, so showing it as VRAM was wrong.
- The demo's running pods show usage from a loop sweep (the A100's GPU) and
  a Blender render (the CPU pod's CPU).

## 0.8.11 — 2026-12-14

- The Billing page is shorter and says each thing once:
  - The row of three numbers (this month, daily average, at this pace) is
    gone, and with it the daily average and pace.
  - This month's total sits at the head of BY POD. The split by kind, under
    THIS MONTH, shows only when more than one kind cost something.
  - Its chart is the same block as a pod's page has: the same height, with
    the day in hand and its amount in the corner (the UTC note and the axis
    are gone). Under it, the day's split by kind shows only when the last 30
    days went to more than one kind, so walking the days never changes the
    page's height.
  - It goes back with the arrow like every other page; the ✕ is gone.
- A pod's page no longer repeats itself: the GPU row (it is in the header)
  and the uptime in the header (it is the page's own number) are gone.
  Its image shows as the image and its version (`runpod/pytorch:1.0.2`),
  without the build details after the version that made the line run long.
- With the demo data, the overview, Billing and pod pages now come out the
  same height to within a few pixels.
- The demo data is checked against Runpod's catalog and pricing docs: the
  A100 SXM's and L40S's vCPUs and memory, a data center that offers both
  and the CPU pods (EUR-IS-1), and daily costs worked out from each pod's
  price and disk sizes, including a stopped pod's volume disk at $0.20/GB a
  month.
- The demo pods are named after Omarchy themes (jade-horse, matte-black,
  everforest, solitude), and its "today" is Monday 14 December.

## 0.8.10 — 2026-12-14

- The demo data follows a real rendering workflow instead of a sample of
  Runpod's featured resources: a loop sweep on an A100 and a Blender render on
  a CPU pod running, an ffmpeg encode on a CPU pod and a loop pass on an L40S
  stopped, and the spend of a few render days over the last 30. It has no
  endpoints or volumes.

## 0.8.9 — 2026-12-14

- The panel's separators are all the same thickness. At a fractional display
  scale (such as 1.25) Omarchy's one-pixel separator drew one or two device
  pixels thick depending on where it fell, so the rule under the header could
  look heavier than the one under the numbers. The panel now draws its own,
  in the same colour, a whole number of device pixels thick (`RunpodRule.qml`).

## 0.8.8 — 2026-12-13

- Every chart (Billing, a pod, an endpoint, a volume) shows the last 30 days,
  today last, under the title LAST 30 DAYS. A calendar month's chart was
  mostly empty early in the month. The numbers above the charts still count
  this month, as Runpod's billing does; a pod's, endpoint's or volume's
  chart gives its 30 days' total in its corner.
- Billing is read from 29 days back (or the 1st of the month, if that is
  earlier), and the month totals count this month's days only.
- The demo data goes back to November 13, so its charts are full too.

## 0.8.7 — 2026-12-13

- Serverless endpoints and volumes have pages of their own, as pods do:
  `Enter` on any row now opens a page in the panel instead of the console.
  - An endpoint's page: workers up out of its maximum, spend today and this
    month, its daily chart, each worker that is up (state, GPU, uptime), and
    its GPUs, worker limits, idle timeout, scaling, data centers and id.
    `o` opens that endpoint in the console, not the Serverless list.
  - A volume's page: size, monthly price, this month's cost and chart, type,
    data center and id.
- The overview counts each endpoint's busy and running workers, read with
  `serverless list --include-workers`. When that read fails, the endpoints
  still show, without their workers.
- Global volumes are listed under Storage, after the network volumes.
- Fixed: serverless spend was not tied to its endpoint (runpodctl names it
  `serverlessId`), so it counted in the totals but no endpoint could show it.
- Fixed: a high-performance network volume was priced as standard, since
  runpodctl's volume list leaves the type out. The type now comes from the
  volume's billing, which splits standard and high-performance storage.
- The helper passes on only the fields the panel shows for pods and
  endpoints, so a later runpodctl that adds fields (environment variables,
  say) adds nothing to what reaches the shell. It never asks for an
  endpoint's container settings.

## 0.8.6 — 2026-12-13

- Demo mode: with `~/.local/state/yamz8.runpod/demo.json` in place, the panel
  shows that file instead of the account, asks Runpod nothing, and stop and
  start change nothing. `docs/demo-data.json` is the made-up account the
  pictures use, and the README says how to switch it on and off.
- The demo account follows what Runpod features today: the newest official
  PyTorch image (CUDA 13.2), the Hub's ComfyUI worker beside vLLM, a stopped
  A100 SXM in EU-RO-1 where that GPU is stocked, and pod ids in Runpod's
  shape.

## 0.8.5 — 2026-12-13

- The bar shows the Runpod icon alone by default. The spend rate or the
  balance beside it is now an option (`barLabel`), no longer the default.

- Network volumes are priced from Runpod's data-center catalog: $0.09/GB a
  month on standard storage (it was $0.07 from the docs) and $0.14 on
  high-performance, which had no price before. The catalog is flat at any
  size, so the cheaper rate past 1 TB is gone.
- The demo and screenshots use pods, images, GPUs and prices that match
  Runpod's live catalog: RTX 4090 pods at $0.89/hr (Secure), the official
  ComfyUI and PyTorch images, and the vLLM worker for serverless.

## 0.8.4 — 2026-12-13

- While the panel is open, the bar's open-panel line sits under the Runpod
  icon alone, as it does under the icons beside it, instead of stretching
  under the money too.
- The README opens with a short demo, and its screenshots are retaken.

## 0.8.3 — 2026-12-13

- The settings section leaves the Billing page; settings stay in Omarchy's
  own settings. With it gone the corner button is a chart that opens
  Billing (the gear would have promised settings), and the page is called
  Billing again.

## 0.8.2 — 2026-12-13

- The Account page may grow to the screen's height, so its settings show
  whole instead of being cut at the bottom. Other pages keep their cap and
  scroll.

## 0.8.1 — 2026-12-13

- A lighter end to the Account page: the note that Runpod bills in UTC and
  about an hour behind moves up beside the daily chart's header, and the
  rule before Settings goes, so the costs by pod lead straight into them.

## 0.8.0 — 2026-12-13

- Billing moves off the overview, behind a gear in the corner, as GoDaddy's
  settings are and as Runpod's console keeps billing under your account.
  The Account page holds this month (with the daily chart, the split and
  each pod's cost) and then the plugin's settings as they stand: refresh,
  low-balance warning, what sits beside the icon, and stop and start. The
  gear turns into a ✕ that closes it; Esc does too.
- `b`, a click on the balance (or on this month while idle), and
  `omarchy-shell yamz8.runpod billing` open it as well.
- The overview is now the headline numbers, Pods, Serverless and Storage,
  and Deploy while nothing runs. No more "December" row to press.
- `j` past the last row scrolls the page to its end, so everything below
  the rows can be reached from the keyboard.
- A pod no longer on the account is named by its id ("Removed pod ·
  6j4x8t…"), and a pod that cost under half a cent is left out of the
  ranking instead of showing $0.00.

## 0.7.0 — 2026-12-12

- The overview follows the console's sidebar: Pods, Serverless, Storage,
  then Billing as a single row (the month, today's spend, and the month's
  total while the headline numbers show how long the balance lasts). The
  daily chart and the split bar live on the Billing page, one Enter away.
- `bin/runpod` adds up billing rows for the same day and pod before it caps
  them, so a busy account's chart and per-pod costs still add up to the
  month.
- "At this pace" waits for the second day of the month instead of
  stretching a part of one day over thirty.
- No more grow-in animation on the charts: a page the keyboard opens many
  times a day should just appear.

## 0.6.0 — 2026-12-12

The panel's look and its depth, planned as 0.5.0 and 0.6.0 and shipped
together.

- Pages inside the panel. `Enter` or a click on a pod, on Billing or on a
  GPU opens its page; `Esc`, `Backspace` or the back arrow returns, with
  the cursor where it was. `o` and the corner button open the console page
  for what is in view.
  - Billing: this month, the daily average and the month at that pace; a
    daily chart split into pods, serverless and storage, whose days the
    arrow keys walk; the split bar; and each pod's cost this month, ranked.
  - A pod: price, uptime, cost this month, its own daily chart, and its
    details (GPU, vCPU and memory, disks, data center, image, id), with
    stop or start when `allowActions` is on.
  - Deploy: every GPU Runpod lists, in stock and cheapest first, with
    Secure and Community Cloud in columns.
- Charts on the overview: a bar per day of this month in Billing (today in
  the accent, the day under the pointer read out), and a split bar with a
  legend for what the month went to, when more than one kind cost
  something. Bars grow in as the panel opens, unless animations are off.
- One left edge: section headers, names, labels and charts line up, and a
  row's highlight reaches into the panel's padding instead. Every section
  has the same space above it; rules only after the headline numbers and
  before Deploy.
- While nothing runs, the third headline number is this month's spend, not
  a dash. How long the balance lasts is in the warning colour under a day
  and urgent under two hours.
- Deploy on the overview is one line per GPU; Community Cloud's price shows
  on the line in hand, and the header says how many more the page has.
- Names are a little heavier than the details under them. Today's spend is
  left out while it is nothing.
- `bin/runpod` passes this month's billing rows by day, kind and pod
  (`billDays`) and the UTC date (`today`).
- New README screenshots, from a made-up account.

## 0.4.0 — 2026-12-12

- New Storage section: each network volume with its size, data center and
  monthly cost, opening the console's Storage page.
- A stopped pod shows what its volume disk still costs a month.
  Prices are Runpod's published rates ($0.20/GB for a stopped pod's volume
  disk, $0.07/GB for a standard volume, $0.05/GB beyond 1 TB); none is
  guessed for high-performance volumes.
- Stop and start, off by default (`allowActions`). `s` or a row's button
  asks first, a start with its hourly price; Enter or a second click
  confirms, Esc or moving away cancels. The helper re-reads the pod and acts
  only if it is still in the state the action is for, one pod by Runpod's
  own id. A read-only key says so in the row. Create and delete stay out.
- The panel may grow to 680 points tall, as several built-in panels do, so
  a volume, the GPU board or a few pods fit without scrolling.
- Icons in rows sit in a fixed-width column, so names line up.
- New README screenshots, from a made-up account.

## 0.3.5 — 2026-12-12

- A pod up for under a minute says "up <1 min", not "up 0 min".
- Checked with a real running pod (status, GPU, uptime, price, the billing
  note, keyboard moving onto Billing) and in a light theme (Flexoki Light).

## 0.3.4 — 2026-12-12

- Fix: a running pod could show as Starting, with no uptime. Checked with a
  real pod: minutes after its container started, runpodctl 3.2.0's
  `pod list` still had it initializing (awaiting_container) with no
  uptime, while `pod get` had it running for 288 seconds. Each pod meant
  to be running, up to ten, is now also read on its own, side by side, and
  its status and uptime win. Ids that are not Runpod's lowercase letters
  and digits are never passed on, and a failed read keeps the list's
  answer.

## 0.3.3 — 2026-12-12

Speaks the console's language, in Omarchy's look.

- GPU prices match the console's Deploy page: the Secure Cloud price, with
  Community Cloud's beside it when cheaper. Before, the panel showed the
  cheaper Community price alone, so clicking through showed a different
  number.
- Stock is the console's three-bar meter, drawn in the theme's accent.
- The console's words: Spend rate (was Burn), Billing (was Spent), Deploy
  (was GPUs now), and "GB VRAM".
- Sections follow the console's sidebar: Pods, Serverless, then Billing.
- Every part opens its own console page on console.runpod.io (the old
  www.runpod.io/console links): Billing and the balance open Billing, a GPU
  opens Deploy, the header opens Home. Billing and the GPUs are rows the
  keyboard moves through too.
- While something is spending, Billing says Runpod bills about an hour
  behind, by UTC day, so a new pod missing from Today does not look wrong.
- New setting `barLabel`: the spend rate (default), the balance always, or
  the icon alone.

## 0.3.2 — 2026-12-12

- Fix: a real pod showed no GPU. runpodctl 3.2.0 prints a flat `gpuId`
  ("NVIDIA GeForce RTX 4090"), which the card did not read; earlier test
  pods had used a nested shape that runpodctl never prints. The id is now
  mapped to Runpod's short name from the GPU list ("RTX 4090"), falling
  back to dropping the vendor words; a pod with no GPU says CPU.
- Running pods say how long they have been up (runpodctl's uptimeSeconds).
- A test pins the exact field set of `runpodctl pod list --all -o json` at
  v3.2.0, and the README screenshot is rendered from that shape.

## 0.3.1 — 2026-12-12

- While the account loads, the headline numbers show as dim dashes, so the
  card opens at its final shape instead of growing into it.
- No stray or doubled rules when billing or GPU prices fail to load, and a
  card with nothing else to show says "No pods or serverless endpoints".
- README screenshot (made-up account numbers, live GPU prices). Checked in
  a dark and a light theme, and in the loading, out-of-date, not-connected,
  part-failed and long-list states.

## 0.3.0 — 2026-12-12

- The panel leads with three headline numbers: balance, burn rate and how
  long the balance lasts, the urgent ones in red.
- New: what you spent today and this month, from Runpod's billing, split
  into pods, serverless and storage when more than one of them cost
  something.
- New: while nothing runs, a board of six common GPUs with their cheapest
  hourly price right now and Runpod's stock level, for choosing what to
  start. It steps aside while pods run, so the panel stays scroll-free.
- The helper runs its read commands side by side; a refresh takes about two
  seconds. Billing or GPU prices that fail to load are left out, never
  shown as zero.

## 0.2.5 — 2026-12-11

- Tidier panel, compared side by side with Omarchy's Tailscale and
  Bluetooth panels: one control in the header corner (open the console;
  the panel refreshes when it opens, and r and right-click still do), the
  low balance shown once in red instead of twice, counts inline as the
  built-ins write them ("PODS · 4"), and sections only when they have
  something in them, with a single line when nothing runs.

## 0.2.4 — 2026-12-11

- The mark is now Runpod's outline cube (icon_square_white.svg) with its
  lines thickened a touch, on the bar and in the panel header. Compared on
  the bar, the solid mark read as a heavy block beside Omarchy's line icons
  and its inner cuts blurred; the plain outline was a pixel thin and faint.

## 0.2.3 — 2026-12-11

- The bar and the panel header show Runpod's own mark, drawn as one shape at
  the bar's icon size and tinted by the theme, as the GoDaddy plugin does.
  The Nerd Font expansion-card glyph it replaces was wide and flat, about
  half the height of the icons beside it.

## 0.2.2 — 2026-12-11

- Long lists no longer spill past the panel: the content scrolls as one
  inside the 560-pixel cap, as Omarchy's Dropbox panel does, and the
  keyboard cursor scrolls its row into view.
- Pods and endpoints sort with the numbers in their names in order
  (run-4 before run-10).

## 0.2.1 — 2026-12-11

- A refresh that fails after an earlier one worked now says so: the error
  box shows above the last numbers, the header reads "Out of date", and the
  tooltip names the error. Before, the old numbers stayed up silently.
- With no account loaded, the header reads "Not connected" instead of
  repeating the error box.

## 0.2.0 — 2026-12-11

- The card is now a panel built like Omarchy's own: 380 wide, a hero with
  refresh and console buttons, label/value pairs, section headers with
  counts, and rows with a keyboard cursor. Rows open Runpod's console.
- The bar shows the icon alone, as the built-in widgets do, with the hourly
  spend beside it only while pods run. The label holds still while the panel
  is open, so the panel doesn't jump.
- Running pods are a filled dot, stopped ones hollow, failed ones red.
- Keys: arrows, Enter, r, o, Esc, Tab; IPC open/close/toggle.

## 0.1.0 — 2026-12-11

- First release: balance or hourly spend on the bar, a card with pods and
  serverless endpoints, low-balance and failed-pod warnings. Read-only,
  through runpodctl.
