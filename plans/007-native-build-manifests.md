# 007 Emit smoke-test manifests for every native build mode

Planned against `addcdb9` on 2026-11-29. P2 priority, S effort, low implementation risk. Category is native build tooling.

Branch `improve/007-native-build-manifests` targets `main`. This plan can be implemented independently.

## Why this matters

The default full native build produces only a combined manifest, while each platform smoke command reads a platform-specific manifest. A developer can successfully build all native artifacts and immediately fail the documented smoke check.

## Current state

`scripts/build-rust-artifacts.sh:170` calls `record_metadata all`. The per-platform branches already call `record_metadata android` or `record_metadata apple`. `scripts/smoke-test-packaged-native-artifacts.sh:96` expects `${PLATFORM}-native-artifacts.json`.

## Scope

- `scripts/build-rust-artifacts.sh`
- `scripts/build-rust-artifacts.test.sh`
- `apps/docs/content/docs/releasing.mdx`

Confirm the baseline with `git diff --stat addcdb9..HEAD -- scripts/build-rust-artifacts.sh scripts/build-rust-artifacts.test.sh apps/docs/content/docs/releasing.mdx`. A difference requires rechecking the assumptions above. The plan file accompanies the implementation.

## Implementation and tests

1. Have the full build record both platform manifests from the same completed build, preserving the existing combined manifest and the single-platform outputs. Preserve isolated artifact roots and current trust metadata.

   Run `bash scripts/build-rust-artifacts.test.sh`. The build-script CLI tests pass.

2. Extend the shell fixtures to exercise all-mode metadata without mobile cross-compilers. Verify expected platform IDs and that each manifest is consumable by the existing metadata verifier. Document which host can execute each platform smoke command.

   Run `pnpm test:rust-artifacts`. All artifact and fixture suites pass, including the all-mode handoff.

## Completion

- Use Node 24 and the repository-pinned pnpm (12.26.0) and Rust (1.100.1). Install with `pnpm install --frozen-lockfile`.
- Run `pnpm verify` for the full pre-push gate. It must exit 0. Run `git diff --check` before review. For release changes also run `pnpm verify:release-acceptance`.
- The reviewer maintains the plan index. Commit the implementation, its tests and this plan on the dedicated branch. Preserve the lockfiles, generated bindings and normal Git hooks.

## Stop conditions

Escalate if the fix requires checking in platform binaries or changing the trusted release evidence schema.

## Maintenance

Whenever consumers need another platform manifest, update both the single-platform and full-build output paths.
