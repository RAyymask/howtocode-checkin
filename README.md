# howtocode-checkin

A small macOS launchd job that runs the daily HowToCode check-in (`howtocode checkin`) and
keeps the CLI working when a new version is required.

The check-in itself is handled by the official [HowToCode](https://howtofix.si) CLI
(`howtocode` on npm). This repo only contains the scheduling wrapper.

## Files

| Path | Purpose |
| --- | --- |
| `daily-checkin.sh` | The job script run by launchd. |
| `backups/` | Older copies of the script and LaunchAgent plist, kept for reference. |
| `logs/` | Runtime logs (git-ignored): `checkin.log`, plus launchd stdout/stderr. |
| `state/` | Runtime state (git-ignored): `last-checkin-date` stamp and the run lock. |

## How it works

- Schedule (LaunchAgent `com.user.howtocode-checkin`): daily at 12:00, 12:30, 14:00, 18:00 and
  22:00 local time, plus once at login/load (`RunAtLoad`).
- Auto mode (no arguments): does nothing before 12:00, and exits silently if today's stamp
  already exists, so the first successful run of the day wins and later slots are skipped.
- Prevents overlapping runs with a lock directory (`state/.checkin.lock`).
- Calls `howtocode checkin`. On failure it retries up to 3 times, 15 seconds apart.
- **Self-update on version errors only**: if the output matches a known "CLI too old"
  message (e.g. `check-in requires a signed device request`, `update the CLI and run /connect`,
  `CLI is outdated`, `no longer supported`), it runs
  `npm install -g howtocode@latest --no-audit --no-fund` using the npm that sits next to the
  `howtocode` binary (the nvm-managed Node install), then retries the check-in **once**.
  - If the update fails, or the retry still reports a version error, the script stops with a
    non-zero exit and a clear log line. It never loops on updates.
  - Other failures (network errors, account too new, already claimed, ...) are never treated
    as version errors and never trigger an update.
- Only a successful non-status run writes `state/last-checkin-date`.

## Requirements

- macOS with `zsh`.
- `howtocode` CLI installed globally via npm under nvm (`npm install -g howtocode@latest`),
  Node.js >= 22.19 (as required by the package).
- An already authenticated CLI. Login credentials are stored by the CLI at
  `~/.howtocode/agent/` and are **not** part of this repo. If check-in asks for `/connect`,
  authenticate the CLI first with `howtocode`.

## Manual use

```sh
# normal auto run (respects the noon guard, the daily stamp and the lock)
./daily-checkin.sh

# force a run even if today is already stamped
./daily-checkin.sh --force

# read-only status check
./daily-checkin.sh --status
```

Logs go to `logs/checkin.log` next to the script.

## LaunchAgent

The plist is `~/Library/LaunchAgents/com.user.howtocode-checkin.plist` and points at
`daily-checkin.sh` in this directory; launchd stdout/stderr go to `logs/`.

```sh
launchctl bootout gui/$(id -u)/com.user.howtocode-checkin
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.user.howtocode-checkin.plist
launchctl kickstart -p gui/$(id -u)/com.user.howtocode-checkin
```

## License

No license. Personal automation script; use at your own risk.
