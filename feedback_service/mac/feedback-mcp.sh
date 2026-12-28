#!/bin/bash
# Starts the feedback MCP server on the Mac for Claude Code,
# with the home server's addresses and feedback password.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
ACTIVE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
# shellcheck source=feedback-env.sh
source "$MAC_SCRIPTS/feedback-env.sh"

export FEEDBACK_COPY_COMMAND="$MAC_SCRIPTS/feedback-copy.sh"

exec node "$MAC_SCRIPTS/../feedback_mcp.mjs"
