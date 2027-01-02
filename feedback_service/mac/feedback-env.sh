# Sourced: exports where the feedback service answers and its password, from
# Flutter/ethan_sync/home_server.env. Needs ACTIVE_ROOT.
HOME_SERVER_ENV="$ACTIVE_ROOT/Flutter/ethan_sync/home_server.env"

env_value() {
  { grep -E "^$2=" "$1" || true; } | head -1 | cut -d= -f2- | tr -d '\r'
}

FEEDBACK_URLS=""
for host_name in SERVER_HOST_LAN SERVER_HOST_TAILSCALE; do
  host="$(env_value "$HOME_SERVER_ENV" "$host_name")"
  if [ -n "$host" ]; then FEEDBACK_URLS="$FEEDBACK_URLS http://$host:3005"; fi
done
FEEDBACK_PASSWORD="$(env_value "$HOME_SERVER_ENV" FEEDBACK_PASSWORD)"
export FEEDBACK_URLS FEEDBACK_PASSWORD

# A loop started before start-feedback-sessions.sh started itself over still
# runs programs that are gone. It reads this file on each pass, so it moves to
# the script as it is now from here. A daemon that old asks factory.mjs for the
# release train, which it no longer has, so it is restarted too. Once no such
# loop runs, this can go.
if [[ "${0##*/}" == start-feedback-sessions.sh && -z "${STARTS_ITSELF_OVER:-}" ]]; then
  "$ACTIVE_ROOT/Flutter/workbench/scripts/workbench" daemon restart &
  exec /bin/bash "$0" "$@"
fi

# The daily build sweep installed before the factory's scripts were compiled
# Dart still runs the one that is gone, and a daemon that old still asks
# factory.mjs what the factory runs. The starter loop installs the sweep again
# and restarts the daemon. Once that has happened on this Mac, this can go.
if [[ -n "${STARTS_ITSELF_OVER:-}" ]] && grep -q 'build_sweep\.mjs' \
  "$HOME/Library/LaunchAgents/com.ethan.workbench.build-sweep.plist" 2>/dev/null; then
  "$ACTIVE_ROOT/Flutter/workbench/factory/mac/install-build-sweep.sh" || true
  "$ACTIVE_ROOT/Flutter/workbench/scripts/workbench" daemon restart &
fi

# The change hook registered before it was compiled Dart runs a Node file that
# now only passes the call on. The starter loop registers the script instead,
# and restarts the daemon, which checks the registration. Once that has
# happened on this Mac, this can go.
if [[ -n "${STARTS_ITSELF_OVER:-}" ]] && grep -q 'record_change_hook\.mjs' \
  "$HOME/.claude/settings.json" 2>/dev/null; then
  "$ACTIVE_ROOT/Flutter/workbench/agent_work/install-record-change-hook.sh" &&
    "$ACTIVE_ROOT/Flutter/workbench/scripts/workbench" daemon restart &
fi

# The change hook was also registered for report_plan, whose plan only the
# feedback service keeps now. The hook ignores those calls, so this only saves
# starting it. Once that has happened on this Mac, this can go.
if [[ -n "${STARTS_ITSELF_OVER:-}" ]] && grep -q \
  'update_progress_checklist|mcp__feedback__report_plan' \
  "$HOME/.claude/settings.json" 2>/dev/null; then
  "$ACTIVE_ROOT/Flutter/workbench/agent_work/install-record-change-hook.sh" &
fi

# A daemon installed before it was compiled still runs as `flutter test`, and
# nothing restarts it should the restart after its code landed not happen. A
# restart, which waits until it would interrupt nothing, moves it over. Once
# this Mac's LaunchAgent no longer names the test, this and
# tool/workbench_daemon_harness.dart can go.
if [[ -n "${STARTS_ITSELF_OVER:-}" ]] && grep -q 'workbench_daemon_harness' \
  "$HOME/Library/LaunchAgents/com.ethan.workbench.daemon.plist" 2>/dev/null; then
  "$ACTIVE_ROOT/Flutter/workbench/scripts/workbench" daemon restart &
fi
