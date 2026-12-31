#!/usr/bin/env node
// Claude Code sessions opened while this file was the change hook still run it
// after every tool call. Once none of those is open, this can go.
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

process.exitCode = spawnSync(
  '/bin/bash', [fileURLToPath(new URL('record-change-hook.sh', import.meta.url))], { stdio: 'inherit' },
).status ?? 1;
