#!/usr/bin/env bash
# One Quillex QA shift, for cron. Install with `crontab -e`:
#
#   5-59/10 * * * * bash /home/jedi/Telamon/telamon-home-backup/workbench/flx/quillex-qa/quillex/qa/bin/cron.sh
#
# Offset by five minutes from TodoMe's loop (*/10), so the two never start a
# shift on the same tick.
#
# The interval is a heartbeat, not a session length: while a shift is running
# every later tick is a no-op (flock), so shifts never overlap and a new one
# starts within ten minutes of the last one ending.
#
# Environment (all optional):
#   QA_SHIFT_MINUTES   working budget per shift (default 40); hard kill at +10
#   QA_MODEL           model for the shift (default: Claude Code's default)
#   QA_PROMPT_FILE     prompt to use instead of qa/PROMPT.md (smoke tests)
#
# Stop it without touching cron:   echo "reason" > qa/PAUSE
# Resume:                          rm qa/PAUSE
set -uo pipefail

QA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$(dirname "$QA_DIR")"
RT="$QA_DIR/.runtime"
QA="bash $QA_DIR/bin/qa"
mkdir -p "$RT/shifts"

# cron's PATH is /usr/bin:/bin; claude lives in ~/.local/bin and Elixir in asdf.
export PATH="$HOME/.local/bin:$HOME/.asdf/shims:$HOME/.asdf/bin:/usr/local/bin:/usr/bin:/bin"
# cron has no locale; without one the BEAM falls back to latin1 filenames.
export LANG="${LANG:-C.UTF-8}"

LOG="$RT/cron.log"
note() { echo "$(date '+%F %T') $*" >> "$LOG"; }

MINUTES="${QA_SHIFT_MINUTES:-40}"
# Longest a shift can hold the lock: the hard kill at MINUTES+10, its two
# minutes' grace, and `qa down`.
HOLD_LIMIT_S=$(((MINUTES + 13) * 60))

# The lock is fd 9, and only this script may hold it: every command below
# that can leave a process behind gets `9>&-`. Otherwise its children
# inherit the lock (TodoMe's Xvfb did), and one that outlives the shift keeps
# it held: every tick then logs "still running" forever while nothing runs.
exec 9> "$RT/cron.lock"
if ! flock -n 9; then
  last_start="$(awk '/ start shift /{d = $1 " " $2} END {print d}' "$LOG")"
  age_s=$(($(date +%s) - $(date -d "${last_start:-now}" +%s)))
  if [ "$age_s" -gt "$HOLD_LIMIT_S" ]; then
    # Everything with the lock file open, minus this script's own process
    # group (its subshells inherit fd 9 too).
    pids="$(fuser "$RT/cron.lock" 2> /dev/null | xargs | tr ' ' ',')"
    own_pgid="$(ps -o pgid= -p $$ | tr -d ' ')"
    holders="$([ -n "$pids" ] && ps -o pid=,pgid=,comm= -p "$pids" |
      awk -v g="$own_pgid" '$2 != g { printf "%s(%s) ", $1, $3 }')"
    note "STUCK: the lock is still held $((age_s / 60)) min after the last shift started" \
      "(limit $((HOLD_LIMIT_S / 60))); holders: ${holders:-none}"
  else
    note "skip: a shift is still running"
  fi
  exit 0
fi

if [ -f "$QA_DIR/PAUSE" ]; then
  note "skip: paused — $(head -1 "$QA_DIR/PAUSE")"
  exit 0
fi

# Back off after failed shifts (usage limits, expired auth, a tree that will
# not build): 20 minutes per consecutive failure, capped at three hours.
fails="$(cat "$RT/fail_count" 2> /dev/null || echo 0)"
if [ "$fails" -gt 0 ]; then
  wait_s=$((fails * 1200))
  [ "$wait_s" -gt 10800 ] && wait_s=10800
  since=$(($(date +%s) - $(stat -c %Y "$RT/fail_count")))
  if [ "$since" -lt "$wait_s" ]; then
    note "skip: backing off after $fails failed shift(s), $(((wait_s - since) / 60)) min to go"
    exit 0
  fi
fi

export QA_SHIFT="$(date +%Y%m%d-%H%M%S)"
export QA_DEADLINE=$(($(date +%s) + MINUTES * 60))
export QA_DISPLAY="${QA_DISPLAY:-:78}"
# The user's clipboard and desktop are on WAYLAND_DISPLAY and :1. Anything
# graphical a shift launches goes to the QA display; the app itself runs in
# qa/bin/qa's sandbox, which never sees either.
unset WAYLAND_DISPLAY
export DISPLAY="$QA_DISPLAY"

cd "$PROJECT" || exit 1
$QA xvfb-up >> "$LOG" 2>&1 9>&- || note "warning: xvfb did not start"

prompt_file="${QA_PROMPT_FILE:-$QA_DIR/PROMPT.md}"
prompt="QA shift $QA_SHIFT. You have $MINUTES minutes: the deadline is $(date -d "@$QA_DEADLINE" '+%H:%M'); \`bash qa/bin/qa time\` shows what is left.

$(cat "$prompt_file")"

# --strict-mcp-config with an empty server list: the repo's .mcp.json would
# otherwise give the shift scenic-mcp, which talks to port 9997, the user's
# real editor. The shift drives only its own instance, through qa/bin/qa.
note "start shift $QA_SHIFT ($MINUTES min)"
timeout --kill-after=120 "$(((MINUTES + 10) * 60))" \
  claude -p "$prompt" \
  --dangerously-skip-permissions \
  --strict-mcp-config --mcp-config "$QA_DIR/no_mcp.json" \
  --name "qa-quillex-$QA_SHIFT" \
  ${QA_MODEL:+--model "$QA_MODEL"} \
  < /dev/null > "$RT/shifts/$QA_SHIFT.out" 2>&1 9>&-
rc=$?

# Whatever the shift left running, nothing outlives it.
$QA down >> "$LOG" 2>&1 9>&- || true

if [ "$rc" -eq 0 ]; then
  rm -f "$RT/fail_count"
  note "end shift $QA_SHIFT ok"
else
  echo $((fails + 1)) > "$RT/fail_count"
  note "end shift $QA_SHIFT FAILED (exit $rc) — see .runtime/shifts/$QA_SHIFT.out"
fi

# The baton bloats unless something says so (TodoMe's ran to 108 lines
# against a cap of 80).
state_lines="$(wc -l < "$QA_DIR/STATE.md" 2> /dev/null || echo 0)"
[ "$state_lines" -gt 90 ] && note "warning: STATE.md is $state_lines lines (cap about 80)"

find "$RT/shifts" -name '*.out' -mtime +14 -delete 2> /dev/null || true
find "$RT" -maxdepth 1 -name 'spex-*.log' -mtime +7 -delete 2> /dev/null || true
