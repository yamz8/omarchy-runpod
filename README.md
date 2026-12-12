# Runpod for Omarchy

![The Runpod panel: idle with GPU prices, and with two pods running](docs/panel.png)

Your [Runpod](https://www.runpod.io) account from the Omarchy bar.

- **On the bar:** the Runpod icon. While pods run it carries the spend rate
  (`$1.38/hr`); the `barLabel` setting can show the balance instead, as the
  console's top bar does, or the icon alone. It turns the urgent colour when
  the balance drops below a threshold (default $5) or a pod is in an error
  state.
- **Click:** a panel built like Omarchy's own, in your theme's colours, that
  speaks the console's language. It leads with three numbers: balance,
  spend rate and how long the balance lasts. Then, in the order of the
  console's sidebar: every pod (status, GPU, how long it has been up, price
  per hour), your serverless endpoints, and Billing: what you spent today and
  this month (split into pods, serverless and storage when more than one cost
  something).
  While nothing runs, a Deploy section shows six common GPUs (RTX 4090 and
  5090, L40S, A100, H100, H200) as the console's Deploy page does: the Secure
  Cloud price it shows, Community Cloud's beside it when cheaper, and the
  same three-bar stock meter.
  Each part opens the console page it stands for: pods, serverless, billing
  (also the balance) and deploy. **Right-click** refreshes.
- **Keys** while it is open: arrows or `j`/`k` move, `Enter` opens the row,
  `r` refreshes, `o` opens the console, `Esc` closes, `Tab` moves to the next
  panel. `omarchy-shell yamz8.runpod toggle` opens it from a keybinding.

It is **read-only**. It never starts, stops or creates anything. Every call
goes through `bin/runpod`, which runs read commands of Runpod's official CLI:
`runpodctl user`, `pod list --all` (and `pod get` for each pod meant to be running, up to ten, since the list can trail a pod's real state), `serverless list`, `gpu list`, and
`billing pods|serverless|network-volume` for this month by day. "Today" is
Runpod's billing day, which runs on UTC.

## Requirements

- [`runpodctl`](https://github.com/runpod/runpodctl/releases) 3.x, on `PATH`
  or in `~/.local/bin`
- `jq`
- A Runpod API key, saved with `runpodctl doctor` (to `~/.runpod/config.toml`)
  or set as `RUNPOD_API_KEY`. A **read-only** key is enough, but it needs
  read access on both the REST and the GraphQL scope: runpodctl uses both.

## Install

```bash
omarchy plugin add https://github.com/yamz8/omarchy-runpod.git --enable
omarchy bar put yamz8.runpod --section right
```

## Settings

| Setting | Default | |
| --- | --- | --- |
| `refreshMinutes` | 5 | Background refresh; 0 turns it off. Opening the card always refreshes. |
| `lowBalance` | 5 | Dollars; below this the icon turns urgent. 0 never warns. |
| `barLabel` | Spend rate | Beside the icon: `Spend rate` while pods run, `Balance` always, or `Icon` alone. |

## Privacy and network

The widget talks to Runpod's API only through `runpodctl`, every
`refreshMinutes` and when you open the card. It sets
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

## License

MIT. The Runpod mark in `RunpodMark.qml` is Runpod's trademark, drawn from
`logo/icon_square_white.svg` and `logo/IconDefault.svg` in
[runpod/docs](https://github.com/runpod/docs); it is
used only to say which service this plugin is for.
