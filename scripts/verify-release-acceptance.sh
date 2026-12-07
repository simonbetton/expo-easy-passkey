#!/usr/bin/env bash
# Verify the cross-platform contract acceptance plan remains release-blocking.
#
# Checks that CI and release automation still gate publication on:
# - package-to-relying-party registration/authentication contracts
# - origin trust, ceremony isolation, iOS policy, and web/SSR regressions
# - trusted native artifact build, packaged-target inspection, FFI smoke,
#   and exact-artifact publication checks
# - documented real-device evidence that fixtures cannot prove
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="verify"

usage() {
  cat <<'EOF' >&2
Usage: scripts/verify-release-acceptance.sh [--list] [--root <path>]

Verify that the cross-platform contract acceptance plan is still wired into
CI, release automation, and maintainer documentation.

  --list          Print the acceptance evidence inventory and exit 0
  --root <path>   Verify a repository root other than this checkout
  --help          Show this help and exit non-zero
EOF
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --list)
      MODE="list"
      shift
      ;;
    --root)
      [[ $# -ge 2 ]] || usage
      ROOT_DIR="$(cd "$2" && pwd)"
      shift 2
      ;;
    --help | -h)
      usage
      ;;
    *)
      usage
      ;;
  esac
done

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

require_file() {
  local relative="$1"
  [[ -f "$ROOT_DIR/$relative" ]] || fail "missing required acceptance file: $relative"
}

require_contains() {
  local relative="$1"
  local needle="$2"
  local label="${3:-$needle}"
  grep -Fq -- "$needle" "$ROOT_DIR/$relative" ||
    fail "$relative must include release-blocking gate: $label"
}

require_absent() {
  local relative="$1"
  local needle="$2"
  local label="${3:-$needle}"
  if grep -Fq -- "$needle" "$ROOT_DIR/$relative"; then
    fail "$relative must not include: $label"
  fi
}

print_inventory() {
  cat <<'EOF'
Cross-platform contract acceptance evidence

Automated package-to-relying-party seam
- packages/module/src/contract.acceptance.test.ts
  HTTPS iOS origin and configured Android APK-key-hash origins for
  registration and authentication through the public package API

Regression coverage
- packages/module/src/contract.acceptance.test.ts
  Exact origin trust and iOS pre-presentation policy validation
- apps/example-backend/src/server/config.test.ts
  Trusted fingerprint conversion and malformed origin rejection
- apps/example-backend/src/server/store.test.ts
  Concurrent and replayed ceremony isolation
- apps/example-backend/src/server/passkeys.test.ts
  Ceremony identifiers carried through verification
- packages/module/src/unsupported.runtime.test.ts
  Web/SSR import and unsupported ceremony behavior

Native adapter coverage (CI)
- pnpm smoke:native-artifacts --platform android
- pnpm smoke:native-artifacts --platform apple
- pnpm test:native:android
- pnpm test:native:ios

Trusted release artifact coverage
- .github/workflows/release.yml build-*-native-artifacts jobs
- isolated runner temp roots for trusted build outputs
- .github/workflows/release.yml smoke-*-native-artifacts jobs
- prepare-trusted-native-artifacts stages and records trusted native outputs
- pnpm release verifies embedded evidence and publishes from the Changesets pack directory

Publication blockers
- pnpm check (owns contract, ceremony, and web import Jest suites)
- pnpm verify:release-acceptance
- pnpm pack:check
- local pnpm test:acceptance remains the focused acceptance subset
- trusted native smoke, staging, and release archive verification failures

Required real-device evidence (Device E2E)
- Association files (AASA / Digital Asset Links)
- App signing certificates and Android fingerprint trust
- System passkey UI presentation
- User verification behavior
- Recorded in release notes before publication

Compatibility
- Preserve existing WebAuthn response shapes and public error codes
  unless an explicit compatibility note is added to the release
EOF
}

if [[ "$MODE" == "list" ]]; then
  print_inventory
  exit 0
fi

