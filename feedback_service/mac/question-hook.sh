#!/bin/bash
# Claude Code hook (see install-question-hook.sh): shows a session's open
# question in Workbench's Feedback tab and brings the answer back.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
ACTIVE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
# shellcheck source=feedback-env.sh
source "$MAC_SCRIPTS/feedback-env.sh"

# exec keeps the session as node's parent, which the hook watches.
exec /opt/homebrew/bin/node "$MAC_SCRIPTS/../question_hook.mjs"
