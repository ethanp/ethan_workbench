#!/bin/bash
# Registers record_change_hook.mjs in ~/.claude/settings.json for every Claude
# Code session on this Mac. Idempotent; other settings and hooks are kept.
set -euo pipefail

HOOK_FOLDER="$(cd "$(dirname "$0")" && pwd)"

/opt/homebrew/bin/node - "$HOOK_FOLDER/record_change_hook.mjs" "$HOME/.claude/settings.json" <<'NODE'
const { readFileSync, writeFileSync } = require('node:fs');
const [hookPath, settingsPath] = process.argv.slice(2);
const settings = JSON.parse(readFileSync(settingsPath, 'utf8'));
settings.hooks ??= {};
for (const event of ['PostToolUse', 'PostToolUseFailure']) {
  const others = (settings.hooks[event] ?? []).filter(
    (group) => !group.hooks.some((each) => each.command?.endsWith('/record_change_hook.mjs')),
  );
  settings.hooks[event] = [...others, {
    matcher: 'Bash|Edit|Write|NotebookEdit',
    hooks: [{ type: 'command', command: `/opt/homebrew/bin/node ${hookPath}`, async: true }],
  }];
}
writeFileSync(settingsPath, `${JSON.stringify(settings, null, 2)}\n`);
NODE
echo "Change hook registered in ~/.claude/settings.json"
