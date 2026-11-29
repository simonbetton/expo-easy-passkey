#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURE_ROOT="$(mktemp -d)"
trap 'rm -rf "$FIXTURE_ROOT"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

WORKTREE="$FIXTURE_ROOT/working tree"
export TMPDIR="$FIXTURE_ROOT/tmp"
mkdir -p "$WORKTREE/scripts" "$FIXTURE_ROOT/bin" "$TMPDIR"
cp "$ROOT_DIR/scripts/"{check,generate}-bindings.sh "$WORKTREE/scripts/"

cat >"$FIXTURE_ROOT/bin/cargo" <<'CARGO'
#!/usr/bin/env bash
set -euo pipefail

if [[ "$1" == build ]]; then
  exit 0
fi
[[ "$1" == run ]]
while (( $# > 0 )); do
  case "$1" in
    --language) language="$2"; shift ;;
    --out-dir) out_dir="$2"; shift ;;
  esac
  shift
done

case "$language" in
  swift)
    printf 'generated Swift\n' >"$out_dir/Bindings.swift"
    ;;
  kotlin)
    mkdir -p "$out_dir/uniffi/passkey"
    printf 'generated Kotlin\n' >"$out_dir/uniffi/passkey/Bindings.kt"
    ;;
  *) exit 1 ;;
esac
CARGO
chmod +x "$FIXTURE_ROOT/bin/cargo"
export PATH="$FIXTURE_ROOT/bin:$PATH"
unset PASSKEY_BINDGEN_OUTPUT_ROOT

SWIFT_BINDINGS="$WORKTREE/packages/module/ios/generated/Bindings.swift"
KOTLIN_BINDINGS="$WORKTREE/packages/module/android/src/main/java/expo/modules/easypasskey/generated/uniffi/passkey/Bindings.kt"

check_fixture() {
  local name="$1"
  local expected_status="$2"
  local log="$FIXTURE_ROOT/$name.log"
  local status=0

  cp -R "$WORKTREE/packages" "$FIXTURE_ROOT/$name"
  bash "$WORKTREE/scripts/check-bindings.sh" >"$log" 2>&1 || status=$?
  if [[ "$status" != "$expected_status" ]]; then
    cat "$log" >&2
    fail "$name check exited $status, expected $expected_status"
  fi
  diff -ru "$FIXTURE_ROOT/$name" "$WORKTREE/packages" || fail "$name check modified its input"
  [[ -z "$(ls -A "$TMPDIR")" ]] || fail "$name check left temporary output"
}

bash "$WORKTREE/scripts/generate-bindings.sh"
[[ -f "$SWIFT_BINDINGS" && -f "$KOTLIN_BINDINGS" ]] || fail "default generator destinations changed"
touch -t 200001010000 "$SWIFT_BINDINGS" "$KOTLIN_BINDINGS" "$FIXTURE_ROOT/timestamp"
check_fixture matching 0
[[ -z "$(find "$WORKTREE/packages" -type f -newer "$FIXTURE_ROOT/timestamp" -print)" ]] ||
  fail "matching check rewrote an existing binding"
echo "PASS: matching outputs pass without being rewritten"

stale_swift="$(dirname "$SWIFT_BINDINGS")/Obsolete.swift"
printf 'obsolete Swift\n' >"$stale_swift"
check_fixture stale 1
grep -Fq "Obsolete.swift" "$FIXTURE_ROOT/stale.log" || fail "stale check did not report the obsolete file"
rm "$stale_swift"
echo "PASS: stale outputs fail without changing input bytes"

printf 'edited Kotlin\n' >"$KOTLIN_BINDINGS"
check_fixture modified 1
grep -Fq "Bindings.kt" "$FIXTURE_ROOT/modified.log" || fail "modified check did not report the edited file"
echo "PASS: modified outputs fail without changing input bytes"
