#!/bin/bash
# Makes, lands and removes the copies of the code that feedback sessions work in
# (see lib/release_train/):
#
#   feedback-copy.sh make <feedback id>
#   feedback-copy.sh join <feedback id> <id of the feedback whose copy it shares>
#   feedback-copy.sh check <feedback id>
#   feedback-copy.sh check-committed <feedback id>
#   feedback-copy.sh ship <feedback id> [<app project id>...]
#   feedback-copy.sh deploy-deferred
#   feedback-copy.sh changes <feedback id> <since> [<earlier commits, as JSON>]
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
FEEDBACK_CODE_ROOT="$(cd "$MAC_SCRIPTS/../../../.." && pwd)"
export FEEDBACK_CODE_ROOT

if [[ "${1:-}" == ship || "${1:-}" == deploy-deferred ]]; then
  # The train files the flaky tests it finds as feedback.
  ACTIVE_ROOT="$FEEDBACK_CODE_ROOT"
  # shellcheck source=feedback-env.sh
  source "$MAC_SCRIPTS/feedback-env.sh"
fi
exec /bin/bash "$MAC_SCRIPTS/feedback-factory.sh" "$@"
