#!/bin/bash
# Claude Code hook (see install-question-hook.sh): shows a session's open
# question in Workbench's Feedback tab and brings the answer back.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
ACTIVE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
# shellcheck source=feedback-env.sh
source "$MAC_SCRIPTS/feedback-env.sh"

# exec all the way keeps the session as the hook's parent, which it watches.
exec /bin/bash "$MAC_SCRIPTS/feedback-factory.sh" --on-dart-vm --last-build question-hook
