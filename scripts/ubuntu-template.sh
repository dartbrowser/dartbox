#!/bin/bash
#
# Give DartBox an Ubuntu template for AI agents, with one command:
#
#   curl -fsSL https://dartbrowser.com/dartbox/ubuntu.sh | bash
#
# Options go after "bash -s --", for example: curl -fsSL ... | bash -s -- --desktop
#
#   --desktop         The desktop version, for agents that use the screen: adds Ubuntu's desktop.
#   --release WHICH   lts: the newest Ubuntu LTS (the default). latest: the newest Ubuntu
#                     release, LTS or not. Or a version, such as 26.04.
#   --name NAME       Name of the template (default: Ubuntu Agent).
#   --memory MIB      Memory of the template and its sessions (default: 4096).
#   --cpus N          Processor cores (default: 4).
#   --disk GIB        Disk size (default: 64). Only what the guest uses takes space on your Mac.
#   --prepare-only    Download and check Ubuntu and build the setup disk, but make no template.
#   -h, --help        Show this help.
#
# It asks Ubuntu which release is the newest, downloads Ubuntu's official cloud image for your
# Mac's processor (ARM64 on Apple silicon, AMD64 on Intel) from cloud-images.ubuntu.com, checks
# it against the SHA256SUMS Ubuntu publishes next to it, and imports it into DartBox. The
# template then starts once and sets itself up with cloud-init: it installs the QEMU guest agent
# and common tools, creates the account agents work in (templates/ubuntu/prepare-template.sh),
# and switches itself off. A disposable session checks that it works. Run it again later for a
# newer Ubuntu.
#
# Part of DartBox, licensed under the Apache License 2.0.

set -euo pipefail

REPOSITORY="${DARTBOX_REPOSITORY:-dartbrowser/dartbox}"
SOURCE_REF="${DARTBOX_SOURCE_REF:-main}"
APP_ID="com.dartbrowser.dartbox.DartBox"
META_RELEASE="${UBUNTU_META_RELEASE:-https://changelogs.ubuntu.com/meta-release}"
CLOUD_IMAGES="${UBUNTU_CLOUD_IMAGES:-https://cloud-images.ubuntu.com/releases}"
CACHE="${DARTBOX_UBUNTU_CACHE:-$HOME/Library/Caches/DartBox/Ubuntu}"
RELEASE="lts"
NAME="Ubuntu Agent"
MEMORY=4096
CPUS=4
DISK_GIB=64
DESKTOP=0
PREPARE_ONLY=0
WORK=""
DARTCTL=""

if [ -t 1 ]; then
    BOLD=$'\033[1m'; RED=$'\033[31m'; YELLOW=$'\033[33m'; RESET=$'\033[0m'
else
    BOLD=""; RED=""; YELLOW=""; RESET=""
fi

say () { printf '%s\n' "$*"; }
step () { printf '%s==>%s %s\n' "$BOLD" "$RESET" "$*"; }
warn () { printf '%swarning:%s %s\n' "$YELLOW" "$RESET" "$*" >&2; }
fail () { printf '%serror:%s %s\n' "$RED" "$RESET" "$*" >&2; exit 1; }

usage () {
    sed -n '3,26p' "${BASH_SOURCE[0]:-}" 2>/dev/null | sed 's/^# \{0,1\}//' && return
    say "Usage: ubuntu-template.sh [--desktop] [--release lts|latest|VERSION] [--name NAME] [--memory MIB] [--cpus N] [--disk GIB] [--prepare-only]"
}

cleanup () {
    if [ -n "$WORK" ] && [ -d "$WORK" ]; then
        rm -rf "$WORK"
    fi
}

CURL_OPTIONS=(--proto '=https' --tlsv1.2 -fL --retry 3 --connect-timeout 20)

# Ubuntu's name for this Mac's processor: arm64 on Apple silicon, also when this shell runs under Rosetta
ubuntu_arch () {
    if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ]; then
        echo arm64
    else
        echo amd64
    fi
}

