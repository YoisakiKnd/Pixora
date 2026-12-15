#!/usr/bin/env bash
set -euo pipefail

FLUTTER_BIN="${FLUTTER_BIN:-flutter}"
OUTPUT_DIR="${OUTPUT_DIR:-dist}"
ASSET_NAME="pixora-ios-arm64-unsigned.ipa"

"$FLUTTER_BIN" pub get
"$FLUTTER_BIN" build ios --release --no-codesign

mkdir -p "$OUTPUT_DIR"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

mkdir -p "$WORK_DIR/Payload"
cp -R build/ios/iphoneos/Runner.app "$WORK_DIR/Payload/Runner.app"
(
  cd "$WORK_DIR"
  zip -qry "$OLDPWD/$OUTPUT_DIR/$ASSET_NAME" Payload
)
(
  cd "$OUTPUT_DIR"
  shasum -a 256 "$ASSET_NAME" > "$ASSET_NAME.sha256"
)
printf 'Created %s/%s\n' "$OUTPUT_DIR" "$ASSET_NAME"
