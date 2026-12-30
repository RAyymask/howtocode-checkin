#!/bin/zsh
set -u

SCRIPT_DIR="${0:A:h}"
export TZ="${TZ:-Asia/Shanghai}"
if [[ -z "${HOME:-}" ]]; then
  export HOME="$(dscl . -read "/Users/$(id -un)" NFSHomeDirectory 2>/dev/null | awk '{print $2}')"
fi

# Newest nvm-managed node first (that is where the howtocode CLI lives), then usual locations.
NVM_NODE_BIN="$(ls -d "$HOME"/.nvm/versions/node/*/bin(N) 2>/dev/null | sort -V | tail -1)"
export PATH="${NVM_NODE_BIN:+$NVM_NODE_BIN:}$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

STATE_DIR="$SCRIPT_DIR/state"
LOG_DIR="$SCRIPT_DIR/logs"
LOG_FILE="$LOG_DIR/checkin.log"
STAMP_FILE="$STATE_DIR/last-checkin-date"
LOCK_DIR="$STATE_DIR/.checkin.lock"

mkdir -p "$STATE_DIR" "$LOG_DIR"

timestamp() {
  date '+%Y-%m-%d %H:%M:%S %Z'
}
log() {
  echo "[$(timestamp)] $*" >> "$LOG_FILE"
}

TODAY="$(date '+%Y-%m-%d')"
HOUR="$(date '+%H')"

MODE="auto"
EXTRA_ARGS=()
for arg in "$@"; do
  case "$arg" in
    --force)
      MODE="force"
      ;;
    --status)
      MODE="status"
      EXTRA_ARGS+=("$arg")
      ;;
    *)
      EXTRA_ARGS+=("$arg")
      ;;
  esac
done

# Auto mode guards: never check in before 12:00 CST, and skip silently if already done today
if [[ "$MODE" == "auto" ]]; then
  if (( 10#$HOUR < 12 )); then
    echo "[$(timestamp)] SKIP: before 12:00 CST (current hour: $HOUR)" >> "$LOG_FILE"
    exit 0
  fi
  if [[ -f "$STAMP_FILE" ]] && [[ "$(cat "$STAMP_FILE" 2>/dev/null)" == "$TODAY" ]]; then
    exit 0
  fi
fi

# Prevent overlapping runs (e.g. RunAtLoad coinciding with StartCalendarInterval)
if [[ "$MODE" != "status" ]]; then
  if [[ -d "$LOCK_DIR" ]]; then
    # Clean up stale lock older than 10 minutes
    if [[ -n "$(find "$LOCK_DIR" -maxdepth 0 -mmin +10 2>/dev/null)" ]]; then
      rmdir "$LOCK_DIR" 2>/dev/null || true
    fi
  fi
  if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    echo "[$(timestamp)] SKIP: another checkin process is already running" >> "$LOG_FILE"
    exit 0
  fi
  trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT
fi

if [[ -s "$HOME/.nvm/nvm.sh" ]]; then
  source "$HOME/.nvm/nvm.sh" >/dev/null 2>&1 || true
fi

HOWTOCODE_BIN="$(command -v howtocode 2>/dev/null || true)"
if [[ -z "$HOWTOCODE_BIN" ]]; then
  for candidate in "$HOME"/.nvm/versions/node/*/bin/howtocode(NOn); do
    HOWTOCODE_BIN="$candidate"
    export PATH="$(dirname "$candidate"):$PATH"
    break
  done
fi

if [[ -z "$HOWTOCODE_BIN" ]]; then
  echo "[$(timestamp)] ERROR: howtocode command not found (PATH=$PATH)" >> "$LOG_FILE"
  exit 127
fi

# Only these server messages mean the installed CLI is too old / no longer accepted.
# Keep the list narrow: ordinary failures (network, account age, already claimed, etc.)
# must never trigger a CLI update.
is_version_error() {
  print -r -- "$1" | grep -qiE 'check-in requires a signed device request|update the CLI and run /connect|CLI is outdated|no longer supported|needs a newer CLI|please update the CLI|outdated version'
}

# Update the globally installed npm package that owns this howtocode binary.
# Returns 0 only when npm reports success and the binary answers --version afterwards.
update_howtocode() {
  local npm_bin="$(dirname "$HOWTOCODE_BIN")/npm"
  if [[ ! -x "$npm_bin" ]]; then
    npm_bin="$(command -v npm 2>/dev/null || true)"
  fi
  if [[ -z "$npm_bin" || ! -x "$npm_bin" ]]; then
    log "UPDATE FAILED: npm not found (checked $(dirname "$HOWTOCODE_BIN")/npm and PATH)"
    return 127
  fi

  local before after update_out update_status
  before="$("$HOWTOCODE_BIN" --version 2>&1 | head -1)"
  log "Version-related check-in failure detected (current: $before); updating via: $npm_bin install -g howtocode@latest"

  update_out="$("$npm_bin" install -g howtocode@latest --no-audit --no-fund 2>&1)"
  update_status=$?
  if [[ -n "$update_out" ]]; then
    print -r -- "$update_out" >> "$LOG_FILE"
  fi
  if [[ $update_status -ne 0 ]]; then
    log "UPDATE FAILED: npm exited $update_status"
    return "$update_status"
  fi

  after="$("$HOWTOCODE_BIN" --version 2>&1 | head -1)"
  if [[ -z "$after" ]]; then
    log "UPDATE FAILED: howtocode --version gave no output after update"
    return 1
  fi
  log "UPDATE SUCCEEDED: $before -> $after"
  return 0
}

MAX_ATTEMPTS=3
RETRY_DELAY=15
STATUS=1
VERSION_UPDATE_DONE=0

for (( attempt=1; attempt<=MAX_ATTEMPTS; attempt++ )); do
  log "Running ($MODE): $HOWTOCODE_BIN checkin${EXTRA_ARGS:+ ${EXTRA_ARGS[*]}} (attempt $attempt/$MAX_ATTEMPTS)"
  OUTPUT="$("$HOWTOCODE_BIN" checkin "${EXTRA_ARGS[@]}" 2>&1)"
  STATUS=$?
  if [[ -n "$OUTPUT" ]]; then
    print -r -- "$OUTPUT" >> "$LOG_FILE"
  fi
  if [[ $STATUS -eq 0 ]]; then
    if [[ "$MODE" != "status" ]]; then
      echo "$TODAY" > "$STAMP_FILE"
    fi
    log "SUCCESS (exit 0)"
    exit 0
  fi
  log "FAILED (exit $STATUS)"

  if [[ "$MODE" != "status" ]] && is_version_error "$OUTPUT"; then
    if (( VERSION_UPDATE_DONE )); then
      log "FAILED: version error persists after updating the CLI; not updating or retrying again"
      exit 1
    fi
    VERSION_UPDATE_DONE=1
    if ! update_howtocode; then
      log "FAILED: automatic CLI update did not succeed; check-in aborted"
      exit 1
    fi
    log "Retrying check-in once after CLI update"
    continue
  fi

  if (( attempt < MAX_ATTEMPTS )); then
    sleep "$RETRY_DELAY"
  fi
done

log "FAILED: all $MAX_ATTEMPTS attempts failed (last exit $STATUS)"
exit "$STATUS"
