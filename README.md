# Runpod for Omarchy

![A demo of the Runpod panel: the overview, a pod's page and Billing, walked from the keyboard (made-up account)](docs/demo.gif)

![The Runpod panel's overview with two pods running and their load, and the Billing page beside it (made-up account)](docs/panel.png)

Your [Runpod](https://www.runpod.io) account from the Omarchy bar.

- **On the bar:** the Runpod icon, alone. The `barLabel` setting can add the
  spend rate while pods run (`$1.78/hr`), or the balance, as the console's
  top bar does. It turns the urgent colour when
  the balance drops below a threshold (default $5) or a pod is in an error
  state.
- **Click:** a panel built like Omarchy's own, in your theme's colours, that
  speaks the console's language. Every page opens the same way: a header,
  then a chart of the last 30 days' spend at the same height and place,
  with their total in its corner (or the day under the pointer). On the
  overview the header gives the balance and how long it lasts, and a click
  on the chart opens Billing. Then, in the order of the console's
  sidebar: every pod (status, GPU, how long it has been up, price per hour,
  or for a stopped pod what its disk still costs a month; a running pod
  shows how hard it is working instead of its price, with two of the
  gauges under LOAD and MEM: GPU and RAM, or CPU and RAM on a CPU pod), your
  serverless
  endpoints (how many workers are up and busy), and Storage (each network
  volume, its size, data center and monthly cost, then each global volume). While nothing runs, Deploy lists six common GPUs one line
  each, with the console's three-bar stock meter and its Secure Cloud
  price; the line in hand adds Community Cloud's.
- **Billing:** the chart button in the corner (or `b`, the balance, or
  `omarchy-shell yamz8.runpod billing`) opens Billing, as Runpod's console
  keeps it under your account rather than beside Pods. Like any page, the
  arrow in its corner (or `Esc`) comes back.
- **Pages:** `Enter` or a click on any row (a pod, an endpoint, a volume or
  a GPU) opens its page inside the panel; `Esc` or `Backspace` (or the arrow
  in its corner) comes back.

  ![The Billing, pod and Deploy pages (made-up account)](docs/pages.png)

  - **Billing:** a chart of the last 30 days split by kind, whose days
    `←`/`→` walk (or a click picks), with the day in hand in its corner; and what each pod cost
    this month, most first, under the month's total (split by kind when
    more than one cost something).
  - **A pod:** one line under its name (its GPU, price and uptime, or that
    it is stopped and what its disk costs a month); while it runs, a graph
    of how busy it has been over the last two hours (or since its first
    read), every share a line on one 0–100% graph (GPU in the accent, CPU
    in the text colour, RAM fainter), named
    above it with its value now, or at the moment under the pointer, whose
    time shows on the axis below; a stopped pod shows its last 30 days'
    spend instead.
    Under it, its vCPU and memory and its disks. The rest is in the
    console, a click away. Stop or start shows when that is turned on.
  - **A serverless endpoint:** a chart of its last 30 days, workers up out
    of the most it may run, spend today and this month, each worker that is up (busy,
    idle, starting, waiting for a GPU or unhealthy, with its GPU and
    uptime), and its details (GPUs, workers, idle timeout, scaling, data
    centers, id). Never its container settings: those carry the endpoint's
    environment variables, which the plugin does not read.
  - **A volume:** size, monthly price and cost this month, its last 30 days,
    type, data center and id. A global volume shows when it was made; it is
    billed by use, and runpodctl's billing has no global volumes yet.
  - **Deploy:** every GPU Runpod lists, in stock first and cheapest first,
    Secure and Community Cloud side by side.

  The open-console button (or `o`) opens the console page for what is in
  view: an endpoint's own page for an endpoint. **Right-click** on the bar
  icon refreshes.
- **Keys** while it is open: arrows or `j`/`k` move (and past the last row,
  scroll to the end), `Enter` opens the row, `b` opens Billing,
  `Esc` or `Backspace` goes back (and closes from the overview), `s` stops or
  starts a pod (with `allowActions`), `r` refreshes, `o` opens the console
  page for what is in view, `Tab` moves to the next panel.
  `omarchy-shell yamz8.runpod toggle` opens it from a keybinding.

It is **read-only** unless you turn on stop and start (below), and it never
creates or deletes anything. Every call goes through `bin/runpod`, which
runs read commands of Runpod's official CLI: `runpodctl user`,
`pod list --all` (and `pod get` for each pod meant to be running, up to ten,
since the list can trail a pod's real state, and it gives the pod's vCPUs,
memory and container disk), `serverless list` (and again
with `--include-workers`; never `--include-template`), `network-volume list`,
`global-volume list`, `gpu list`, and
`billing pods|serverless|network-volume` by day, for the last 30 days and
the whole of this month, which also gives each pod's, endpoint's and
volume's cost, and whether a volume is standard or high-performance.

One read goes around `runpodctl`, because runpodctl 3.2.0 does not report
it: how busy each running pod is. For up to ten running pods, `bin/runpod`
sends one read-only query to Runpod's GraphQL API at
`https://api.runpod.io/graphql` (CPU, RAM and GPU, in percent), with the same API key runpodctl uses. The key goes to `curl` in a
header through stdin, never on a command line other processes can see, and
only over HTTPS to that one address. With no pod running nothing is sent,
and if the read fails the pods simply show no rings. On a CPU pod Runpod
counts CPU as 100% for each busy vCPU, so the panel shares it out over the
pod's vCPUs; on a GPU pod it is a share already. VRAM is not shown: the
figure Runpod's API gives for GPU memory is how busy the memory bus is, not
how much VRAM is used.

Runpod reports only how busy a pod is now, so for the graph on a pod's page
`bin/runpod` keeps each read in `~/.local/state/yamz8.runpod/usage-history.json`:
one per pod and five minutes, the four shares only, for two hours, after
which they are dropped. It is never sent anywhere; delete it to start over.
A pod you just started has an empty graph that fills in as the panel reads
the account (every `refreshMinutes`, and every few seconds while it is open).

Only the fields the panel shows are passed on. The charts show the last 30 days,
so they are never half empty early in a month; every total still says this
month, as Runpod's billing does. Days are Runpod's billing days, which run
on UTC, and its billing runs about an hour behind.

Monthly storage costs use the rates in Runpod's data-center catalog, the
same in every data center: $0.20/GB for a stopped pod's volume disk, and
$0.09/GB for a standard network volume ($0.14/GB for high-performance).
`runpodctl` does not return them, so they are written into the plugin.

## Stop and start

![A pod row asking before it stops the pod](docs/actions.png)

Off by default. Turn on `allowActions` and pod rows gain one action: **stop**
while a pod runs, **start** once it has stopped. Press `s` on the row, or its
button, and the row asks first (a start says what it will cost per hour);
`Enter` or a second click confirms, `Esc` or moving away cancels.
`bin/runpod` checks the pod is still in the state the action is for before
it sends anything, and only ever stops or starts that one pod.

This needs an API key that may change pods. With a read-only key the row
says so, and nothing changes. Creating and deleting stay in the console.

## Requirements

- [`runpodctl`](https://github.com/runpod/runpodctl/releases) 3.x, on `PATH`
  or in `~/.local/bin`
- `jq`
- `curl`, optional: without it, a running pod's usage gauges stay empty
- A Runpod API key, saved with `runpodctl doctor` (to `~/.runpod/config.toml`)
  or set as `RUNPOD_API_KEY`. A **read-only** key is enough, but it needs
  read access on both the REST and the GraphQL scope: runpodctl uses both.
  Stop and start need write access to pods.

## Install

```bash
omarchy plugin add https://github.com/yamz8/omarchy-runpod.git --enable
omarchy bar put yamz8.runpod --section right
```

## Remove

```bash
omarchy plugin remove yamz8.runpod
rm -rf ~/.local/state/yamz8.runpod   # pod usage history and the demo file
```

Nothing else is kept on disk, and your API key stays where runpodctl keeps it.

## Settings

| Setting | Default | |
| --- | --- | --- |
| `refreshMinutes` | 5 | Background refresh; 0 turns it off. Opening the card always refreshes. |
| `lowBalance` | 5 | Dollars; below this the icon turns urgent. 0 never warns. |
| `barLabel` | Icon | Beside the icon: nothing (`Icon`), `Spend rate` while pods run, or `Balance` always. |
| `allowActions` | false | Stop and start pods from the panel, each asking first. Needs a key that may change pods. |

## Privacy and network

The widget talks to Runpod's API through `runpodctl`, plus the one GraphQL
query above while pods run, every `refreshMinutes` and when you open the
card. It sets
`RUNPOD_NO_UPDATE_CHECK=1` so runpodctl does not also check GitHub for
updates. Your account email and id are dropped before the answer reaches the
shell, and everything shown is rendered as plain text.

## Development

```bash
omarchy plugin validate .
node --test tests/runpod.test.mjs
bash tests/helper.test.sh          # uses a stand-in runpodctl, never Runpod
omarchy agent look plugin . --set 'account={"balance":42.5,"spendPerHr":0.69,"pods":[],"endpoints":[]}'
```

### Demo mode

For screenshots and recordings, the panel can show a made-up account instead
of yours. Copy the demo data into place and the bar switches at its next
refresh; delete the file to go back:

```bash
mkdir -p ~/.local/state/yamz8.runpod
cp docs/demo-data.json ~/.local/state/yamz8.runpod/demo.json   # on
rm ~/.local/state/yamz8.runpod/demo.json                        # off
```

While the file is there, nothing asks Runpod and stop and start change
nothing. `docs/demo-data.json` is modelled on how the plugin's author uses
Runpod: rendering animated loops and intros for Omarchy themes, in bursts
around each render. Loop builds and sweeps ran on GPU pods (an A100 SXM, an
L40S); Blender renders and ffmpeg encodes ran on CPU pods. Names, ids, the
balance and the hours each pod ran are made up. The rest follows Runpod's
catalog and pricing docs, read on 14 December 2026: each GPU's price, vCPUs
and memory, a data center that offers all of them (EUR-IS-1), and daily
costs worked out from those prices and Runpod's disk rates, a stopped pod's
volume disk included.

## License

MIT. The Runpod mark in `RunpodMark.qml` is Runpod's trademark, drawn from
`logo/icon_square_white.svg` and `logo/IconDefault.svg` in
[runpod/docs](https://github.com/runpod/docs); it is
used only to say which service this plugin is for.
