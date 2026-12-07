#!/bin/bash
#
# Prepare an Ubuntu guest to be a DartBox agent template.
#
# Run as root inside the guest, while the template runs with its changes saved
# ("Run and Save Changes", or `dartctl start TEMPLATE --persistent`):
#
#   sudo bash prepare-template.sh
#
# It installs the QEMU guest agent (which `dartctl exec`, `file` and `session wait`
# use) and common tools, creates the account agents work in, and resets the
# machine identity so that every session gets its own.
#
# Environment:
#   AGENT_USER    account to create for agents (default: agent)
#   EXTRA_PACKAGES  more apt packages to install
#
# Part of DartBox, licensed under the Apache License, Version 2.0.

set -euo pipefail

AGENT_USER="${AGENT_USER:-agent}"
EXTRA_PACKAGES="${EXTRA_PACKAGES:-}"

if [ "$(id -u)" -ne 0 ]; then
    echo "Run this as root: sudo bash $0" >&2
    exit 1
fi

echo "==> Installing packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update
# shellcheck disable=SC2086
apt-get install -y --no-install-recommends \
    qemu-guest-agent spice-vdagent \
    ca-certificates curl wget gnupg git jq unzip zip rsync less nano \
    build-essential pkg-config \
    python3 python3-pip python3-venv \
    nodejs npm \
    $EXTRA_PACKAGES

echo "==> Starting the QEMU guest agent"
# the unit is started by udev when the guest agent port appears, so it cannot be enabled
systemctl start qemu-guest-agent || echo "warning: the guest agent did not start; is this a QEMU virtual machine?" >&2

echo "==> Creating the account '$AGENT_USER'"
if ! id "$AGENT_USER" >/dev/null 2>&1; then
    useradd --create-home --shell /bin/bash "$AGENT_USER"
    passwd --lock "$AGENT_USER" >/dev/null
fi
# the agent has full control of this disposable guest
SUDOERS="/etc/sudoers.d/90-dartbox-agent"
echo "$AGENT_USER ALL=(ALL) NOPASSWD:ALL" > "$SUDOERS"
chmod 0440 "$SUDOERS"
visudo -cf "$SUDOERS" >/dev/null

echo "==> Keeping sessions quick to start"
# a session lives minutes or hours: updating packages in each one wastes its time and traffic
systemctl disable --now unattended-upgrades.service apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true

echo "==> Giving every session its own identity"
# systemd makes a new machine ID at boot when the file is empty, and a disposable run discards
# it, so sessions started side by side do not share one (DHCP identifies the guest by it)
truncate -s 0 /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -s /etc/machine-id /var/lib/dbus/machine-id

echo "==> Cleaning up"
apt-get clean
rm -rf /var/lib/apt/lists/*
journalctl --rotate >/dev/null 2>&1 && journalctl --vacuum-time=1s >/dev/null 2>&1 || true

cat <<EOF

Done. Install your agent's tools as '$AGENT_USER' (sudo -u $AGENT_USER -i), then shut
down the guest with 'sudo poweroff'. Do not leave API keys or other secrets in the
template: give them to each session instead.
EOF
