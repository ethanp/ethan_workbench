#!/bin/bash
# Runs bin/feedback_factory.dart compiled, rebuilding it first when its source
# has changed since the last build. A build that fails leaves the last good one
# in use, so that a broken edit does not stop sessions or ships. What the build
# says goes to stderr: the callers read stdout.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
WORKBENCH="$(cd "$MAC_SCRIPTS/../.." && pwd)"
export FEEDBACK_CODE_ROOT="${FEEDBACK_CODE_ROOT:-$(cd "$WORKBENCH/../.." && pwd)}"
# The one these scripts are of, whose factory's holds apply.
export FEEDBACK_WORKBENCH="$WORKBENCH"
DART=/opt/homebrew/share/flutter/bin/cache/dart-sdk/bin/dart
OUTPUT="$WORKBENCH/.workbench/feedback_factory"
BINARY="$OUTPUT/current/bundle/bin/feedback_factory"

# Whether a source file or folder is newer than the stamp: a build's, or that of
# a build that failed, so that it is not tried again until the source changes.
changed_since() {
  [[ ! -e "$1" ]] || [[ -n "$(find "$WORKBENCH/bin" "$WORKBENCH/lib" "$WORKBENCH/pubspec.yaml" "$WORKBENCH/pubspec.lock" -newer "$1" -print -quit)" ]]
}

is_stale() {
  [[ ! -x "$BINARY" ]] && return 0
  changed_since "$OUTPUT/built" && changed_since "$OUTPUT/failed"
}

build() {
  is_stale || return 0
  local next="builds/$(date +%s)-$$"
  mkdir -p "$OUTPUT/builds"
  # Stamped before the build reads the source, so an edit during it counts.
  touch "$OUTPUT/starting"
  echo "Compiling the feedback factory" >&2
  if (cd "$WORKBENCH" && "$DART" build cli --target bin/feedback_factory.dart -o "$OUTPUT/$next") >&2; then
    ln -sfn "$next" "$OUTPUT/next"
    mv -fh "$OUTPUT/next" "$OUTPUT/current"
    mv -f "$OUTPUT/starting" "$OUTPUT/built"
    # The one before stays for what is still running from it.
    (cd "$OUTPUT/builds" && ls -1t | tail -n +3 | xargs rm -rf)
  else
    mv -f "$OUTPUT/starting" "$OUTPUT/failed"
    echo "The feedback factory did not compile." >&2
    [[ -x "$BINARY" ]] || return 1
    echo "Running the last build that did." >&2
  fi
}

if [[ "${1:-}" == --build ]]; then
  build
  exit
fi
if is_stale; then
  mkdir -p "$OUTPUT"
  # One build at a time; the others find it done.
  /usr/bin/lockf -k "$OUTPUT/lock" /bin/bash "$0" --build
fi
exec "$OUTPUT/current/bundle/bin/feedback_factory" "$@"
