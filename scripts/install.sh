#!/bin/bash
#
# Install DartBox on this Mac with one command:
#
#   curl -fsSL https://dartbrowser.com/dartbox/install.sh | bash
#
# Options go after "bash -s --", for example: curl -fsSL ... | bash -s -- --uninstall
#
#   --version X.Y.Z   Install that release instead of the latest one.
#   --dir DIR         Install DartBox.app in DIR instead of /Applications.
#   --bin-dir DIR     Link dartctl in DIR instead of /usr/local/bin.
#   --no-dartctl      Do not put the dartctl command line tool on your PATH.
#   --uninstall       Remove DartBox and dartctl. Your virtual machines are kept.
#   -h, --help        Show this help.
#
# The installer downloads DartBox for your Mac's processor from the GitHub releases of
# https://github.com/dartbrowser/dartbox, where GitHub Actions builds it from the public
# source. It checks the download against the release's SHA256SUMS (and against GitHub's
# build attestation when the GitHub CLI is installed and signed in), checks the app's
# signature, puts DartBox.app in /Applications and links dartctl in /usr/local/bin. Run
# it again to update. Read the script before you run it: it changes nothing else.
#
# Part of DartBox, licensed under the Apache License 2.0.

set -euo pipefail

REPOSITORY="${DARTBOX_REPOSITORY:-dartbrowser/dartbox}"
APP_NAME="DartBox"
INSTALL_DIR="/Applications"
BIN_DIR="/usr/local/bin"
MINIMUM_MACOS=12
VERSION=""
LINK_DARTCTL=1
ACTION="install"
WORK=""
DARTCTL_LINKED=0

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
    sed -n '3,23p' "${BASH_SOURCE[0]:-}" 2>/dev/null | sed 's/^# \{0,1\}//' && return
    say "Usage: install.sh [--version X.Y.Z] [--dir DIR] [--bin-dir DIR] [--no-dartctl] [--uninstall]"
}

cleanup () {
    if [ -n "$WORK" ] && [ -d "$WORK" ]; then
        rm -rf "$WORK"
    fi
}

# Run a command, with sudo when the current user cannot write to $1
as_owner_of () {
    local path="$1"
    shift
    if [ -w "$path" ]; then
        "$@"
    else
        if [ -z "${ASKED_FOR_PASSWORD:-}" ]; then
            say "Your password is needed to write to $path."
            ASKED_FOR_PASSWORD=1
        fi
        sudo "$@"
    fi
}

check_mac () {
    [ "$(uname -s)" = "Darwin" ] || fail "DartBox runs on macOS only."
    local version major
    version="$(sw_vers -productVersion)"
    major="${version%%.*}"
    if [ "$major" -lt "$MINIMUM_MACOS" ]; then
        fail "DartBox needs macOS $MINIMUM_MACOS or newer; this Mac runs macOS $version."
    fi
}

# arm64 on Apple silicon, also when this shell runs under Rosetta
processor () {
    if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ]; then
        echo arm64
    else
        echo x86_64
    fi
}

check_not_running () {
    if pgrep -xq "$APP_NAME"; then
        fail "$APP_NAME is running. Stop your virtual machines, quit $APP_NAME, then run this again."
    fi
}

CURL_OPTIONS=(--proto '=https' --tlsv1.2 -L --retry 3 --connect-timeout 20)

# Download $1 to $2 and print the HTTP status: 000 when the server could not be reached.
# With "progress" as $3, show a progress bar on a terminal.
download () {
    local code show="-sS"
    if [ "${3:-}" = "progress" ] && [ -t 2 ]; then
        show="-#"
    fi
    code="$(curl "${CURL_OPTIONS[@]}" "$show" -o "$2" -w '%{http_code}' "$1")" || true
    echo "${code:-000}"
}

# Tag of the latest release, from where GitHub redirects .../releases/latest
latest_tag () {
    local url
    url="$(curl "${CURL_OPTIONS[@]}" -sS -o /dev/null -w '%{url_effective}' "https://github.com/$REPOSITORY/releases/latest")" || return 1
    case "$url" in
    */releases/tag/?*) echo "${url##*/releases/tag/}" ;;
    *) return 1 ;;
    esac
}

