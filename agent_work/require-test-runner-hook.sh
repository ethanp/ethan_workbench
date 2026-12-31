#!/bin/bash
# Claude Code hook before every shell command (see
# install-test-runner-hook.sh): refuses a test run that skips the timing script.
set -euo pipefail

HOOK_FOLDER="$(cd "$(dirname "$0")" && pwd)"

exec /bin/bash "$HOOK_FOLDER/../feedback_service/mac/feedback-factory.sh" --last-build test-runner-hook
