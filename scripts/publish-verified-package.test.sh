#!/usr/bin/env bash
# Run the pinned Changesets CLI and pnpm pack against a disposable workspace.
# The pnpm shim supplies registry metadata and captures publication locally.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/publish-verified-package.XXXXXX")"
trap 'rm -rf "$FIXTURE_ROOT"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

repository_git_variables="$(git rev-parse --local-env-vars)"
without_repository_git_environment() (
  local variable
  while IFS= read -r variable; do
    unset "$variable" || exit 1
  done <<<"$repository_git_variables"
  "$@"
)

git_in_repo() {
  local repo="$1"
  shift
  without_repository_git_environment git -C "$repo" "$@"
}

# Simulate the Git context a hook passes to its child processes.
caller_repo="$FIXTURE_ROOT/caller"
mkdir "$caller_repo"
git_in_repo "$caller_repo" init -q
printf 'committed caller file\n' >"$caller_repo/sentinel"
git_in_repo "$caller_repo" add sentinel
git_in_repo "$caller_repo" -c user.name=Caller -c user.email=caller@example.invalid \
  commit -qm "Initialize caller fixture"
git_in_repo "$caller_repo" tag caller-tag
printf 'staged caller change\n' >"$caller_repo/sentinel"
git_in_repo "$caller_repo" add sentinel
caller_head="$(git_in_repo "$caller_repo" rev-parse HEAD)"
caller_tags="$(git_in_repo "$caller_repo" for-each-ref --format='%(refname) %(objectname)' refs/tags)"
cp "$caller_repo/.git/index" "$FIXTURE_ROOT/caller-index"
cp "$caller_repo/.git/config" "$FIXTURE_ROOT/caller-config"
export GIT_DIR="$caller_repo/.git"
export GIT_WORK_TREE="$caller_repo"
export GIT_INDEX_FILE="$caller_repo/.git/index"

fixture_repo="$FIXTURE_ROOT/repo"
package_dir="$fixture_repo/packages/module"
mkdir -p "$FIXTURE_ROOT/bin" "$fixture_repo/.changeset" "$fixture_repo/scripts" \
  "$package_dir/.rust-artifacts" "$package_dir/android"
cp "$ROOT_DIR/scripts/publish-verified-package.sh" \
  "$ROOT_DIR/scripts/prepare-trusted-native-artifacts.sh" "$fixture_repo/scripts/"
cp "$ROOT_DIR/.changeset/config.json" "$fixture_repo/.changeset/config.json"

node -e '
  const { packageManager } = require(process.argv[1]);
  console.log(JSON.stringify({ name: "fixture", version: "0.0.0", private: true, packageManager }));
' "$ROOT_DIR/package.json" >"$fixture_repo/package.json"
printf '%s\n' 'packages:' '  - packages/*' >"$fixture_repo/pnpm-workspace.yaml"
printf '%s\n' '{"mode":"pre","tag":"alpha","initialVersions":{},"changesets":[]}' \
  >"$fixture_repo/.changeset/pre.json"
cat >"$package_dir/package.json" <<'JSON'
{
  "name": "expo-easy-passkey",
  "version": "0.1.0-alpha.0",
  "files": ["android", ".rust-artifacts/release-evidence.json"]
}
JSON
printf 'trusted Android fixture\n' >"$package_dir/android/test.so"
export TRUSTED_RELEASE_EVIDENCE="$FIXTURE_ROOT/release-evidence.json"
python3 - "$TRUSTED_RELEASE_EVIDENCE" "$package_dir/android/test.so" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

digest = hashlib.sha256(Path(sys.argv[2]).read_bytes()).hexdigest()
evidence = {"platforms": {"android": {"targets": [
    {"id": "fixture", "path": "android/test.so", "sha256": digest},
]}}}
Path(sys.argv[1]).write_text(json.dumps(evidence))
PY
packed_evidence="$package_dir/.rust-artifacts/release-evidence.json"
cp "$TRUSTED_RELEASE_EVIDENCE" "$packed_evidence"

git_in_repo "$fixture_repo" init -q
git_in_repo "$fixture_repo" add .
git_in_repo "$fixture_repo" -c user.name=Fixture -c user.email=fixture@example.invalid \
  commit -qm "Initialize release fixture"
git_in_repo "$fixture_repo" config user.name Fixture
git_in_repo "$fixture_repo" config user.email fixture@example.invalid