# Supported releases that match $1, newest first, one "codename version" per line, from the
# list Ubuntu's own upgrade tool reads. lts: LTS releases. latest: every release. Otherwise a
# version prefix such as 26.04, whether or not it is still supported.
releases () {
    awk -v want="$1" '
        BEGIN { RS = ""; FS = "\n" }
        {
            dist = ""; version = ""; supported = ""
            for (i = 1; i <= NF; i++) {
                if ($i ~ /^Dist: /) dist = substr($i, 7)
                else if ($i ~ /^Version: /) version = substr($i, 10)
                else if ($i ~ /^Supported: /) supported = substr($i, 12)
            }
            if (dist == "" || version == "") next
            if (want == "lts") { if (supported != "1" || version !~ / LTS$/) next }
            else if (want == "latest") { if (supported != "1") next }
            else if (index(version, want) != 1) next
            n++; d[n] = dist; v[n] = version
        }
        END { for (i = n; i >= 1; i--) print d[i], v[i] }
    ' "$2"
}

# Name and SHA-256 of the server cloud image for $2 in the SHA256SUMS file $1
image_in_sums () {
    awk -v arch="$2" '{ name = $2; sub(/^\*/, "", name); if (name ~ ("-server-cloudimg-" arch "\\.img$")) { print name, $1; exit } }' "$1"
}

sha256_of () {
    shasum -a 256 "$1" | awk '{ print $1 }'
}

find_dartctl () {
    local candidate
    for candidate in "${DARTCTL_PATH:-}" "$(command -v dartctl 2>/dev/null || true)" /Applications/DartBox.app/Contents/MacOS/dartctl "$HOME/Applications/DartBox.app/Contents/MacOS/dartctl"; do
        if [ -n "$candidate" ] && [ -x "$candidate" ]; then
            echo "$candidate"
            return
        fi
    done
    return 1
}

# Run an AppleScript from standard input with arguments; DartBox is addressed by its bundle ID.
# ${1+"$@"}: vm_names has no arguments, and bash 3.2 may treat an empty "$@" as unbound under set -u
applescript () {
    osascript - ${1+"$@"}
}

vm_names () {
    applescript <<'APPLESCRIPT'
on run argv
	tell application id "com.dartbrowser.dartbox.DartBox"
		set vmNames to name of every virtual machine
	end tell
	set AppleScript's text item delimiters to linefeed
	return vmNames as text
end run
APPLESCRIPT
}

# Make the template from the Ubuntu image ($3) and the setup disk ($4); prints its ID
create_vm () {
    applescript "$@" <<'APPLESCRIPT'
on run argv
	set vmName to item 1 of argv
	set vmArch to item 2 of argv
	set systemImage to POSIX file (item 3 of argv)
	set setupImage to POSIX file (item 4 of argv)
	set vmMemory to (item 5 of argv) as integer
	set vmCores to (item 6 of argv) as integer
	tell application id "com.dartbrowser.dartbox.DartBox"
		with timeout of 1800 seconds
			-- the system disk first, then the setup disk; both are copied into the virtual machine
			set vm to make new virtual machine with properties {backend:qemu, configuration:{name:vmName, architecture:vmArch, memory:vmMemory, cpu cores:vmCores, drives:{{source:systemImage, interface:VirtIO}, {source:setupImage, raw:true, interface:VirtIO}}, displays:{{dynamic resolution:true}}}}
			return id of vm
		end timeout
	end tell
end run
APPLESCRIPT
}

# Grow the system disk of VM $1 to $2 MiB and keep the setup disk; with 0, remove the setup disk
update_drives () {
    applescript "$@" <<'APPLESCRIPT'
on run argv
	set vmID to item 1 of argv
	set sizeMib to (item 2 of argv) as integer
	tell application id "com.dartbrowser.dartbox.DartBox"
		with timeout of 1800 seconds
			set vm to virtual machine id vmID
			set cfg to configuration of vm
			set ds to drives of cfg
			if sizeMib > 0 then
				set drives of cfg to {{id:(id of item 1 of ds), guest size:sizeMib}, {id:(id of item 2 of ds)}}
			else
				set drives of cfg to {{id:(id of item 1 of ds)}}
			end if
			update configuration vm with cfg
		end timeout
	end tell
end run
APPLESCRIPT
}

# Wait up to $2 minutes for VM $1 to stop
wait_until_stopped () {
    local vm="$1" minutes="$2" waited=0 status
    while [ "$waited" -lt $((minutes * 60)) ]; do
        status="$("$DARTCTL" status "$vm" 2>/dev/null || echo unknown)"
        if [ "$status" = "stopped" ]; then
            echo "$waited"
            return 0
        fi
        sleep 10
        waited=$((waited + 10))
        if [ $((waited % 300)) -eq 0 ]; then
            say "   still setting up after $((waited / 60)) minutes" >&2
        fi
    done
    return 1
}

