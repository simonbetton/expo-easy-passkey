#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PACK_DIR="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/verified-package.XXXXXX")"
trap 'rm -rf "$PACK_DIR"' EXIT

pnpm exec changeset pack --out-dir "$PACK_DIR"

# Changesets reuses this plan when publishing. Allow only the module's expected
# archive while preserving the plan's dist-tags and any Git tag-only entries.
TARBALL="$(python3 - "$PACK_DIR" <<'PY'
import json
import sys
from pathlib import Path

pack_dir = Path(sys.argv[1])
package = json.loads(Path("packages/module/package.json").read_text(encoding="utf-8"))
plan = json.loads((pack_dir / "publish-plan.json").read_text(encoding="utf-8"))
if plan["version"] != 1:
    raise SystemExit("Unsupported Changesets pack plan version")
if package["name"] != "expo-easy-passkey":
    raise SystemExit("Unexpected name for the release package")

expected_path = f"packages/expo-easy-passkey-{package['version']}.tgz"
tarball = None
for group in plan["plan"]:
    for release in group:
        if release["kind"] == "tag-only":
            continue
        if (
            release["kind"] != "publish"
            or release["name"] != package["name"]
            or release["version"] != package["version"]
            or release["tarball"]["path"] != expected_path
            or tarball is not None
        ):
            raise SystemExit(f"Unexpected publish entry in Changesets pack plan: {release}")

        tarball = pack_dir / expected_path
        if not tarball.is_file() or tarball.is_symlink():
            raise SystemExit(f"Missing packed release archive: {tarball}")

if tarball is not None:
    print(tarball)
PY
)"

if [[ -n "$TARBALL" ]]; then
  bash scripts/prepare-trusted-native-artifacts.sh \
    --verify-tarball "$TARBALL" \
    --evidence-output "${TRUSTED_RELEASE_EVIDENCE:?Set to the trusted release-evidence.json path}"
fi

# Changesets also handles empty plans and reports Git tags through the action's
# CHANGESETS_OUTPUT environment variable.
pnpm exec changeset publish --from-pack-dir "$PACK_DIR"
