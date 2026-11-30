#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

SWIFT_DIR="packages/module/ios/generated"
KOTLIN_DIR="packages/module/android/src/main/java/expo/modules/easypasskey/generated"

PASSKEY_BINDGEN_OUTPUT_ROOT="$TMP_DIR" bash "$ROOT_DIR/scripts/generate-bindings.sh"

status=0
diff -ru "$ROOT_DIR/$SWIFT_DIR" "$TMP_DIR/$SWIFT_DIR" || status=1
diff -ru "$ROOT_DIR/$KOTLIN_DIR" "$TMP_DIR/$KOTLIN_DIR" || status=1
exit "$status"
