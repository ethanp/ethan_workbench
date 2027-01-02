#!/bin/bash
# Compiles the feedback service, bin/feedback_service.dart: for the Linux home
# server into feedback_service/build/, which the Dockerfile takes, or with
# --host for this Mac. Prints the program's path; what the compiler says goes to
# stderr.
set -euo pipefail

SERVICE="$(cd "$(dirname "$0")" && pwd)"
WORKBENCH="$(cd "$SERVICE/.." && pwd)"
DART=/opt/homebrew/share/flutter/bin/cache/dart-sdk/bin/dart
output="$SERVICE/build"
target=(--target-os linux --target-arch x64)
if [[ "${1:-}" == --host ]]; then
  output="$SERVICE/build/host"
  target=()
fi

cd "$WORKBENCH"
if [[ ! -f .dart_tool/package_config.json ]]; then
  /opt/homebrew/bin/flutter pub get >&2
fi
version="$("$WORKBENCH/scripts/source-version")"
# Bash 3.2 reads an empty array as unset.
"$DART" build cli ${target[@]+"${target[@]}"} --target bin/feedback_service.dart -o "$output" >&2
echo "$version" > "$output/bundle/version"
echo "$output/bundle/bin/feedback_service"
