#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

echo "[1/4] Preparing Lua 5.4 C sources for iOS..."
bash "$ROOT_DIR/scripts/setup_lua_ios.sh"

echo "[2/4] Generating Xcode project via XcodeGen..."
if ! command -v xcodegen >/dev/null 2>&1; then
    echo "ERROR: xcodegen is not installed. Run: brew install xcodegen" >&2
    exit 1
fi
xcodegen generate --spec "$ROOT_DIR/project.yml"

echo "[3/4] Compiling Release iPhoneOS app (unsigned, no Apple Developer team)..."
BUILD_DIR="$ROOT_DIR/build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

xcodebuild -resolvePackageDependencies \
    -project "$ROOT_DIR/PocketVR.xcodeproj" \
    -scheme "PocketVR" \
    -derivedDataPath "$BUILD_DIR/DerivedData"

xcodebuild \
    -project "$ROOT_DIR/PocketVR.xcodeproj" \
    -scheme "PocketVR" \
    -configuration Release \
    -sdk iphoneos \
    -arch arm64 \
    -derivedDataPath "$BUILD_DIR/DerivedData" \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=NO \
    DEVELOPMENT_TEAM="" \
    ONLY_ACTIVE_ARCH=NO \
    clean build

APP_PATH="$(find "$BUILD_DIR/DerivedData/Build/Products/Release-iphoneos" -maxdepth 2 -name "PocketVR.app" | head -n 1)"
if [ -z "$APP_PATH" ] || [ ! -d "$APP_PATH" ]; then
    echo "ERROR: Built PocketVR.app not found!" >&2
    exit 1
fi

echo "[4/4] Packaging unsigned .ipa for Sideloadly / AltStore / Scarlet / TrollStore..."
STAGE_DIR="$BUILD_DIR/ipa_stage"
mkdir -p "$STAGE_DIR/Payload"
cp -R "$APP_PATH" "$STAGE_DIR/Payload/PocketVR.app"
rm -rf "$STAGE_DIR/Payload/PocketVR.app/_CodeSignature"

IPA_OUT="$BUILD_DIR/PocketVR_OS_unsigned.ipa"
rm -f "$IPA_OUT"
(cd "$STAGE_DIR" && zip -qry "$IPA_OUT" Payload)

echo "SUCCESS: Unsigned IPA ready at $IPA_OUT ($(wc -c < "$IPA_OUT") bytes)"
