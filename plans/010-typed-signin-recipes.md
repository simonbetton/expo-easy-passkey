# 010 Make the sign-in recipes type-safe and keep sessions out of logs

Planned against `addcdb9` on 2026-11-29. P2 priority, S effort, low implementation risk. Category is public documentation.

Branch `improve/010-typed-signin-recipes` targets `main`. This plan can be implemented independently.

## Why this matters

Three public TSX snippets destructure the result of a generic POST helper without providing its type. TypeScript infers unknown. One sign-in example logs the whole response, which can include a session token.

## Current state

`examples.mdx:44` defines `postJson<T>(...): Promise<T>`. Calls at lines 77, 132 and 175 read ceremonyId and options without supplying T. Line 141 logs the returned session. The actual example client in `apps/example/src/passkey-api.ts` uses `CeremonyOptions<PublicKeyCredential…OptionsJSON>`.

## Scope

- `apps/docs/content/docs/examples.mdx`

Confirm the baseline with `git diff --stat addcdb9..HEAD -- apps/docs/content/docs/examples.mdx`. A difference requires rechecking the assumptions above. The plan file accompanies the implementation.

## Implementation and tests

1. Define or import a typed response envelope in the shared recipe and use the module’s public registration/authentication option types in all three clients. Keep the ceremonyId through verification. Provide a useful success action or typed return without logging the verification payload.

   Run `rg -n 'CeremonyOptions|RegistrationOptions|AuthenticationOptions' apps/docs/content/docs/examples.mdx`. All three recipes call a helper with a concrete options result.

2. Typecheck the extracted shared helper and each TSX recipe in a temporary consumer against the workspace package types. Check both signin variants and that there is no token-bearing log. Build the documentation site.

   Run `pnpm --filter @repo/docs build`. The examples page builds, extracted snippets typecheck, and the sign-in flow does not log session material.

## Completion

- Use Node 24 and the repository-pinned pnpm (12.24.0) and Rust (1.100.0). Install with `pnpm install --frozen-lockfile`.
- Run `pnpm verify` for the full pre-push gate. It must exit 0. Run `git diff --check` before review. For release changes also run `pnpm verify:release-acceptance`.
- The reviewer maintains the plan index. Commit the implementation, its tests and this plan on the dedicated branch. Preserve the lockfiles, generated bindings and normal Git hooks.

## Stop conditions

Escalate if making the examples compile requires changing public package types or introducing a new authentication/session service.

## Maintenance

When the demo server’s envelopes change, update the helper, add-passkey, passkey-first and username-first snippets together.
