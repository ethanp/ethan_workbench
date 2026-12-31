#!/bin/bash
# Registers question-hook.sh in ~/.claude/settings.json for every Claude Code
# session on this Mac, in place of wherever it was before. Idempotent; other settings and hooks are kept.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"

/bin/bash "$MAC_SCRIPTS/feedback-factory.sh" --build

/opt/homebrew/bin/node - "$MAC_SCRIPTS/question-hook.sh" "$HOME/.claude/settings.json" <<'NODE'
const { readFileSync, writeFileSync } = require('node:fs');
const [command, settingsPath] = process.argv.slice(2);
const settings = JSON.parse(readFileSync(settingsPath, 'utf8'));
const day = 24 * 60 * 60;
const events = {
  PermissionRequest: { hook: { timeout: day } },
  Stop: { hook: { timeout: day, asyncRewake: true } },
  PostToolUse: { matcher: 'AskUserQuestion|mcp__hearthbot__post_message', hook: {} },
  UserPromptSubmit: { hook: {} },
  SessionEnd: { hook: {} },
};
settings.hooks ??= {};
for (const [event, { matcher, hook }] of Object.entries(events)) {
  const others = (settings.hooks[event] ?? []).filter((group) => !group.hooks.some((each) => each.command?.endsWith('/question-hook.sh')));
  settings.hooks[event] = [...others, { ...(matcher && { matcher }), hooks: [{ type: 'command', command, ...hook }] }];
}
writeFileSync(settingsPath, `${JSON.stringify(settings, null, 2)}\n`);
NODE
echo "Question hook registered in ~/.claude/settings.json"
