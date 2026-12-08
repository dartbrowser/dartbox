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
#   AGENT_USER       account to create for agents (default: agent)
#   EXTRA_PACKAGES   more apt packages to install
#   DARTBOX_DESKTOP  1 to also install Ubuntu's desktop and log the agent in to it, for agents
#                    that work from screenshots
#
# scripts/ubuntu-template.sh runs this in Ubuntu's cloud image when it builds a template.
#
# Part of DartBox, licensed under the Apache License, Version 2.0.

set -euo pipefail

AGENT_USER="${AGENT_USER:-agent}"
EXTRA_PACKAGES="${EXTRA_PACKAGES:-}"
DARTBOX_DESKTOP="${DARTBOX_DESKTOP:-0}"
# a guest that has just started may be updating packages itself: wait for it instead of failing
APT=(apt-get -o DPkg::Lock::Timeout=900)

if [ "$(id -u)" -ne 0 ]; then
    echo "Run this as root: sudo bash $0" >&2
    exit 1
fi

echo "==> Installing packages"
export DEBIAN_FRONTEND=noninteractive
"${APT[@]}" update
# shellcheck disable=SC2086
"${APT[@]}" install -y --no-install-recommends \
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

if [ "$DARTBOX_DESKTOP" = "1" ]; then
    echo "==> Installing a desktop"
    "${APT[@]}" install -y ubuntu-desktop-minimal
    # the agent is logged in automatically, so an agent that works from screenshots finds a desktop
    mkdir -p /etc/gdm3
    printf '[daemon]\nAutomaticLoginEnable=true\nAutomaticLogin=%s\n' "$AGENT_USER" > /etc/gdm3/custom.conf
    # and the screen never locks or blanks: nobody is there to type a password
    mkdir -p /etc/dconf/profile /etc/dconf/db/local.d
    printf 'user-db:user\nsystem-db:local\n' > /etc/dconf/profile/user
    printf '[org/gnome/desktop/session]\nidle-delay=uint32 0\n\n[org/gnome/desktop/screensaver]\nlock-enabled=false\nidle-activation-enabled=false\n\n[org/gnome/desktop/lockdown]\ndisable-lock-screen=true\n' > /etc/dconf/db/local.d/00-dartbox
    dconf update
    # skip the welcome wizard on the agent's first login
    AGENT_HOME="$(getent passwd "$AGENT_USER" | cut -d: -f6)"
    mkdir -p "$AGENT_HOME/.config"
    echo yes > "$AGENT_HOME/.config/gnome-initial-setup-done"
    chown -R "$AGENT_USER:" "$AGENT_HOME/.config"
    systemctl set-default graphical.target
fi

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
"${APT[@]}" clean
rm -rf /var/lib/apt/lists/*
journalctl --rotate >/dev/null 2>&1 && journalctl --vacuum-time=1s >/dev/null 2>&1 || true

# last, so that it only exists when everything above worked; DartBox checks for it
mkdir -p /var/lib/dartbox
date -u '+%Y-%m-%dT%H:%M:%SZ' > /var/lib/dartbox/template-ready

cat <<EOF

Done. Install your agent's tools as '$AGENT_USER' (sudo -u $AGENT_USER -i), then shut
down the guest with 'sudo poweroff'. Do not leave API keys or other secrets in the
template: give them to each session instead.
EOF
