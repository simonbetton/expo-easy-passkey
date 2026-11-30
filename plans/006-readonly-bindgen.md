# 006 Check generated bindings without rewriting the checkout

Planned against `addcdb9` on 2026-11-29. P2 priority, S effort, low implementation risk. Category is developer tooling.

Branch `improve/006-readonly-bindgen` targets `main`. This plan can be implemented independently.

## Why this matters

The pre-push drift check currently generates into tracked output directories. This can overwrite a contributor’s modified generated bindings and it misses obsolete files that remain in both directory snapshots.

## Current state

`scripts/check-bindings.sh:12` copies existing output before calling the ordinary generator in place. `scripts/generate-bindings.sh:6` hardcodes both output directories. The generator already respects CARGO_TARGET_DIR for the Rust library and uses mktemp cleanup patterns elsewhere in scripts.

## Scope

- `scripts/generate-bindings.sh`
- `scripts/check-bindings.sh`
- `scripts/check-bindings.test.sh`
- `package.json`

Confirm the baseline with `git diff --stat addcdb9..HEAD -- scripts/generate-bindings.sh scripts/check-bindings.sh scripts/check-bindings.test.sh package.json`. A difference requires rechecking the assumptions above. The plan file accompanies the implementation.

## Implementation and tests

1. Give the generator a scoped output-root override so default `pnpm bindgen` still writes to its normal destinations. In check mode, generate both languages into empty temporary directories, compare their full contents to checked-in output, and clean up on success or failure.

   Run `pnpm bindgen:check`. Checked-in matching Swift and Kotlin bindings pass without modifying them.

2. Add a shell regression fixture for a stale file, a modified file and a clean tree. Confirm failed checks preserve input bytes. Wire the fixture into the existing shell test path and keep generated bindings out of the diff.

   Run `bash scripts/check-bindings.test.sh`. Clean inputs pass, drift fails and input trees are identical before and after the check.

## Completion

- Use Node 24 and the repository-pinned pnpm (12.24.0) and Rust (1.100.0). Install with `pnpm install --frozen-lockfile`.
- Run `pnpm verify` for the full pre-push gate. It must exit 0. Run `git diff --check` before review. For release changes also run `pnpm verify:release-acceptance`.
- The reviewer maintains the plan index. Commit the implementation, its tests and this plan on the dedicated branch. Preserve the lockfiles, generated bindings and normal Git hooks.

## Stop conditions

Escalate if output changes under the pinned generator despite unchanged bindings or a test would need to modify tracked source.

## Maintenance

Use `PASSKEY_BINDGEN_OUTPUT_ROOT` to generate bindings outside the checkout. Add new binding languages to both normal generation and the clean-directory comparison.
