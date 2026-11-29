# 009 Resolve the native entry through the declared Expo peer

Planned against `addcdb9` on 2026-11-29. P2 priority, S effort, low implementation risk. Category is package consumption.

Branch `improve/009-isolated-native-import` targets `main`. This plan can be implemented independently.

## Why this matters

The published JS imports a package that is present only as a development dependency. A strict isolated consumer can fail before reaching capability detection. The existing packed test substitutes the undeclared module unconditionally.

## Current state

`ExpoEasyPasskeyModule.ts:1` imports Platform and requireOptionalNativeModule from expo-modules-core. `packages/module/package.json` declares expo and react-native peers. The installed expo peer re-exports both symbols. The resolver in `unsupported.runtime.test.ts:287` short-circuits the core import.

## Scope

- `packages/module/src/ExpoEasyPasskeyModule.ts`
- `packages/module/src/index.test.ts`
- `packages/module/src/contract.acceptance.test.ts`
- `packages/module/src/unsupported.runtime.test.ts`
- `.changeset/isolated-native-import.md`

Confirm the baseline with `git diff --stat addcdb9..HEAD -- packages/module/src/ExpoEasyPasskeyModule.ts packages/module/src/index.test.ts packages/module/src/contract.acceptance.test.ts packages/module/src/unsupported.runtime.test.ts .changeset/isolated-native-import.md`. A difference requires rechecking the assumptions above. The plan file accompanies the implementation.

## Implementation and tests

1. Use the Expo peer’s public export for the existing symbols and align the source-level Jest mocks. Preserve native availability and fallback behavior. Add a patch changeset.

   Run `pnpm --filter expo-easy-passkey typecheck:test`. The package build and test project resolve the public Expo types.

2. Replace the packed native test’s unconditional core interception with an isolated standalone consumer that resolves only the declared peer. Exercise a built native entry, missing native module and, where practical, available module. A minimal physical Expo peer fixture can supply platform-native exports, but the package import itself and its dependency resolution must be real. Keep browser and SSR tests.

   Run `pnpm --filter expo-easy-passkey test`. The actual packed entry resolves through the declared peer. An undeclared direct core import would cause this case to fail.

## Completion

- Use Node 24 and the repository-pinned pnpm (12.24.0) and Rust (1.100.0). Install with `pnpm install --frozen-lockfile`.
- Run `pnpm verify` for the full pre-push gate. It must exit 0. Run `git diff --check` before review. For release changes also run `pnpm verify:release-acceptance`.
- The reviewer maintains the plan index. Commit the implementation, its tests and this plan on the dedicated branch. Preserve the lockfiles, generated bindings and normal Git hooks.

## Stop conditions

Escalate if the installed Expo peer lacks either symbol, or if resolving the strict fixture would require a lockfile edit.

## Maintenance

When adding new native-entry JS imports, exercise them against published peer dependencies in the packed consumer fixture.