require_file "packages/module/src/contract.acceptance.test.ts"
require_file "packages/module/src/unsupported.runtime.test.ts"
require_file "apps/example-backend/src/server/config.test.ts"
require_file "apps/example-backend/src/server/store.test.ts"
require_file "apps/example-backend/src/server/passkeys.test.ts"
require_file ".github/workflows/ci.yml"
require_file ".github/workflows/release.yml"
require_file "apps/docs/content/docs/releasing.mdx"
require_file "apps/docs/content/docs/manual-e2e.mdx"
require_file "apps/docs/content/docs/testing.mdx"
require_file "package.json"
require_file "packages/module/package.json"
require_file "scripts/build-rust-artifacts.sh"
require_file "scripts/prepare-trusted-native-artifacts.sh"
require_file "scripts/publish-verified-package.sh"
require_file "scripts/publish-verified-package.test.sh"

require_contains "package.json" '"check"' "pnpm check script"
require_contains "package.json" '"test:acceptance"' "pnpm test:acceptance script"
require_contains "package.json" '"verify:release-acceptance"' "pnpm verify:release-acceptance script"
require_contains "package.json" '"release": "bash scripts/publish-verified-package.sh"' "verified archive release callback"
require_contains "package.json" "bash scripts/publish-verified-package.test.sh" "verified publication regression tests"

require_contains "packages/module/package.json" '"name": "expo-easy-passkey"' "unscoped npm package name"
require_contains "packages/module/package.json" '"access": "public"' "public npm access"
require_contains "packages/module/package.json" '"provenance": true' "npm provenance"

require_contains "scripts/build-rust-artifacts.sh" "--artifacts-root" "build script honors isolated artifact roots"

require_contains ".github/workflows/ci.yml" "pnpm check" "CI contract suite via pnpm check"
require_absent ".github/workflows/ci.yml" "pnpm test:acceptance" "duplicate CI acceptance Jest run"
require_contains ".github/workflows/ci.yml" "pnpm verify:release-acceptance" "CI acceptance-plan verification"
require_contains ".github/workflows/ci.yml" "pnpm build:rust-artifacts android" "CI Android native artifact build"
require_contains ".github/workflows/ci.yml" "pnpm build:rust-artifacts apple" "CI Apple native artifact build"
require_contains ".github/workflows/ci.yml" "pnpm smoke:native-artifacts --platform android" "CI Android packaged-native smoke"
require_contains ".github/workflows/ci.yml" "pnpm smoke:native-artifacts --platform apple" "CI Apple packaged-native smoke"
require_contains ".github/workflows/ci.yml" "Free disk space for Android + Rust cross-compiles" "CI Android free-disk step"
require_contains ".github/workflows/ci.yml" "Reclaim Rust target dir before Gradle" "CI Android reclaim Rust target before Gradle"
require_contains ".github/workflows/ci.yml" "ORG_GRADLE_PROJECT_reactNativeArchitectures: arm64-v8a" "CI Android single-ABI Gradle assemble"
require_contains ".github/workflows/ci.yml" "pnpm test:native:android" "CI Android native policy coverage"
require_contains ".github/workflows/ci.yml" "pnpm test:native:ios" "CI iOS native policy coverage"
require_contains ".github/workflows/ci.yml" "ExpoEasyPasskeyExample.xcworkspace" "CI iOS workspace from example app name"
require_contains ".github/workflows/ci.yml" "dtolnay/rust-toolchain@master" "CI installs Rust with dtolnay/rust-toolchain"
require_contains ".github/workflows/ci.yml" "toolchain: 1.100.1" "CI pins Rust 1.100.1"
require_contains ".github/workflows/release.yml" "dtolnay/rust-toolchain@master" "release installs Rust with dtolnay/rust-toolchain"
require_contains ".github/workflows/release.yml" "toolchain: 1.100.1" "release pins the same Rust toolchain as CI"

