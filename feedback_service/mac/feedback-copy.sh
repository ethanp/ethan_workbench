#!/bin/bash
# Makes, lands and removes the copies of the code that feedback sessions work in
# (see feedback_copies/feedback_copy.mjs):
#
#   feedback-copy.sh make|check|land <feedback id>
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
FEEDBACK_CODE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
export FEEDBACK_CODE_ROOT

exec /opt/homebrew/bin/node "$MAC_SCRIPTS/feedback_copies/feedback_copy.mjs" "$@"
