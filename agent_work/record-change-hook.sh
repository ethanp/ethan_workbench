#!/bin/bash
# Claude Code hook of every session on this Mac (see
# install-record-change-hook.sh): notes what its tool calls changed and showed,
# for Workbench's Agents tab.
set -euo pipefail

HOOK_FOLDER="$(cd "$(dirname "$0")" && pwd)"

exec /bin/bash "$HOOK_FOLDER/../feedback_service/mac/feedback-factory.sh" --last-build record-change-hook