install_dartbox () {
    check_mac
    check_not_running
    local arch asset tag base status app_path version target
    arch="$(processor)"
    asset="$APP_NAME-macos-$arch.zip"
    if [ -n "$VERSION" ]; then
        tag="v$VERSION"
    elif ! tag="$(latest_tag)"; then
        fail "No $APP_NAME release is published yet, or GitHub could not be reached. Try again later, or build it from source: https://dartbrowser.com/dartbox-build.html"
    fi
    base="https://github.com/$REPOSITORY/releases/download/$tag"
    WORK="$(mktemp -d "${TMPDIR:-/tmp}/dartbox-install.XXXXXX")"

    step "Downloading $APP_NAME ${tag#v} for $([ "$arch" = arm64 ] && echo "Apple silicon" || echo "Intel")"
    status="$(download "$base/$asset" "$WORK/$asset" progress)"
    if [ "$status" = "404" ]; then
        fail "Release $tag has no $asset: see https://github.com/$REPOSITORY/releases"
    elif [ "$status" != "200" ]; then
        fail "The download failed (HTTP $status). Check your internet connection and try again."
    fi
    status="$(download "$base/SHA256SUMS" "$WORK/SHA256SUMS")"
    [ "$status" = "200" ] || fail "Release $tag has no SHA256SUMS to check the download against (HTTP $status)."

    step "Checking the download"
    local expected actual
    expected="$(awk -v name="$asset" '$2 == name || $2 == "*" name { print $1 }' "$WORK/SHA256SUMS")"
    actual="$(shasum -a 256 "$WORK/$asset" | awk '{ print $1 }')"
    [ -n "$expected" ] || fail "SHA256SUMS does not list $asset."
    [ "$expected" = "$actual" ] || fail "The checksum of $asset does not match SHA256SUMS. Nothing was installed."
    say "SHA-256 matches the release."
    if command -v gh >/dev/null 2>&1 && gh attestation verify --help >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
        gh attestation verify "$WORK/$asset" --repo "$REPOSITORY" >/dev/null \
            || fail "GitHub's build attestation of $asset does not verify. Nothing was installed."
        say "GitHub confirms it was built by GitHub Actions from $REPOSITORY."
    else
        say "Install and sign in to the GitHub CLI (gh) to also check where it was built."
    fi

    ditto -x -k "$WORK/$asset" "$WORK/unpacked"
    app_path="$WORK/unpacked/$APP_NAME.app"
    [ -d "$app_path" ] || fail "$asset does not contain $APP_NAME.app."
    codesign --verify --deep --strict "$app_path" 2>/dev/null || fail "The signature of $APP_NAME.app is not valid. Nothing was installed."
    version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app_path/Contents/Info.plist" 2>/dev/null || echo "?")"

    step "Installing $APP_NAME $version in $INSTALL_DIR"
    target="$INSTALL_DIR/$APP_NAME.app"
    if [ ! -d "$INSTALL_DIR" ]; then
        mkdir -p "$INSTALL_DIR" 2>/dev/null || as_owner_of "$(dirname "$INSTALL_DIR")" mkdir -p "$INSTALL_DIR"
    fi
    if [ -e "$target" ]; then
        # keep the old app until the new one is in place
        as_owner_of "$INSTALL_DIR" mv "$target" "$WORK/previous.app"
    fi
    if ! as_owner_of "$INSTALL_DIR" ditto "$app_path" "$target"; then
        if [ -d "$WORK/previous.app" ]; then
            as_owner_of "$INSTALL_DIR" rm -rf "$target"
            as_owner_of "$INSTALL_DIR" mv "$WORK/previous.app" "$target"
        fi
        fail "Could not copy $APP_NAME.app to $INSTALL_DIR."
    fi
    # curl does not quarantine what it downloads; clear the flag in case something else set it
    as_owner_of "$INSTALL_DIR" xattr -dr com.apple.quarantine "$target" 2>/dev/null || true
    if [ -d "$WORK/previous.app" ]; then
        as_owner_of "$INSTALL_DIR" rm -rf "$WORK/previous.app"
    fi

    if [ "$LINK_DARTCTL" -eq 1 ]; then
        link_dartctl "$target"
    fi

    say ""
    say "${BOLD}$APP_NAME $version is installed.${RESET}"
    say "  Open it:              open -a \"$target\""
    if [ "$DARTCTL_LINKED" -eq 1 ]; then
        say "  Command line tool:    dartctl --help"
    else
        say "  Command line tool:    \"$target/Contents/MacOS/dartctl\" --help"
    fi
    say "  Ubuntu for agents:    curl -fsSL https://dartbrowser.com/dartbox/ubuntu.sh | bash"
    say "  Run AI agents in it:  https://github.com/$REPOSITORY/blob/main/Documentation/Agents.md"
    say "  Update later by running the same command again."
    say "  Privacy: https://dartbrowser.com/dartbox-privacy.html  Terms: https://dartbrowser.com/dartbox-terms.html"
}

