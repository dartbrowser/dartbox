#!/bin/bash
#
# Build DartBox from source on this Mac.
#
# Usage: ./scripts/build_from_source.sh [options]
#
#   -a, --arch ARCH        arm64 or x86_64. Default: the architecture of this Mac.
#   -d, --deps MODE        Where QEMU and the other dependencies come from:
#                            download  prebuilt for this source tree by DartBox's CI (default)
#                            build     build them all from source here (an hour or more)
#                            auto      download, or build when none are published
#       --tools            Install the Homebrew and Python packages needed to build the
#                          dependencies (only used when they are built here).
#       --deps-only        Stop once the dependencies are ready, without building the app.
#   -o, --output DIR       Where to put DartBox.app. Default: ./build
#   -i, --install          Copy DartBox.app to /Applications when done.
#   -t, --team TEAM_ID     Sign with your own certificate instead of an ad-hoc signature.
#   -s, --identity NAME    Certificate to sign with. Default: "Apple Development".
#   -h, --help             Show this help.
#
# Most people do not need this: the installer downloads DartBox built by GitHub Actions,
#   curl -fsSL https://dartbrowser.com/dartbox/install.sh | bash
# See Documentation/BuildFromSource.md. Part of DartBox, licensed under the Apache License 2.0.

set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCH="$(uname -m)"
DEPS="download"
TOOLS=0
DEPS_ONLY=0
OUTPUT="$ROOT/build"
INSTALL=0
TEAM_ID=""
IDENTITY=""
REQUIRED_XCODE=27
BREW_PACKAGES="bison pkg-config gettext glib-utils libgpg-error nasm make meson cmake llvm spirv-llvm-translator spirv-tools libxcb libxrandr"
PYTHON_PACKAGES="six pyparsing pyyaml setuptools distlib mako"

bold () { printf '\033[1m%s\033[0m\n' "$*"; }
fail () { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }
usage () { sed -n '3,24p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

while [ $# -gt 0 ]; do
    case "$1" in
    -a|--arch) ARCH="$2"; shift ;;
    -d|--deps) DEPS="$2"; shift ;;
    --tools) TOOLS=1 ;;
    --deps-only) DEPS_ONLY=1 ;;
    -o|--output) OUTPUT="$2"; shift ;;
    -i|--install) INSTALL=1 ;;
    -t|--team) TEAM_ID="$2"; shift ;;
    -s|--identity) IDENTITY="$2"; shift ;;
    -h|--help) usage 0 ;;
    *) echo "unknown option: $1" >&2; usage 1 ;;
    esac
    shift
done

