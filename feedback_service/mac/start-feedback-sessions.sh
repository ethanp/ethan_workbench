#!/bin/bash
# Starts a Claude session for new app feedback, as soon as it arrives. Kept
# running by launchd (see install-feedback-sessions.sh), which starts it again
# within a minute should it end. It starts itself over once this file changes.
# Each pass also finishes what sessions have shipped (`workbench finish`).
# With --once, makes one pass and ends.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
ACTIVE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
# Read before anything runs, so that an edit from here on is seen.
loaded_version="$(stat -f %m "$0")"
# Tells feedback-env.sh that this loop starts itself over.
STARTS_ITSELF_OVER=1
# launchd's PATH has neither the signed-in `claude` nor node, and its `ruby` is
# macOS's 2.6, which cannot run this workspace's scripts. Sessions inherit this.
export PATH="$HOME/.local/bin:/opt/homebrew/opt/ruby/bin:/opt/homebrew/bin:$PATH"
export FEEDBACK_SESSION_DIR="$ACTIVE_ROOT"
export FEEDBACK_SESSION_PROMPT="$MAC_SCRIPTS/feedback-session-prompt.md"
export FEEDBACK_DESIGN_FIRST_PROMPT="$MAC_SCRIPTS/design-first-session-prompt.md"
export FEEDBACK_INVESTIGATION_PROMPT="$MAC_SCRIPTS/investigation-session-prompt.md"
export FEEDBACK_CAMPAIGN_CHANGE_PROMPT="$MAC_SCRIPTS/campaign-change-session-prompt.md"
export FEEDBACK_EVALUATION_PROMPT="$MAC_SCRIPTS/evaluation-session-prompt.md"
export FEEDBACK_PROGRESS_HOOK="$MAC_SCRIPTS/feedback-progress-hook.sh"
export FEEDBACK_SESSION_SETTINGS="$MAC_SCRIPTS/feedback-session-settings.json"

factory="$MAC_SCRIPTS/feedback-factory.sh"
arrivals=""
while true; do
  [[ "$(stat -f %m "$0")" == "$loaded_version" ]] || exec /bin/bash "$0" "$@"
  # Read each time, so a changed address or password needs no restart.
  # shellcheck source=feedback-env.sh
  source "$MAC_SCRIPTS/feedback-env.sh"
  if [[ "${1:-}" == --once ]]; then
    exec /bin/bash "$factory" start-sessions
  fi
  # Waits before the pass it is for, so what arrives during a pass is not missed.
  if latest="$(/bin/bash "$factory" await-arrival "$arrivals")"; then
    arrivals="$latest"
  else
    sleep 60
  fi
  /bin/bash "$factory" start-sessions || true
  # In the background: a whole suite takes minutes, and sessions start meanwhile.
  /bin/bash "$factory" run-owed-full-suites &
  # In the background: a change takes minutes to land and install, and sessions
  # start meanwhile. One already being finished is left to whoever has it.
  "$MAC_SCRIPTS/../../scripts/workbench" finish &
done
