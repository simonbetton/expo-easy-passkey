# 003 Complete verified Demo Store writes atomically

Planned against `addcdb9` on 2026-11-29. P1 priority, M effort, medium implementation risk. Category is demo relying party correctness.

Branch `improve/003-atomic-demo-ceremonies` targets `main`. This plan can be implemented independently.

## Why this matters

Expiry during asynchronous verification can leave a stored credential or advanced counter after an error. Two distinct authentication Ceremonies for one Passkey Credential can write counters out of order.

## Current state

`passkeys.ts:92` awaits a callback which already saved the credential at line 150 or wrote a counter at line 212. It then calls `consumeCeremony`, which calls `getCeremony` and can reject for expiry. `store.ts:198` unconditionally replaces the stored counter. Existing duplicate-Ceremony coverage uses a single ID.

## Scope

- `apps/example-backend/src/server/passkeys.ts`
- `apps/example-backend/src/server/store.ts`
- `apps/example-backend/src/server/passkeys.test.ts`
- `apps/example-backend/src/server/store.test.ts`
- `apps/docs/content/docs/server.mdx`

Confirm the baseline with `git diff --stat addcdb9..HEAD -- apps/example-backend/src/server/passkeys.ts apps/example-backend/src/server/store.ts apps/example-backend/src/server/passkeys.test.ts apps/example-backend/src/server/store.test.ts apps/docs/content/docs/server.mdx`. A difference requires rechecking the assumptions above. The plan file accompanies the implementation.

## Implementation and tests

1. Use the existing injected clock and verifier dependencies in the backend tests. Pin expiry during verification on registration and authentication, reverse completion of independent authentication Ceremonies, and the valid always-zero counter case.

   Run `pnpm --filter @repo/example-backend test --runInBand`. New tests identify the stale-state paths before the fix and pass once it lands.

2. Make asynchronous verification side-effect free. Finish a claim synchronously after validating its identity, challenge, processing status, expiry, and any counter precondition against the current record. Apply the credential change and consume the Ceremony as one operation. Preserve retries after verifier failure, single-use behavior and the existing Demo Session shape. Use a well-defined stale-counter outcome consistent with the verifier and never lower a counter.

   Run `pnpm --filter @repo/example-backend test`. Expired or rejected completion leaves credentials untouched and an out-of-order completion cannot reduce the counter.

3. Update the existing server documentation’s in-process guarantee. Keep the single-user, in-memory Demo Store and current service/HTTP entry points.

   Run `pnpm --filter @repo/example-backend typecheck:test`. Backend service and fixtures typecheck.

## Completion

- Use Node 24 and the repository-pinned pnpm (12.26.0) and Rust (1.100.1). Install with `pnpm install --frozen-lockfile`.
- Run `pnpm verify` for the full pre-push gate. It must exit 0. Run `git diff --check` before review. For release changes also run `pnpm verify:release-acceptance`.
- The reviewer maintains the plan index. Commit the implementation, its tests and this plan on the dedicated branch. Preserve the lockfiles, generated bindings and normal Git hooks.

## Stop conditions

Escalate if the change requires durable storage, changes origin trust or user-verification policy, or changes the HTTP response contract.

## Maintenance

Future asynchronous persistence needs its own transaction or conditional write for the same commit boundary. Zero counters are legitimate for some authenticators.
