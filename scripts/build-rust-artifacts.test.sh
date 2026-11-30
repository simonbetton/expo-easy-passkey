#!/usr/bin/env bash
# Seam: scripts/build-rust-artifacts.sh and its smoke-test manifests.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/scripts/build-rust-artifacts.sh"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

pass() {
  echo "PASS: $*"
}

[[ -x "$SCRIPT" ]] || fail "expected executable build script at $SCRIPT"

help_output="$("$SCRIPT" --help 2>&1)" && fail "help should exit non-zero via usage()"
printf '%s\n' "$help_output" | grep -q -- "--artifacts-root" ||
  fail "help should document --artifacts-root"
pass "help documents platform selection and --artifacts-root"

if "$SCRIPT" windows >/dev/null 2>&1; then
  fail "unsupported platform should fail"
fi
pass "unsupported platform fails before building"

if "$SCRIPT" android --nope >/dev/null 2>&1; then
  fail "unknown flag should fail before building"
fi
pass "unknown flags fail before building"

if "$SCRIPT" --artifacts-root >/dev/null 2>&1; then
  fail "missing --artifacts-root value should fail"
fi
pass "missing --artifacts-root value fails before building"

FIXTURE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/build-rust-artifacts.XXXXXX")"
trap 'rm -rf "$FIXTURE_ROOT"' EXIT
mkdir "$FIXTURE_ROOT/bin"

# Stub the native toolchain while running the real build and metadata scripts.
cat >"$FIXTURE_ROOT/bin/build-tool" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
case "${0##*/}:$1" in
  cargo:-V)
    echo "cargo fixture"
    ;;
  cargo:ndk)
    shift
    if [[ "$1" == --version ]]; then
      echo "cargo-ndk fixture"
      exit 0
    fi
    while [[ "$1" != --output-dir ]]; do shift; done
    for abi in arm64-v8a armeabi-v7a x86 x86_64; do
      mkdir -p "$2/$abi"
      printf '%s\n' "$abi" >"$2/$abi/libexpo_easy_passkey_ffi.so"
    done
    ;;
  cargo:build)
    while [[ "$1" != --target ]]; do shift; done
    mkdir -p "$CARGO_TARGET_DIR/$2/release"
    printf '%s\n' "$2" >"$CARGO_TARGET_DIR/$2/release/libexpo_easy_passkey_ffi.a"
    ;;
  rustup:target)
    [[ "$2" == add ]]
    ;;
  rustc:-V)
    echo "rustc fixture"
    ;;
  rustc:-vV)
    echo "host: fixture"
    ;;
  lipo:-create)
    [[ "$4" == -output ]]
    cat "$2" "$3" >"$5"
    ;;
  xcodebuild:-create-xcframework)
    [[ "${10}" == -output ]]
    mkdir -p "${11}/ios-arm64" "${11}/ios-arm64_x86_64-simulator"
    cp "$3" "${11}/ios-arm64/"
    cp "$7" "${11}/ios-arm64_x86_64-simulator/"
    ;;
  *)
    echo "Unexpected native tool fixture call: $0 $*" >&2
    exit 1
    ;;
esac
STUB
chmod +x "$FIXTURE_ROOT/bin/build-tool"
for tool in cargo rustup rustc lipo xcodebuild; do
  ln -s build-tool "$FIXTURE_ROOT/bin/$tool"
done

export PATH="$FIXTURE_ROOT/bin:$PATH"
export CARGO_TARGET_DIR="$FIXTURE_ROOT/target"
export RUST_ARTIFACT_SOURCE_COMMIT="deadbeefcafebabe0123456789abcdef01234567"
unset RUST_ARTIFACT_METADATA_DIR

verify_metadata() {
  local metadata="$1/.rust-artifacts/$2-native-artifacts.json"
  [[ -f "$metadata" ]] || fail "missing build manifest $metadata"
  python3 "$ROOT_DIR/scripts/lib/verify-native-artifact-metadata.py" \
    "$1" "$metadata" "$3" "$RUST_ARTIFACT_SOURCE_COMMIT"
}

all_root="$FIXTURE_ROOT/all"
"$SCRIPT" --artifacts-root "$all_root"
for platform in android apple; do
  verify_metadata "$all_root" "$platform" "$platform"
  verify_metadata "$all_root" all "$platform"
done

python3 - "$all_root/.rust-artifacts" <<'PYTHON'
import json
import sys
from pathlib import Path

meta_dir = Path(sys.argv[1])
android_paths = {
    f"android-{abi}": f"android/src/main/jniLibs/{abi}/libexpo_easy_passkey_ffi.so"
    for abi in ("arm64-v8a", "armeabi-v7a", "x86", "x86_64")
}
apple_paths = {
    f"apple-{slice_id}": f"ios/rust/ExpoEasyPasskeyFfi.xcframework/{slice_id}/libexpo_easy_passkey_ffi.a"
    for slice_id in ("ios-arm64", "ios-arm64_x86_64-simulator")
}

for platform, expected in (
    ("android", android_paths),
    ("apple", apple_paths),
    ("all", {**android_paths, **apple_paths}),
):
    meta = json.loads((meta_dir / f"{platform}-native-artifacts.json").read_text())
    assert meta["platform"] == platform, meta
    targets = meta["targets"]
    assert len(targets) == len(expected), targets
    assert {target["id"]: target["path"] for target in targets} == expected, targets
PYTHON
pass "default build manifests match target IDs, paths, and checksums"

for platform in android apple; do
  platform_root="$FIXTURE_ROOT/$platform"
  "$SCRIPT" "$platform" --artifacts-root "$platform_root"
  verify_metadata "$platform_root" "$platform" "$platform"
  manifests=("$platform_root/.rust-artifacts/"*-native-artifacts.json)
  [[ "${#manifests[@]}" -eq 1 ]] || fail "$platform build should emit one manifest"
  cmp "$all_root/.rust-artifacts/$platform-native-artifacts.json" "${manifests[0]}" ||
    fail "$platform build should emit the same platform manifest as the default build"
done
pass "single-platform builds emit only the selected platform manifest"

echo "All build-rust-artifacts seam tests passed."
