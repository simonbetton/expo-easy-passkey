# 001 Typecheck the module’s contract tests

Planned against `addcdb9` on 2026-11-29. P1 priority, S effort, medium implementation risk. Category is tests and public api.

Branch `improve/001-module-test-types` targets `main`. This plan can be implemented independently.

## Why this matters

The module test project inherits a build exclusion that drops all four TypeScript suites. Restoring the roots reveals that an authentication result cannot be passed directly to the pinned SimpleWebAuthn verifier because the JSON response type includes null for a missing user handle.

## Current state

`packages/module/tsconfig.json:14` excludes `src/**/*.test.ts`. The child includes the same glob without resetting `exclude`. The native and public `userHandle` fields at `types.ts:131` and `:320` both allow null. The verifier call at `contract.acceptance.test.ts:359` accepts the public response directly. `index.test.ts:265` already checks canonicalization of a present handle.

## Scope

- `packages/module/tsconfig.test.json`
- `packages/module/src/types.ts`
- `packages/module/src/passkeyApi.ts`
- `packages/module/src/index.test.ts`
- `packages/module/src/contract.acceptance.test.ts`
- `apps/docs/content/docs/api.mdx`
- `.changeset/typed-assertion-user-handle.md`

Confirm the baseline with `git diff --stat addcdb9..HEAD -- packages/module/tsconfig.test.json packages/module/src/types.ts packages/module/src/passkeyApi.ts packages/module/src/index.test.ts packages/module/src/contract.acceptance.test.ts apps/docs/content/docs/api.mdx .changeset/typed-assertion-user-handle.md`. A difference requires rechecking the assumptions above. The plan file accompanies the implementation.

## Implementation and tests

1. Override the test project’s inherited exclusion. Keep all source and JS plugin test roots, and keep the production build exclusion.

   Run `pnpm --filter expo-easy-passkey exec tsc -p tsconfig.test.json --showConfig`. The files array includes the four src test files and app.plugin.test.js.

2. Normalize a missing or null native handle to omission in the public WebAuthn JSON. Preserve present handles, native null support and validation of malformed types. Document the observable change in the API reference and a patch changeset. Fix the empty CBOR map’s type and use a real public error code in the constructor test. Keep the verifier assignment free of casts.

   Run `pnpm --filter expo-easy-passkey typecheck:test`. All TypeScript and plugin tests compile without suppressions.

3. Cover null, absent, and present handles through the public API. Keep the virtual authenticator returning native null so its output crosses the real verifier boundary.

   Run `pnpm --filter expo-easy-passkey test`. The entire package Jest suite passes.

## Completion

- Use Node 24 and the repository-pinned pnpm (12.26.0) and Rust (1.100.1). Install with `pnpm install --frozen-lockfile`.
- Run `pnpm verify` for the full pre-push gate. It must exit 0. Run `git diff --check` before review. For release changes also run `pnpm verify:release-acceptance`.
- The reviewer maintains the plan index. Commit the implementation, its tests and this plan on the dedicated branch. Preserve the lockfiles, generated bindings and normal Git hooks.

## Stop conditions

Escalate if the installed verifier requires more changes than optional-handle normalization or if the production build starts shipping tests.

## Maintenance

A future native adapter may return null. Keep the native input type tolerant and the serialized public output compatible with the verifier.
