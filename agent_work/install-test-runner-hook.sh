#!/bin/bash
# Registers require-test-runner-hook.sh in ~/.claude/settings.json for every
# Claude Code session on this Mac. Idempotent; other settings and hooks are
# kept. Feedback sessions have it from their own settings without this.
set -euo pipefail

HOOK_FOLDER="$(cd "$(dirname "$0")" && pwd)"

/bin/bash "$HOOK_FOLDER/../feedback_service/mac/feedback-factory.sh" --build

/opt/homebrew/bin/node - "$HOOK_FOLDER/require-test-runner-hook.sh" "$HOME/.claude/settings.json" <<'NODE'
const { readFileSync, writeFileSync } = require('node:fs');
const [hookPath, settingsPath] = process.argv.slice(2);
const settings = JSON.parse(readFileSync(settingsPath, 'utf8'));
settings.hooks ??= {};
const others = (settings.hooks.PreToolUse ?? []).filter(
  (group) => !group.hooks.some((each) => each.command?.endsWith('/require-test-runner-hook.sh')),
);
settings.hooks.PreToolUse = [...others, {
  matcher: 'Bash',
  hooks: [{ type: 'command', command: hookPath }],
}];
writeFileSync(settingsPath, `${JSON.stringify(settings, null, 2)}\n`);
NODE
echo "Test runner hook registered in ~/.claude/settings.json"
