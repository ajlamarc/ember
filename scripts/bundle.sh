#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="release"
UNIVERSAL=false
CREATE_DMG=false

for arg in "$@"; do
    case "$arg" in
        debug|release)
            CONFIG="$arg"
            ;;
        --universal)
            UNIVERSAL=true
            ;;
        --dmg)
            CREATE_DMG=true
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            echo "Usage: $0 [debug|release] [--universal] [--dmg]" >&2
            exit 1
            ;;
    esac
done

APP_DIR="$ROOT_DIR/Ember.app"
ARCH_FLAGS=""
ARCH_LABEL=""
if [ "$UNIVERSAL" = true ]; then
    ARCH_FLAGS="--arch arm64 --arch x86_64"
    ARCH_LABEL=", universal"
fi

echo "Building Ember (${CONFIG}${ARCH_LABEL})..."
cd "$ROOT_DIR"
# shellcheck disable=SC2086
swift build -c "$CONFIG" $ARCH_FLAGS ${SWIFT_BUILD_FLAGS:-}

# shellcheck disable=SC2086
BIN_PATH="$(swift build -c "$CONFIG" $ARCH_FLAGS ${SWIFT_BUILD_FLAGS:-} --show-bin-path)/Ember"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/Ember"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION#v}" "$APP_DIR/Contents/Info.plist"
fi

# Ad-hoc sign so macOS allows local launch and Location Services prompts cleanly.
codesign --force --deep --sign - "$APP_DIR"

echo "Built $APP_DIR"

if [ "$CREATE_DMG" = true ]; then
    DMG_PATH="$ROOT_DIR/Ember.dmg"
    STAGE_DIR="$(mktemp -d)"
    trap 'rm -rf "$STAGE_DIR"' EXIT

    cp -R "$APP_DIR" "$STAGE_DIR/Ember.app"
    ln -s /Applications "$STAGE_DIR/Applications"

    rm -f "$DMG_PATH"
    hdiutil create \
        -volname "Ember" \
        -srcfolder "$STAGE_DIR" \
        -ov \
        -format UDZO \
        "$DMG_PATH"

    echo "Built $DMG_PATH"
fi
