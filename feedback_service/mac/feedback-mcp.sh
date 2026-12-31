#!/bin/bash
# Starts the feedback MCP server on the Mac for Claude Code,
# with the home server's addresses and feedback password.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
ACTIVE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
# shellcheck source=feedback-env.sh
source "$MAC_SCRIPTS/feedback-env.sh"

exec /bin/bash "$MAC_SCRIPTS/feedback-factory.sh" --on-dart-vm feedback-mcp
