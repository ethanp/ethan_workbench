#!/bin/bash
# Run every minute by launchd (see install-feedback-sessions.sh): starts a Claude
# session for new app feedback.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
ACTIVE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
# shellcheck source=feedback-env.sh
source "$MAC_SCRIPTS/feedback-env.sh"

# launchd's PATH has neither the signed-in `claude` nor node, and its `ruby` is
# macOS's 2.6, which cannot run this workspace's scripts. Sessions inherit this.
export PATH="$HOME/.local/bin:/opt/homebrew/opt/ruby/bin:/opt/homebrew/bin:$PATH"
export FEEDBACK_SESSION_DIR="$ACTIVE_ROOT"
export FEEDBACK_SESSION_PROMPT="$MAC_SCRIPTS/feedback-session-prompt.md"
export FEEDBACK_DESIGN_FIRST_PROMPT="$MAC_SCRIPTS/design-first-session-prompt.md"
export FEEDBACK_COPY_COMMAND="$MAC_SCRIPTS/feedback-copy.sh"
export FEEDBACK_PROGRESS_HOOK="$MAC_SCRIPTS/feedback-progress-hook.sh"
export FEEDBACK_SESSION_SETTINGS="$MAC_SCRIPTS/feedback-session-settings.json"

exec node "$MAC_SCRIPTS/../start_sessions.mjs"