# The cloud-init files that turn Ubuntu's cloud image into a template, in directory $1
write_seed () {
    local dir="$1" prepare="$2" desktop="$3"
    mkdir -p "$dir"
    cat > "$dir/meta-data" <<EOF
instance-id: dartbox-$(date -u +%Y%m%d%H%M%S)
local-hostname: ubuntu-agent
EOF
    {
        cat <<'EOF'
#cloud-config
# Written by DartBox: it turns Ubuntu's cloud image into a template for agent sessions, then
# switches off. The steps are in /root/prepare-template.sh while it runs, and in the DartBox
# repository: templates/ubuntu/prepare-template.sh
hostname: ubuntu-agent
# no default "ubuntu" account: prepare-template.sh creates the account agents work in
users: []
ssh_pwauth: false
package_update: true
package_upgrade: true
write_files:
  # every session gets a new network card address, so match any wired card by name rather than
  # by the address this first start had
  - path: /etc/netplan/90-dartbox.yaml
    permissions: "0600"
    content: |
      network:
        version: 2
        ethernets:
          dartbox-en:
            match:
              name: "en*"
            dhcp4: true
          dartbox-eth:
            match:
              name: "eth*"
            dhcp4: true
  - path: /root/prepare-template.sh
    permissions: "0700"
    encoding: b64
EOF
        printf '    content: %s\n' "$(base64 < "$prepare" | tr -d '\n')"
        cat <<EOF
runcmd:
  - [env, "DARTBOX_DESKTOP=$desktop", bash, /root/prepare-template.sh]
  - [rm, -f, /root/prepare-template.sh, /etc/netplan/50-cloud-init.yaml]
  # sessions start faster without it, and the setup disk is removed after this first start
  - [touch, /etc/cloud/cloud-init.disabled]
# switch off only when the template is ready, so a failed setup stays on screen to be read
power_state:
  mode: poweroff
  message: DartBox template ready
  timeout: 60
  condition: test -f /var/lib/dartbox/template-ready
EOF
    } > "$dir/user-data"
}