require_contains ".github/workflows/release.yml" "id-token: write" "npm provenance OIDC permission"
require_contains ".github/workflows/release.yml" "registry-url: https://registry.npmjs.org" "publish to the public npm registry"
require_contains ".github/workflows/release.yml" "build-android-native-artifacts" "trusted Android artifact build"
require_contains ".github/workflows/release.yml" "build-apple-native-artifacts" "trusted Apple artifact build"
require_contains ".github/workflows/release.yml" '--artifacts-root "${{ runner.temp }}/trusted-android"' "isolated trusted Android build root"
require_contains ".github/workflows/release.yml" '--artifacts-root "${{ runner.temp }}/trusted-apple"' "isolated trusted Apple build root"
require_contains ".github/workflows/release.yml" "smoke-android-native-artifacts" "Android packaged-target / FFI smoke"
require_contains ".github/workflows/release.yml" "smoke-apple-native-artifacts" "Apple packaged-target / FFI smoke"
require_contains ".github/workflows/release.yml" "prepare-trusted-native-artifacts.sh" "exact-artifact publication staging"
require_contains ".github/workflows/release.yml" "- run: pnpm check" "release contract/web import gate"
require_absent ".github/workflows/release.yml" "pnpm test:acceptance" "duplicate release acceptance Jest run"
require_contains ".github/workflows/release.yml" "pnpm verify:release-acceptance" "release acceptance-plan verification"
require_contains ".github/workflows/release.yml" "pnpm pack:check" "release pack inspection gate"
require_contains ".github/workflows/release.yml" "publish-script: pnpm release" "Changesets verified publication callback"
require_contains ".github/workflows/release.yml" 'TRUSTED_RELEASE_EVIDENCE: ${{ runner.temp }}/release-evidence.json' "trusted evidence outside the package"
require_contains ".github/workflows/release.yml" 'PNPM_CONFIG_PROVENANCE: "true"' "pnpm provenance for prepacked publication"
require_contains "scripts/publish-verified-package.sh" 'changeset pack --out-dir "$PACK_DIR"' "Changesets pack output directory"
require_contains "scripts/publish-verified-package.sh" 'prepare-trusted-native-artifacts.sh' "packed native evidence verification"
require_contains "scripts/publish-verified-package.sh" '--verify-tarball "$TARBALL"' "verification of the planned archive"
require_contains "scripts/publish-verified-package.sh" 'changeset publish --from-pack-dir "$PACK_DIR"' "publication from the verified pack directory"
require_contains "scripts/prepare-trusted-native-artifacts.sh" 'package_root / ".rust-artifacts/release-evidence.json"' "verification of embedded release evidence"
require_contains ".github/workflows/release.yml" "secrets.NPM_TOKEN" "npm publish token"

require_absent "packages/module/package.json" "npm.pkg.github.com" "GitHub Packages registry on an unscoped package"
require_absent ".github/workflows/release.yml" "npm.pkg.github.com" "GitHub Packages publish target"
require_absent ".github/workflows/release.yml" "houseofdoge-passkey-client" "foreign tarball glob"
require_absent ".github/workflows/ci.yml" "PasskeyClientExample" "rebranded iOS workspace that prebuild does not generate"
require_absent "apps/docs/content/docs/releasing.mdx" "A drift job compares the committed package natives" "committed-native drift as a release gate"

require_contains "apps/docs/content/docs/testing.mdx" "Acceptance plan" "testing acceptance plan"
require_contains "apps/docs/content/docs/releasing.mdx" "Release evidence" "releasing evidence review"
require_contains "apps/docs/content/docs/releasing.mdx" "association" "association real-device evidence"
require_contains "apps/docs/content/docs/releasing.mdx" "user verification" "user verification real-device evidence"
require_contains "apps/docs/content/docs/releasing.mdx" "response shapes" "compatibility for response shapes"
require_contains "apps/docs/content/docs/releasing.mdx" "isolated runner temp roots" "isolated trusted build outputs"
require_contains "apps/docs/content/docs/releasing.mdx" "id-token: write" "documented npm provenance permission"
require_contains "apps/docs/content/docs/manual-e2e.mdx" "Release notes" "device evidence recording"

echo "OK: cross-platform contract acceptance plan is release-blocking"
