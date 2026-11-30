# 004 Match Ceremony options to the verifier policy

Planned against `addcdb9` on 2026-11-29. P1 priority, S effort, low implementation risk. Category is demo authentication policy.

Branch `improve/004-demo-verification-policy` targets `main`. This plan can be implemented independently.

## Why this matters

The example Relying Party requests preferred user verification, then rejects results lacking verification. Its registration verifier also uses a broader default algorithm list than the credential creation request offers.

## Current state

`passkeys.ts:18` defines `supportedAlgorithmIDs = [-7, -257]`. Registration and authentication options use `userVerification: "preferred"`. `verifyRegistrationResponse` receives neither the algorithm list nor a user-verification setting. The installed SimpleWebAuthn verifier defaults to requiring verification.

## Scope

- `apps/example-backend/src/server/passkeys.ts`
- `apps/example-backend/src/server/passkeys.test.ts`
- `apps/docs/content/docs/server.mdx`

Confirm the baseline with `git diff --stat addcdb9..HEAD -- apps/example-backend/src/server/passkeys.ts apps/example-backend/src/server/passkeys.test.ts apps/docs/content/docs/server.mdx`. A difference requires rechecking the assumptions above. The plan file accompanies the implementation.

## Implementation and tests

1. Require user verification in both sets of options and explicitly require it in both verifier calls. Send the same existing supportedAlgorithmIDs when issuing and verifying registration. Keep the challenge lifetime, origins and resident-key behavior.

   Run `pnpm --filter @repo/example-backend typecheck:test`. The existing dependency signatures accept both policy settings.

2. Assert on the issuer and verifier arguments using the existing injected verifier Jest tests. Update example server snippets which purport to demonstrate that policy. Preserve independent Ceremony mutation code so this can merge alongside the transaction fix.

   Run `pnpm --filter @repo/example-backend test`. Both Ceremony paths pass and the tests check the same policy on both sides.

## Completion

- Use Node 24 and the repository-pinned pnpm (12.24.0) and Rust (1.100.0). Install with `pnpm install --frozen-lockfile`.
- Run `pnpm verify` for the full pre-push gate. It must exit 0. Run `git diff --check` before review. For release changes also run `pnpm verify:release-acceptance`.
- The reviewer maintains the plan index. Commit the implementation, its tests and this plan on the dedicated branch. Preserve the lockfiles, generated bindings and normal Git hooks.

## Stop conditions

Escalate if matching the settings would require accepting a weaker verification response or altering the supported algorithms.

## Maintenance

Change the issuer and verifier together whenever the example’s user-verification or registration-algorithm policy changes.
