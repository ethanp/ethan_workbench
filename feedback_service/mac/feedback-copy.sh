#!/bin/bash
# Makes, lands and removes the copies of the code that feedback sessions work in
# (see feedback_copies/feedback_copy.mjs):
#
#   feedback-copy.sh make <feedback id>
#   feedback-copy.sh join <feedback id> <id of the feedback whose copy it shares>
#   feedback-copy.sh check|land <feedback id>
#   feedback-copy.sh changes <feedback id> <since> [<earlier commits, as JSON>]
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
FEEDBACK_CODE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
export FEEDBACK_CODE_ROOT

copy_command=(/opt/homebrew/bin/node "$MAC_SCRIPTS/feedback_copies/feedback_copy.mjs" "$@")
# Sessions finish when they finish. One lands at a time, so that what it checked
# still holds when it moves main; the next one waits here.
if [[ "${1:-}" == land ]]; then
  mkdir -p "$FEEDBACK_CODE_ROOT/.feedback_copies"
  exec /usr/bin/lockf -k "$FEEDBACK_CODE_ROOT/.feedback_copies/.land.lock" "${copy_command[@]}"
fi
exec "${copy_command[@]}"
