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
