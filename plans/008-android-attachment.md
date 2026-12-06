# 008 Preserve Android’s optional authenticator attachment

Planned against `addcdb9` on 2026-11-29. P2 priority, S effort, low to medium implementation risk. Category is android public response.

Branch `improve/008-android-attachment` targets `main`. This plan can be implemented independently.

## Why this matters

Providers can omit authenticatorAttachment. The current mapper assigns platform in that case, which gives apps inaccurate credential metadata.

## Current state

The Android response mapper at `PasskeyCeremonyAdapter.kt:89` calls `optString("authenticatorAttachment", "platform")`. `PasskeyCeremonyAdapterTest.kt:40` expects platform for a response which omits the field. The TS public response `types.ts:324` already marks this field optional.

## Scope

- `packages/module/android/src/main/java/expo/modules/easypasskey/PasskeyCeremonyAdapter.kt`
- `packages/module/android/src/test/java/expo/modules/easypasskey/PasskeyCeremonyAdapterTest.kt`
- `packages/module/android/src/test/java/expo/modules/easypasskey/PasskeyRequestMapperTest.kt`
- `.changeset/android-optional-attachment.md`

Confirm the baseline with `git diff --stat addcdb9..HEAD -- packages/module/android/src/main/java/expo/modules/easypasskey/PasskeyCeremonyAdapter.kt packages/module/android/src/test/java/expo/modules/easypasskey/PasskeyCeremonyAdapterTest.kt packages/module/android/src/test/java/expo/modules/easypasskey/PasskeyRequestMapperTest.kt .changeset/android-optional-attachment.md`. A difference requires rechecking the assumptions above. The plan file accompanies the implementation.

## Implementation and tests

1. Omit the field for absent or JSON-null provider metadata and preserve explicitly reported platform and cross-platform values in both create and get. Retain existing handling of other response fields and invalid non-null metadata.

   Run `git diff --check`. The scoped native diff has no whitespace errors.

2. Update the existing adapter fixtures for absent, null and explicit attachment values. Ensure tests distinguish an omitted key from a present key with null. Include the public behavior change in a patch changeset.

   Run `pnpm test:native:android`. The Android adapter suite passes in a prebuilt example, locally or in the CI Android job.

## Completion

- Use Node 24 and the repository-pinned pnpm (12.26.0) and Rust (1.100.1). Install with `pnpm install --frozen-lockfile`.
- Run `pnpm verify` for the full pre-push gate. It must exit 0. Run `git diff --check` before review. For release changes also run `pnpm verify:release-acceptance`.
- The reviewer maintains the plan index. Commit the implementation, its tests and this plan on the dedicated branch. Preserve the lockfiles, generated bindings and normal Git hooks.

## Stop conditions

Escalate if the fix needs to change the iOS adapter, public attachment union, or generated Android bindings.

## Maintenance

Registration and authentication use the same mapper. A new provider cannot establish attachment through its credential class alone.
