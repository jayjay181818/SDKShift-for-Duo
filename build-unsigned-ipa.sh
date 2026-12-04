#!/bin/bash
# Build an UNSIGNED SDKShift.ipa for later (enterprise) re-signing.
# Run on macOS with Xcode 27.2 installed. Usage: ./build-unsigned-ipa.sh
set -euo pipefail
cd "$(dirname "$0")"

PROJECT="SDKShift.xcodeproj"
SCHEME="SDKShift"
CONFIG="Release"
mkdir -p build
BUILD_DIR="$(mktemp -d "$PWD/build/unsigned-XXXXXX")"
DERIVED="$BUILD_DIR/DerivedData"

echo "==> Xcode: $(xcodebuild -version | tr '\n' ' ')"
exec > >(tee "$BUILD_DIR/build.log") 2>&1

echo "==> Compiling (code signing disabled)..."
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration "$CONFIG" \
  -sdk iphoneos \
  -derivedDataPath "$DERIVED" \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEBUG_INFORMATION_FORMAT=dwarf \
  GCC_GENERATE_DEBUGGING_SYMBOLS=NO \
  build

APP_PATH="$DERIVED/Build/Products/$CONFIG-iphoneos/$SCHEME.app"
if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: build product not found at $APP_PATH" >&2
  exit 1
fi

echo "==> Packaging unsigned IPA..."
rm -rf "$BUILD_DIR/Payload"
mkdir -p "$BUILD_DIR/Payload"
cp -R "$APP_PATH" "$BUILD_DIR/Payload/"
cp -R LICENSES "$BUILD_DIR/LICENSES"
cp docs/LICENSING.md "$BUILD_DIR/LICENSING.md"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Info.plist")
cat > "$BUILD_DIR/SOURCE.txt" <<EOF
SDKShift for Duo $VERSION — unsigned binary, built from the corresponding release source.
Source: https://github.com/jayjay181818/SDKShift-for-Duo/tree/v$VERSION
Source archive: https://github.com/jayjay181818/SDKShift-for-Duo/archive/refs/tags/v$VERSION.tar.gz
Build instructions: docs/wiki/Building-and-signing.md in that source tree.
See LICENSING.md and LICENSES for upstream provenance and GPL notices.
EOF
( cd "$BUILD_DIR" && /usr/bin/zip -qr "$SCHEME-unsigned.ipa" Payload LICENSES LICENSING.md SOURCE.txt )

echo "==> Done: $BUILD_DIR/$SCHEME-unsigned.ipa"
ls -lh "$BUILD_DIR/$SCHEME-unsigned.ipa"