export REAL_PNPM="$(command -v pnpm)"
export CHANGESETS_CLI="$ROOT_DIR/node_modules/@changesets/cli/bin.js"
cat >"$FIXTURE_ROOT/bin/pnpm" <<'SHIM'
#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  exec)
    [[ "$2" == changeset ]]
    exec node "$CHANGESETS_CLI" "${@:3}"
    ;;
  --version)
    exec "$REAL_PNPM" "$@"
    ;;
  info)
    [[ "$2" == expo-easy-passkey || "$2" == expo-easy-passkey@0.1.0-alpha.0 ]]
    case "$REGISTRY_STATE" in
      new)
        printf '%s\n' '{"error":{"code":"ERR_PNPM_PACKAGE_NOT_FOUND","message":"Fixture package not found"}}'
        exit 1
        ;;
      existing)
        printf '%s\n' '{"versions":["0.0.1"],"dist-tags":{"latest":"0.0.1"}}'
        ;;
      published)
        printf '%s\n' '{"versions":["0.0.1","0.1.0-alpha.0"],"dist-tags":{"latest":"0.0.1","alpha":"0.1.0-alpha.0"}}'
        ;;
      *)
        exit 1
        ;;
    esac
    ;;
  pack)
    [[ "$2" == --out ]]
    printf '%s\n' "$3" >>"$RUNNER_TEMP/packed.log"
    exec "$REAL_PNPM" "$@"
    ;;
  publish)
    printf '%s\n' "$@" >"$RUNNER_TEMP/publish.log"
    [[ "$2" -ef "$(cat "$RUNNER_TEMP/packed.log")" ]]
    [[ "$*" == *"--access public --tag alpha"* ]]
    ;;
  *)
    echo "Unexpected fixture pnpm command: $*" >&2
    exit 1
    ;;
esac
SHIM
chmod +x "$FIXTURE_ROOT/bin/pnpm"
export PATH="$FIXTURE_ROOT/bin:$PATH"

run_callback() {
  export RUNNER_TEMP="$FIXTURE_ROOT/$1"
  export REGISTRY_STATE="$2"
  export CHANGESETS_OUTPUT="$RUNNER_TEMP/changesets.ndjson"
  mkdir "$RUNNER_TEMP"
  printf 'stale archive\n' >"$RUNNER_TEMP/expo-easy-passkey-0.1.0-alpha.0.tgz"
  without_repository_git_environment bash "$fixture_repo/scripts/publish-verified-package.sh"
}

run_callback first-publication new
[[ -f "$RUNNER_TEMP/publish.log" ]] || fail "expected publication from a fresh archive"
[[ "$(wc -l <"$RUNNER_TEMP/packed.log")" -eq 1 ]] || fail "expected one pack"
grep -Fq '"tag":"expo-easy-passkey@0.1.0-alpha.0"' "$CHANGESETS_OUTPUT" || fail "expected action tag report"
[[ ! -d "$(dirname "$(dirname "$(cat "$RUNNER_TEMP/packed.log")")")" ]] || fail "expected pack directory cleanup"
echo "PASS: first publication uses the verified archive and alpha dist-tag"

printf 'tampered evidence\n' >"$packed_evidence"
if output="$(run_callback verification-failed existing 2>&1)"; then
  fail "verification failure should stop the publish callback"
fi
[[ "$output" == *"Packed release evidence differs from trusted release evidence"* ]] || fail "$output"
[[ ! -f "$FIXTURE_ROOT/verification-failed/publish.log" ]] || fail "unverified archive reached publication"
echo "PASS: existing-package prerelease with tampered evidence blocks publication"
cp "$TRUSTED_RELEASE_EVIDENCE" "$packed_evidence"

run_callback existing-package-alpha existing
[[ -f "$RUNNER_TEMP/publish.log" ]] || fail "expected existing-package alpha publication"
echo "PASS: existing-package prerelease keeps the alpha dist-tag"

rm "$packed_evidence"
unset TRUSTED_RELEASE_EVIDENCE
run_callback already-published published
[[ ! -e "$RUNNER_TEMP/packed.log" && ! -e "$RUNNER_TEMP/publish.log" ]] || fail "already-published version must be a no-op"
[[ -f "$CHANGESETS_OUTPUT" && ! -s "$CHANGESETS_OUTPUT" ]] || fail "expected empty action report"
echo "PASS: already-published version needs neither a new archive nor an upload"

mkdir "$fixture_repo/packages/internal"
printf '%s\n' '{"name":"@fixture/internal","version":"1.0.0","private":true}' \
  >"$fixture_repo/packages/internal/package.json"
python3 - "$fixture_repo/.changeset/config.json" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
config = json.loads(path.read_text())
config["privatePackages"] = {"version": True, "tag": True}
path.write_text(json.dumps(config))
PY
run_callback tag-only published
[[ ! -e "$RUNNER_TEMP/packed.log" && ! -e "$RUNNER_TEMP/publish.log" ]] || fail "tag-only plan must not publish"
grep -Fq '"tag":"@fixture/internal@1.0.0"' "$CHANGESETS_OUTPUT" || fail "expected tag-only action report"
git_in_repo "$fixture_repo" show-ref --verify --quiet refs/tags/@fixture/internal@1.0.0 || fail "expected tag in the release fixture"
echo "PASS: tag-only plan reports Git tags without a new archive"

[[ "$(git_in_repo "$caller_repo" rev-parse HEAD)" == "$caller_head" ]] || fail "release fixture changed caller HEAD"
cmp -s "$caller_repo/.git/index" "$FIXTURE_ROOT/caller-index" || fail "release fixture changed caller index"
cmp -s "$caller_repo/.git/config" "$FIXTURE_ROOT/caller-config" || fail "release fixture changed caller config"
[[ "$(git_in_repo "$caller_repo" for-each-ref --format='%(refname) %(objectname)' refs/tags)" == "$caller_tags" ]] || fail "release fixture changed caller tags"
echo "PASS: inherited hook environment leaves caller Git metadata untouched"

echo "All publish-verified-package seam tests passed."
