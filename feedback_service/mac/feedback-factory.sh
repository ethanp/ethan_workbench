#!/bin/bash
# Runs bin/feedback_factory.dart compiled, rebuilding it first when its source
# has changed since the last build. A build that fails leaves the last good one
# in use, so that a broken edit does not stop sessions or ships. What the build
# says goes to stderr: the callers read stdout.
#
# --build only compiles. --last-build runs the last build without compiling
# newer source first, for the hooks of a session, which every tool call waits
# for; the session starter's next pass compiles it.
#
# --on-dart-vm, ahead of those, runs the build's kernel file on `dart`: for what
# a Claude session starts that calls the home server. macOS grants the local
# network program by program, and refuses it to the compiled one there, which is
# signed anew by each build.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
WORKBENCH="$(cd "$MAC_SCRIPTS/../.." && pwd)"
export FEEDBACK_CODE_ROOT="${FEEDBACK_CODE_ROOT:-$(cd "$WORKBENCH/../.." && pwd)}"
# The one these scripts are of, whose factory's holds apply.
export FEEDBACK_WORKBENCH="$WORKBENCH"
DART=/opt/homebrew/share/flutter/bin/cache/dart-sdk/bin/dart
OUTPUT="$WORKBENCH/.workbench/feedback_factory"
BINARY="$OUTPUT/current/bundle/bin/feedback_factory"
KERNEL="$OUTPUT/current/feedback_factory.dill"

# Whether a source file or folder is newer than the stamp: a build's, or that of
# a build that failed, so that it is not tried again until the source changes.
# The shared packages are source too.
changed_since() {
  [[ ! -e "$1" ]] && return 0
  local sources=("$WORKBENCH/bin" "$WORKBENCH/lib" "$WORKBENCH/pubspec.yaml" "$WORKBENCH/pubspec.lock")
  local package
  for package in "$WORKBENCH/../ethan_utils" "$WORKBENCH/../ethan_sync"; do
    [[ -d "$package/lib" ]] && sources+=("$package/lib" "$package/pubspec.yaml")
  done
  [[ -n "$(find "${sources[@]}" -newer "$1" -print -quit)" ]]
}

is_stale() {
  [[ ! -x "$BINARY" || ! -f "$KERNEL" ]] && return 0
  changed_since "$OUTPUT/built" && changed_since "$OUTPUT/failed"
}

build() {
  is_stale || return 0
  local next="builds/$(date +%s)-$$"
  mkdir -p "$OUTPUT/builds"
  # Stamped before the build reads the source, so an edit during it counts.
  touch "$OUTPUT/starting"
  echo "Compiling the feedback factory" >&2
  if (cd "$WORKBENCH" &&
    "$DART" build cli --target bin/feedback_factory.dart -o "$OUTPUT/$next" &&
    "$DART" compile kernel bin/feedback_factory.dart -o "$OUTPUT/$next/feedback_factory.dill") >&2; then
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

build_when_stale() {
  is_stale || return 0
  mkdir -p "$OUTPUT"
  # One build at a time; the others find it done.
  /usr/bin/lockf -k "$OUTPUT/lock" /bin/bash "$0" --build-holding-the-lock
}

program=("$BINARY")
if [[ "${1:-}" == --on-dart-vm ]]; then
  shift
  program=("$DART" "$KERNEL")
fi

case "${1:-}" in
  --build-holding-the-lock)
    build
    exit
    ;;
  --build)
    build_when_stale
    exit
    ;;
  --last-build)
    shift
    # A build without one predates the commands the hooks ask for.
    [[ -f "$KERNEL" ]] || build_when_stale
    ;;
  *) build_when_stale ;;
esac

# The release train and test runs, and all they start, use Apple's git: Homebrew's
# starts more slowly, and tests start it thousands of times. This folder holds
# only git's own programs, so nothing else on PATH is shadowed.
case "${1:-}" in
  ship | run-owed-full-suites | timed-test)
    export PATH="/Applications/Xcode.app/Contents/Developer/usr/libexec/git-core:$PATH"
    ;;
esac
exec "${program[@]}" "$@"
