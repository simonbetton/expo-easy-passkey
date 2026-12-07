# 005 Require nonempty decoded WebAuthn fields

Planned against `addcdb9` on 2026-11-29. P2 priority, S effort, low implementation risk. Category is rust input validation.

Branch `improve/005-nonempty-base64url` targets `main`. This plan can be implemented independently.

## Why this matters

The shared decoder can return an empty canonical value for nonempty padding. Native response validation depends on that decoder for required credential fields.

## Current state

`crates/passkey-core/src/lib.rs:60` checks `trimmed.is_empty()` before `trim_end_matches('=')`, decodes the result and returns it. The exported UniFFI `normalize_challenge` delegates to this helper. Existing tests cover whitespace, padded valid data and the standard base64 alphabet.

## Scope

- `crates/passkey-core/src/lib.rs`
- `crates/passkey-core/test-vectors/ceremonies.json`
- `crates/passkey-ffi/src/lib.rs`
- `.changeset/nonempty-webauthn-fields.md`

Confirm the baseline with `git diff --stat addcdb9..HEAD -- crates/passkey-core/src/lib.rs crates/passkey-core/test-vectors/ceremonies.json crates/passkey-ffi/src/lib.rs .changeset/nonempty-webauthn-fields.md`. A difference requires rechecking the assumptions above. The plan file accompanies the implementation.

## Implementation and tests

1. Reject an input which has no payload after the existing canonicalization. Reuse the existing empty-value validation error. Preserve valid padded and unpadded input, URL-safe and standard alphabets, and validation of other malformed fields.

   Run `cargo test --locked -p expo-easy-passkey-core`. Core normalization and shared vector tests pass.

2. Add regression coverage at the core and existing FFI seam, including canonical nonempty input as a control. Add a patch changeset for the published module. Keep FFI signatures unchanged.

   Run `cargo test --locked --workspace`. The core and FFI suites pass, including the newly rejected empty result.

## Completion

- Use Node 24 and the repository-pinned pnpm (12.26.0) and Rust (1.100.1). Install with `pnpm install --frozen-lockfile`.
- Run `pnpm verify` for the full pre-push gate. It must exit 0. Run `git diff --check` before review. For release changes also run `pnpm verify:release-acceptance`.
- The reviewer maintains the plan index. Commit the implementation, its tests and this plan on the dedicated branch. Preserve the lockfiles, generated bindings and normal Git hooks.

## Stop conditions

Escalate if the fix changes the UniFFI interface or imposes new minimum lengths on otherwise valid nonempty input.

## Maintenance

The helper serves challenges, IDs and response fields. Keep future validation focused on generic binary-field semantics.