# Put dartctl on the PATH, without replacing a dartctl that is not DartBox's
link_dartctl () {
    local app="$1" link="$BIN_DIR/dartctl" current
    if [ -e "$link" ] || [ -L "$link" ]; then
        current="$(readlink "$link" 2>/dev/null || true)"
        case "$current" in
        */"$APP_NAME".app/Contents/MacOS/dartctl) ;;
        *)
            warn "$link exists and is not DartBox's dartctl, so it was left alone."
            return
            ;;
        esac
    fi
    step "Linking dartctl in $BIN_DIR"
    if [ ! -d "$BIN_DIR" ]; then
        if ! as_owner_of "$(dirname "$BIN_DIR")" mkdir -p "$BIN_DIR"; then
            warn "Could not create $BIN_DIR. Use $app/Contents/MacOS/dartctl instead."
            return
        fi
    fi
    if ! as_owner_of "$BIN_DIR" ln -sf "$app/Contents/MacOS/dartctl" "$link"; then
        warn "Could not link dartctl. Use $app/Contents/MacOS/dartctl instead."
        return
    fi
    DARTCTL_LINKED=1
    case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) warn "$BIN_DIR is not on your PATH. Add it to use dartctl by name." ;;
    esac
}

uninstall_dartbox () {
    [ "$(uname -s)" = "Darwin" ] || fail "DartBox runs on macOS only."
    check_not_running
    local target="$INSTALL_DIR/$APP_NAME.app" link="$BIN_DIR/dartctl" current removed=0
    if [ -d "$target" ]; then
        step "Removing $target"
        as_owner_of "$INSTALL_DIR" rm -rf "$target"
        removed=1
    fi
    if [ -L "$link" ]; then
        current="$(readlink "$link" 2>/dev/null || true)"
        case "$current" in
        */"$APP_NAME".app/Contents/MacOS/dartctl)
            step "Removing $link"
            as_owner_of "$BIN_DIR" rm -f "$link"
            removed=1
            ;;
        esac
    fi
    if [ "$removed" -eq 0 ]; then
        say "$APP_NAME is not installed in $INSTALL_DIR."
    else
        say "$APP_NAME is uninstalled."
    fi
    say "Your virtual machines and settings are kept. DartBox stores them in"
    say "~/Library/Containers/com.dartbrowser.dartbox.DartBox unless you saved them elsewhere;"
    say "delete that folder yourself to remove them too."
}

main () {
    while [ $# -gt 0 ]; do
        case "$1" in
        --version)
            [ $# -ge 2 ] || fail "--version needs a version, for example --version 0.1.0"
            VERSION="${2#v}"
            shift
            ;;
        --dir)
            [ $# -ge 2 ] || fail "--dir needs a directory"
            INSTALL_DIR="${2%/}"
            shift
            ;;
        --bin-dir)
            [ $# -ge 2 ] || fail "--bin-dir needs a directory"
            BIN_DIR="${2%/}"
            shift
            ;;
        --no-dartctl) LINK_DARTCTL=0 ;;
        --uninstall) ACTION="uninstall" ;;
        -h|--help) usage; exit 0 ;;
        *) fail "unknown option: $1 (see --help)" ;;
        esac
        shift
    done
    if [ -n "$VERSION" ] && ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+.][0-9A-Za-z.-]+)?$ ]]; then
        fail "$VERSION is not a version number like 0.1.0"
    fi
    case "$INSTALL_DIR" in
    /*) ;;
    *) INSTALL_DIR="$PWD/$INSTALL_DIR" ;;
    esac
    case "$BIN_DIR" in
    /*) ;;
    *) BIN_DIR="$PWD/$BIN_DIR" ;;
    esac
    trap cleanup EXIT
    if [ "$ACTION" = "uninstall" ]; then
        uninstall_dartbox
    else
        install_dartbox
    fi
}

# everything runs from here, so a download cut short cannot run half of the script;
# ${1+"$@"} rather than "$@", which old versions of bash (macOS has 3.2) may treat as unbound under set -u
main ${1+"$@"}
