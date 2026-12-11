# Runpod for Omarchy

Your [Runpod](https://www.runpod.io) account from the Omarchy bar.

- **On the bar:** the Runpod icon. While pods run it carries the hourly
  spend (`$1.38/hr`), and it turns the urgent colour when the balance drops
  below a threshold (default $5) or a pod is in an error state.
- **Click:** a panel built like Omarchy's own, the same size as the
  built-in ones: your balance, hourly spend and how long the balance lasts,
  then every pod (status, GPU, price per hour) and your serverless endpoints.
  Clicking a row opens Runpod's console (the pods or serverless page). **Right-click** refreshes.
- **Keys** while it is open: arrows or `j`/`k` move, `Enter` opens the row,
  `r` refreshes, `o` opens the console, `Esc` closes, `Tab` moves to the next
  panel. `omarchy-shell yamz8.runpod toggle` opens it from a keybinding.

It is **read-only**. It never starts, stops or creates anything. Every call
goes through `bin/runpod`, which runs three read commands of Runpod's official
CLI: `runpodctl user`, `runpodctl pod list --all` and `runpodctl serverless list`.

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
