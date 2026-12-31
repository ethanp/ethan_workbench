#!/bin/bash
# Claude Code hook of a feedback session (see start-feedback-sessions.sh):
# reports what the session is doing to Workbench's Feedback tab.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
ACTIVE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
# shellcheck source=feedback-env.sh
source "$MAC_SCRIPTS/feedback-env.sh"
export FEEDBACK_CODE_ROOT="$ACTIVE_ROOT"
export FEEDBACK_COPY_COMMAND="$MAC_SCRIPTS/feedback-copy.sh"

exec /opt/homebrew/bin/node "$MAC_SCRIPTS/../progress_hook.mjs" "$@"
