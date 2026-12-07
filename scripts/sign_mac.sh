#!/bin/sh
#
# Sign DartBox.app from an archive made by build_utm.sh, so that it runs on this Mac.
#
# Modified by Dart Browser for DartBox from UTM's package_mac.sh. DartBox is published
# as source code and built on the Mac that runs it, so this signs the app instead of
# packaging a DMG. DartBox does not use Apple's restricted virtualization entitlements
# (USB passthrough, bridged networking), so every feature works with an ad-hoc
# signature and no Apple Developer account is needed.
#
# Usage:
#   sign_mac.sh DartBox.xcarchive OUTPUT_DIR
#       Ad-hoc signature: the app runs on the Mac that built it.
#   sign_mac.sh DartBox.xcarchive OUTPUT_DIR TEAM_ID ["SIGNING IDENTITY"]
#       Sign with your own certificate. The identity defaults to "Apple Development".
#
# The signed app is written to OUTPUT_DIR/DartBox.app, replacing any previous one.

set -e

command -v realpath >/dev/null 2>&1 || realpath() {
    [[ $1 = /* ]] && echo "$1" || echo "$PWD/${1#./}"
}
BASEDIR="$(dirname "$(realpath $0)")"

if [ $# -lt 2 ]; then
	echo "usage: $0 DartBox.xcarchive OUTPUT_DIR [TEAM_ID [SIGNING_IDENTITY]]"
	exit 1
fi

INPUT=$1
OUTPUT=$2
TEAM_ID=$3
SIGNING_IDENTITY=${4:-Apple Development}
PRODUCT_NAME="DartBox"
CLI_NAME="dartctl"
PRODUCT_BUNDLE_PREFIX="com.dartbrowser.dartbox"
SOURCE_APP="$INPUT/Products/Applications/$PRODUCT_NAME.app"
WORK="$(mktemp -d -t dartbox-sign)"
APP="$WORK/$PRODUCT_NAME.app"
UTM_ENTITLEMENTS="$WORK/app.entitlements"
LAUNCHER_ENTITLEMENTS="$WORK/launcher.entitlements"
RENDERER_ENTITLEMENTS="$WORK/renderer.entitlements"
HELPER_ENTITLEMENTS="$WORK/helper.entitlements"
CLI_ENTITLEMENTS="$WORK/cli.entitlements"
trap 'rm -rf "$WORK"' EXIT

if [ ! -d "$SOURCE_APP" ]; then
	echo "$SOURCE_APP not found: pass the .xcarchive made by build_utm.sh" >&2
	exit 1
fi

if [ -z "$TEAM_ID" ]; then
	IDENTITY="-"
	TIMESTAMP="--timestamp=none"
	cp "$BASEDIR/../Platform/macOS/macOS-unsigned.entitlements" "$UTM_ENTITLEMENTS"
	cp "$BASEDIR/../QEMULauncher/QEMULauncher-unsigned.entitlements" "$LAUNCHER_ENTITLEMENTS"
	cp "$BASEDIR/../QEMURenderServer/QEMURenderServer-unsigned.entitlements" "$RENDERER_ENTITLEMENTS"
	cp "$BASEDIR/../QEMUHelper/QEMUHelper-unsigned.entitlements" "$HELPER_ENTITLEMENTS"
	cp "$BASEDIR/../utmctl/utmctl-unsigned.entitlements" "$CLI_ENTITLEMENTS"

	# the app group comes from build settings that Xcode expands only when it signs; codesign takes the
	# file as is, so use the group the app was built with, which is marked invalid without a team prefix
	APP_GROUP=$(/usr/libexec/PlistBuddy -c "Print :AppGroupIdentifier" "$SOURCE_APP/Contents/Info.plist")
	APP_GROUP="${APP_GROUP#invalid.}"
	/usr/libexec/PlistBuddy -c "Set :com.apple.security.application-groups:0 ${APP_GROUP}" "$UTM_ENTITLEMENTS"
	/usr/libexec/PlistBuddy -c "Set :com.apple.security.application-groups:0 ${APP_GROUP}" "$HELPER_ENTITLEMENTS"
else
	IDENTITY="$SIGNING_IDENTITY"
	TIMESTAMP="--timestamp"
	cp "$BASEDIR/../Platform/macOS/macOS.entitlements" "$UTM_ENTITLEMENTS"
	cp "$BASEDIR/../QEMULauncher/QEMULauncher.entitlements" "$LAUNCHER_ENTITLEMENTS"
	cp "$BASEDIR/../QEMURenderServer/QEMURenderServer.entitlements" "$RENDERER_ENTITLEMENTS"
	cp "$BASEDIR/../QEMUHelper/QEMUHelper.entitlements" "$HELPER_ENTITLEMENTS"
	cp "$BASEDIR/../utmctl/utmctl.entitlements" "$CLI_ENTITLEMENTS"

	APP_GROUP="${TEAM_ID}.${PRODUCT_BUNDLE_PREFIX}.${PRODUCT_NAME}"
	/usr/libexec/PlistBuddy -c "Set :com.apple.security.application-groups:0 ${APP_GROUP}" "$UTM_ENTITLEMENTS"
	/usr/libexec/PlistBuddy -c "Set :com.apple.security.application-groups:0 ${APP_GROUP}" "$HELPER_ENTITLEMENTS"
	/usr/libexec/PlistBuddy -c "Set :com.apple.security.application-groups:0 ${APP_GROUP}" "$CLI_ENTITLEMENTS"
fi

# the scripting target is a dictionary KEY, which Xcode expands only when it signs; codesign takes the file
# as is, so dartctl would otherwise be allowed to script an app called "$(PRODUCT_BUNDLE_PREFIX:default=...)"
sed -i '' "s/\$(PRODUCT_BUNDLE_PREFIX:default=com.dartbrowser.dartbox)/${PRODUCT_BUNDLE_PREFIX}/g" "$CLI_ENTITLEMENTS"

cp -a "$SOURCE_APP" "$APP"

# sign from the inside out: frameworks, the helpers nested in the XPC service, the XPC service, the CLI and the app
find "$APP" -type d -path '*/Frameworks/*.framework' -exec codesign --force --sign "$IDENTITY" $TIMESTAMP \{\} \;
HELPER="$APP/Contents/XPCServices/QEMUHelper.xpc"
codesign --force --sign "$IDENTITY" --entitlements "$LAUNCHER_ENTITLEMENTS" $TIMESTAMP --options runtime "$HELPER/Contents/MacOS/QEMULauncher.app"
codesign --force --sign "$IDENTITY" --entitlements "$RENDERER_ENTITLEMENTS" $TIMESTAMP --options runtime "$HELPER/Contents/MacOS/QEMURenderServer.app"
codesign --force --sign "$IDENTITY" --entitlements "$HELPER_ENTITLEMENTS" $TIMESTAMP --options runtime "$HELPER"
codesign --force --sign "$IDENTITY" --entitlements "$CLI_ENTITLEMENTS" $TIMESTAMP --options runtime "$APP/Contents/MacOS/$CLI_NAME"
codesign --force --sign "$IDENTITY" --entitlements "$UTM_ENTITLEMENTS" $TIMESTAMP --options runtime "$APP"
codesign --verify --deep --strict "$APP"

mkdir -p "$OUTPUT"
rm -rf "$OUTPUT/$PRODUCT_NAME.app"
mv "$APP" "$OUTPUT/$PRODUCT_NAME.app"
echo "Signed $OUTPUT/$PRODUCT_NAME.app"
