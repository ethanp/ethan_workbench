#!/bin/bash
# Starts a Claude session for new app feedback, as soon as it arrives. Kept
# running by launchd (see install-feedback-sessions.sh), which starts it again
# within a minute should it end. After changing this script, restart it:
#   launchctl kickstart -k gui/$(id -u)/com.ethan.feedback-sessions
# Each pass also finishes what sessions have shipped (`workbench finish`).
# With --once, makes one pass and ends.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
ACTIVE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
# launchd's PATH has neither the signed-in `claude` nor node, and its `ruby` is
# macOS's 2.6, which cannot run this workspace's scripts. Sessions inherit this.
export PATH="$HOME/.local/bin:/opt/homebrew/opt/ruby/bin:/opt/homebrew/bin:$PATH"
export FEEDBACK_SESSION_DIR="$ACTIVE_ROOT"
export FEEDBACK_SESSION_PROMPT="$MAC_SCRIPTS/feedback-session-prompt.md"
export FEEDBACK_DESIGN_FIRST_PROMPT="$MAC_SCRIPTS/design-first-session-prompt.md"
export FEEDBACK_COPY_COMMAND="$MAC_SCRIPTS/feedback-copy.sh"
export FEEDBACK_PROGRESS_HOOK="$MAC_SCRIPTS/feedback-progress-hook.sh"
export FEEDBACK_SESSION_SETTINGS="$MAC_SCRIPTS/feedback-session-settings.json"

arrivals=""
while true; do
  # Read each time, so a changed address or password needs no restart.
  # shellcheck source=feedback-env.sh
  source "$MAC_SCRIPTS/feedback-env.sh"
  if [[ "${1:-}" == --once ]]; then
    exec node "$MAC_SCRIPTS/../start_sessions.mjs"
  fi
  # Waits before the pass it is for, so what arrives during a pass is not missed.
  if latest="$(node "$MAC_SCRIPTS/../await_arrival.mjs" "$arrivals")"; then
    arrivals="$latest"
  else
    sleep 60
  fi
  node "$MAC_SCRIPTS/../start_sessions.mjs" || true
  # In the background: a change takes minutes to land and install, and sessions
  # start meanwhile. One already being finished is left to whoever has it.
  "$MAC_SCRIPTS/../../scripts/workbench" finish &
done
