#!/bin/bash
# Lets the current user run exactly the powermetrics command the workbench
# daemon streams for the Factory's chip power and heat, without a password. Run once: sudo scripts/install_powermetrics_sudoers.sh
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Run with sudo: sudo $0"
  exit 1
fi

TARGET_USER="${SUDO_USER:?run via sudo from your own account}"
SUDOERS_FILE=/etc/sudoers.d/workbench-powermetrics
TEMP_FILE="$(mktemp)"

# Commas in sudoers arguments must be escaped.
echo "$TARGET_USER ALL=(root) NOPASSWD: /usr/bin/powermetrics --samplers cpu_power\\,thermal -i 15000" > "$TEMP_FILE"

visudo -cf "$TEMP_FILE"
install -m 0440 -o root -g wheel "$TEMP_FILE" "$SUDOERS_FILE"
rm "$TEMP_FILE"
echo "Installed $SUDOERS_FILE"