main () {
    while [ $# -gt 0 ]; do
        case "$1" in
        --desktop) DESKTOP=1 ;;
        --release) [ $# -ge 2 ] || fail "--release needs lts, latest or a version such as 26.04"; RELEASE="$2"; shift ;;
        --name) [ $# -ge 2 ] && [ -n "$2" ] || fail "--name needs a name"; NAME="$2"; shift ;;
        --memory) [ $# -ge 2 ] || fail "--memory needs a size in MiB"; MEMORY="$2"; shift ;;
        --cpus) [ $# -ge 2 ] || fail "--cpus needs a number"; CPUS="$2"; shift ;;
        --disk) [ $# -ge 2 ] || fail "--disk needs a size in GiB"; DISK_GIB="$2"; shift ;;
        --prepare-only) PREPARE_ONLY=1 ;;
        -h|--help) usage; exit 0 ;;
        *) fail "unknown option: $1 (see --help)" ;;
        esac
        shift
    done
    case "$RELEASE" in
    lts|latest) ;;
    *) [[ "$RELEASE" =~ ^[0-9]{2}\.[0-9]{2}$ ]] || fail "--release must be lts, latest or a version such as 26.04" ;;
    esac
    [[ "$MEMORY" =~ ^[0-9]+$ ]] && [ "$MEMORY" -ge 1024 ] || fail "--memory must be at least 1024 (MiB)"
    [[ "$CPUS" =~ ^[0-9]+$ ]] && [ "$CPUS" -ge 1 ] || fail "--cpus must be a positive number"
    [[ "$DISK_GIB" =~ ^[0-9]+$ ]] && [ "$DISK_GIB" -ge 16 ] || fail "--disk must be at least 16 (GiB)"
    [ "$(uname -s)" = "Darwin" ] || fail "DartBox runs on macOS only."
    trap cleanup EXIT
    WORK="$(mktemp -d "${TMPDIR:-/tmp}/dartbox-ubuntu.XXXXXX")"

    local arch qemu_arch processor
    arch="$(ubuntu_arch)"
    if [ "$arch" = "arm64" ]; then qemu_arch=aarch64; processor="Apple silicon"; else qemu_arch=x86_64; processor="Intel"; fi

    if [ "$PREPARE_ONLY" -eq 0 ]; then
        DARTCTL="$(find_dartctl)" || fail "DartBox is not installed. Install it first: curl -fsSL https://dartbrowser.com/dartbox/install.sh | bash"
        step "Checking DartBox"
        say "macOS may ask whether Terminal can control DartBox: allow it, so this can make the template."
        local names
        names="$(vm_names)" || fail "Could not reach DartBox. Open it once, allow Terminal to control it if macOS asks, then run this again."
        if grep -Fx -- "$NAME" <<< "$names" > /dev/null; then
            fail "DartBox already has a virtual machine named \"$NAME\". Choose another name with --name, or delete that one first."
        fi
    fi

    step "Finding the newest Ubuntu"
    curl "${CURL_OPTIONS[@]}" -sS -o "$WORK/meta-release" "$META_RELEASE" || fail "Could not reach Ubuntu ($META_RELEASE). Check your internet connection."
    # through a file: under pipefail, head closing the pipe early could fail the whole script
    releases "$RELEASE" "$WORK/meta-release" > "$WORK/releases"
    head -3 "$WORK/releases" > "$WORK/candidates"
    [ -s "$WORK/candidates" ] || fail "Ubuntu lists no release that matches \"$RELEASE\"."
    # a release that is days old may not have its cloud images yet: fall back to the one before
    local dist="" version="" image="" checksum="" candidate_dist candidate_version line
    while read -r candidate_dist candidate_version; do
        if curl "${CURL_OPTIONS[@]}" -sS -o "$WORK/SHA256SUMS" "$CLOUD_IMAGES/$candidate_dist/release/SHA256SUMS" 2>/dev/null; then
            line="$(image_in_sums "$WORK/SHA256SUMS" "$arch")"
            if [ -n "$line" ]; then
                dist="$candidate_dist"; version="$candidate_version"
                image="${line% *}"; checksum="${line##* }"
                break
            fi
        fi
        warn "Ubuntu $candidate_version has no $arch cloud image yet; trying the release before it."
    done < "$WORK/candidates"
    [ -n "$image" ] || fail "Could not find an Ubuntu cloud image for $processor Macs on $CLOUD_IMAGES."
    say "Ubuntu $version ($dist) for $processor"

    step "Downloading Ubuntu from cloud-images.ubuntu.com"
    mkdir -p "$CACHE"
    # the download, and the copy DartBox makes of it
    local free_kb
    free_kb="$(df -Pk "$CACHE" | awk 'NR == 2 { print $4 }')"
    [ "${free_kb:-0}" -ge $((6 * 1024 * 1024)) ] || fail "This needs about 6 GB of free space on your Mac; free some and run this again."
    local target="$CACHE/$image"
    if [ -f "$target" ] && [ "$(sha256_of "$target")" = "$checksum" ]; then
        say "Already downloaded: $target"
    else
        local progress="-sS" status=0
        [ -t 2 ] && progress="-#"
        curl "${CURL_OPTIONS[@]}" "$progress" -C - -o "$target.part" "$CLOUD_IMAGES/$dist/release/$image" || status=$?
        step "Checking the download"
        if [ ! -f "$target.part" ] || [ "$(sha256_of "$target.part")" != "$checksum" ]; then
            # complete but wrong, or refused by the server (22): continuing it would fail again
            case "$status" in
            0|22) rm -f "$target.part" ;;
            esac
            [ "$status" -ne 0 ] || fail "The download does not match Ubuntu's SHA256SUMS. Nothing was changed; run this again."
            fail "The download stopped (curl error $status). Run this again to continue where it stopped."
        fi
        mv "$target.part" "$target"
        say "SHA-256 matches Ubuntu's SHA256SUMS."
    fi
    # Ubuntu's cloud images are QCOW2 disks despite their .img name
    [ "$(head -c 4 "$target" | od -An -tx1 | tr -d ' \n')" = "514649fb" ] || fail "$image is not a QCOW2 disk image."

    step "Building the setup disk"
    local prepare="$WORK/prepare-template.sh" here=""
    if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
        here="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
    fi
    if [ -n "$here" ] && [ -f "$here/../templates/ubuntu/prepare-template.sh" ]; then
        cp "$here/../templates/ubuntu/prepare-template.sh" "$prepare"
    else
        curl "${CURL_OPTIONS[@]}" -sS -o "$prepare" "https://raw.githubusercontent.com/$REPOSITORY/$SOURCE_REF/templates/ubuntu/prepare-template.sh" \
            || fail "Could not download DartBox's template script from GitHub."
    fi
    write_seed "$WORK/seed" "$prepare" "$DESKTOP"
    local setup="$WORK/dartbox-setup.iso"
    # cloud-init finds its settings on a disk named cidata
    hdiutil makehybrid -quiet -iso -joliet -default-volume-name cidata -o "$setup" "$WORK/seed" \
        || fail "Could not build the setup disk with hdiutil."

    if [ "$PREPARE_ONLY" -eq 1 ]; then
        cp "$setup" "$CACHE/dartbox-setup.iso"
        say ""
        say "${BOLD}Ubuntu $version is ready to import.${RESET}"
        say "  Image:       $target"
        say "  Setup disk:  $CACHE/dartbox-setup.iso"
        return
    fi

    step "Making the template \"$NAME\" in DartBox"
    local vm
    vm="$(create_vm "$NAME" "$qemu_arch" "$target" "$setup" "$MEMORY" "$CPUS")" || fail "DartBox could not make the virtual machine."
    [ -n "$vm" ] || fail "DartBox did not say which virtual machine it made."
    update_drives "$vm" $((DISK_GIB * 1024)) || fail "DartBox could not grow the disk of \"$NAME\" to $DISK_GIB GiB. You can delete it in DartBox."

    step "Setting up Ubuntu in the template"
    if [ "$DESKTOP" -eq 1 ]; then
        say "This takes about 20 minutes with the desktop: Ubuntu updates itself and installs the tools."
    else
        say "This takes about 5 to 10 minutes: Ubuntu updates itself and installs the tools."
    fi
    say "You can watch it in DartBox's window for \"$NAME\". It switches itself off when it is done."
    "$DARTCTL" start "$vm" --persistent >/dev/null || fail "DartBox could not start \"$NAME\"."
    local seconds
    if ! seconds="$(wait_until_stopped "$vm" $((DESKTOP == 1 ? 120 : 60)))"; then
        fail "\"$NAME\" did not finish setting up in time. Open its window in DartBox to see where it stopped; if it has no network, check the guest network in DartBox's Settings. You can delete it and run this again."
    fi
    if [ "$seconds" -lt 60 ]; then
        fail "\"$NAME\" stopped right after it started. Open DartBox to see what went wrong, delete it, and run this again."
    fi
    update_drives "$vm" 0 || warn "Could not remove the setup disk from \"$NAME\"; it is harmless."
    rm -f "$target"

    step "Checking the template with a disposable session"
    local session
    session="$("$DARTCTL" session create "$vm" --ttl 30)" || fail "Could not start a session from \"$NAME\"."
    local ok=1
    "$DARTCTL" session wait "$session" --timeout 300 >/dev/null || ok=0
    if [ "$ok" -eq 1 ]; then
        "$DARTCTL" exec "$session" --cmd /usr/bin/test -f /var/lib/dartbox/template-ready || ok=0
    fi
    "$DARTCTL" session destroy "$session" >/dev/null || warn "Could not destroy the test session $session; destroy it with: dartctl session destroy $session"
    [ "$ok" -eq 1 ] || fail "The test session from \"$NAME\" did not answer. Open \"$NAME\" in DartBox to look at it."

    say ""
    say "${BOLD}Ubuntu $version is ready in DartBox as \"$NAME\".${RESET}"
    say "  Give an agent its own copy:  dartctl session create \"$NAME\""
    say "  Wait until it is up:         dartctl session wait <session>"
    say "  Run a command in it:         dartctl exec <session> --cmd /usr/bin/uname -a"
    say "  Throw it away:               dartctl session destroy <session>"
    say "  Add your agent's tools:      https://github.com/$REPOSITORY/blob/main/Documentation/Templates.md#add-your-agents-tools"
}

# everything runs from here, so a download cut short cannot run half of the script;
# ${1+"$@"} rather than "$@", which old versions of bash (macOS has 3.2) may treat as unbound under set -u
main ${1+"$@"}