case "$ARCH" in
arm64|x86_64) ;;
*) fail "--arch must be arm64 or x86_64, not $ARCH" ;;
esac
case "$DEPS" in
download|build|auto) ;;
*) fail "--deps must be download, build or auto, not $DEPS" ;;
esac
case "$OUTPUT" in
/*) ;;
*) OUTPUT="$PWD/$OUTPUT" ;;
esac

# --- 1. Check the toolchain ---------------------------------------------------

bold "==> Checking the toolchain"
[ "$(uname -s)" = "Darwin" ] || fail "DartBox builds on macOS only."
if ! XCODE_VERSION="$(xcodebuild -version 2>/dev/null | head -1)"; then
    fail "Xcode is not selected. Install Xcode $REQUIRED_XCODE or newer from the App Store, then run: sudo xcode-select -s /Applications/Xcode.app"
fi
XCODE_MAJOR="$(echo "$XCODE_VERSION" | awk '{ print $2 }' | cut -d . -f 1)"
if [ "${XCODE_MAJOR:-0}" -lt "$REQUIRED_XCODE" ]; then
    fail "$XCODE_VERSION is too old: DartBox needs Xcode $REQUIRED_XCODE or newer (it uses the macOS 27 SDK)."
fi
echo "$XCODE_VERSION, macOS $(sw_vers -productVersion), $ARCH"
if ! xcodebuild -license check >/dev/null 2>&1; then
    fail "Accept the Xcode license first: sudo xcodebuild -license accept"
fi

# --- 2. Dependencies (QEMU and the libraries it needs) -------------------------

SYSROOT="$ROOT/sysroot-macOS-$ARCH"

# The GitHub repository that publishes prebuilt dependencies: this clone's origin, or DartBox's
deps_repository () {
    if [ -n "$DARTBOX_DEPS_REPOSITORY" ]; then
        echo "$DARTBOX_DEPS_REPOSITORY"
        return
    fi
    local url
    url="$(git -C "$ROOT" config --get remote.origin.url 2>/dev/null || true)"
    case "$url" in
    *github.com[:/]*)
        url="${url#*github.com[:/]}"
        echo "${url%.git}"
        ;;
    *)
        echo "dartbrowser/dartbox"
        ;;
    esac
}

download_dependencies () {
    local key repository name url scratch
    key="$("$ROOT/scripts/dependencies_key.sh")"
    repository="$(deps_repository)"
    name="sysroot-macOS-$ARCH.tgz"
    url="https://github.com/$repository/releases/download/deps-$key/$name"
    scratch="$(mktemp -d -t dartbox-deps)"
    echo "Downloading $url"
    if ! curl -fL --retry 3 -o "$scratch/$name" "$url"; then
        rm -rf "$scratch"
        echo "No prebuilt dependencies are published for this source tree (deps-$key)." >&2
        return 1
    fi
    curl -fL --retry 3 -o "$scratch/$name.sha256" "$url.sha256" || { rm -rf "$scratch"; fail "The checksum of $name is missing."; }
    (cd "$scratch" && shasum -a 256 -c "$name.sha256") || { rm -rf "$scratch"; fail "The checksum of $name does not match."; }
    if command -v gh >/dev/null 2>&1 && gh attestation verify --help >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
        # the archive was built from public sources by GitHub Actions, which attests where it comes from
        gh attestation verify "$scratch/$name" --repo "$repository" || { rm -rf "$scratch"; fail "The build attestation of $name does not verify."; }
    else
        echo "Install and log in to the GitHub CLI (gh) to also verify where the download was built."
    fi
    tar -xzf "$scratch/$name" -C "$ROOT"
    rm -rf "$scratch"
    [ -d "$SYSROOT" ] || fail "The download did not contain $(basename "$SYSROOT")."
}

build_dependencies () {
    command -v brew >/dev/null 2>&1 || fail "Building the dependencies needs Homebrew: https://brew.sh"
    if [ "$TOOLS" -eq 1 ]; then
        bold "==> Installing build tools"
        # shellcheck disable=SC2086
        brew install $BREW_PACKAGES
        # older versions of pip do not know --break-system-packages
        # shellcheck disable=SC2086
        python3 -m pip install --user --break-system-packages $PYTHON_PACKAGES || python3 -m pip install --user $PYTHON_PACKAGES
    fi
    local missing="" package
    for package in $BREW_PACKAGES; do
        brew --prefix --installed "$package" >/dev/null 2>&1 || missing="$missing $package"
    done
    if [ -n "$missing" ]; then
        fail "Missing Homebrew packages:$missing. Run with --tools, or: brew install$missing"
    fi
    for package in libusb gawk; do
        if brew --prefix --installed "$package" >/dev/null 2>&1; then
            echo "warning: Homebrew's $package is known to break the dependency build. If it fails, build in a clean macOS user account or virtual machine." >&2
        fi
    done
    export PATH="$(brew --prefix bison)/bin:$(brew --prefix gettext)/bin:$PATH"
    bold "==> Building the dependencies from source (this takes a while)"
    (cd "$ROOT" && ./scripts/build_dependencies.sh -p macos -a "$ARCH")
}

bold "==> Dependencies"
if [ -d "$SYSROOT" ]; then
    echo "Using $(basename "$SYSROOT"). Delete it to get the dependencies again."
elif [ "$DEPS" = "build" ]; then
    build_dependencies
elif ! download_dependencies; then
    if [ "$DEPS" = "auto" ]; then
        build_dependencies
    else
        fail "Run again with --deps build to build the dependencies from source, or with --deps auto."
    fi
fi
if [ "$DEPS_ONLY" -eq 1 ]; then
    bold "==> Done"
    echo "Dependencies: $SYSROOT"
    exit 0
fi

# --- 3. Build the app ----------------------------------------------------------

bold "==> Building DartBox"
ARCHIVE="$OUTPUT/DartBox"
mkdir -p "$OUTPUT"
rm -rf "$ARCHIVE.xcarchive"
if [ -n "$TEAM_ID" ]; then
    (cd "$ROOT" && ./scripts/build_utm.sh -t "$TEAM_ID" -k macosx -s macOS -a "$ARCH" -o "$ARCHIVE")
else
    (cd "$ROOT" && ./scripts/build_utm.sh -k macosx -s macOS -a "$ARCH" -o "$ARCHIVE")
fi

# --- 4. Sign it for this Mac -------------------------------------------------------

bold "==> Signing"
if [ -n "$TEAM_ID" ]; then
    "$ROOT/scripts/sign_mac.sh" "$ARCHIVE.xcarchive" "$OUTPUT" "$TEAM_ID" "${IDENTITY:-Apple Development}"
else
    "$ROOT/scripts/sign_mac.sh" "$ARCHIVE.xcarchive" "$OUTPUT"
fi
APP="$OUTPUT/DartBox.app"

# --- 5. Install --------------------------------------------------------------------

if [ "$INSTALL" -eq 1 ]; then
    bold "==> Installing to /Applications"
    if pgrep -xq DartBox; then
        fail "Quit DartBox before installing the new build."
    fi
    rm -rf /Applications/DartBox.app
    cp -R "$APP" /Applications/DartBox.app
    APP="/Applications/DartBox.app"
fi

bold "==> Done"
echo "DartBox: $APP"
echo "Command line tool: $APP/Contents/MacOS/dartctl"
echo "To put dartctl on your PATH: sudo ln -sf \"$APP/Contents/MacOS/dartctl\" /usr/local/bin/dartctl"
