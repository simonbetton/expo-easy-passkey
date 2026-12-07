# 002 Publish the verified release archive

Planned against `addcdb9` on 2026-11-29. P1 priority, M effort, medium implementation risk. Category is release integrity.

Branch `improve/002-verified-release-tarball` targets `main`. This plan can be implemented independently.

## Why this matters

Release verifies a temporary archive from npm pack, then Changesets publishes from the working directory. The final identity check also reads evidence from outside the archive. Both gaps matter to a consumer relying on the evidence shipped with the native libraries.

## Current state

The release workflow at lines 202–221 runs `npm pack`, invokes `--verify-tarball`, and calls `publish-script: pnpm release`. The root script runs `changeset publish`. `prepare-trusted-native-artifacts.sh:99` reads an external evidence file. Its passing fixture copies only `android` and `ios`. Changesets 3 supports `pack --out-dir` and `publish --from-pack-dir`.

## Scope

- `.github/workflows/release.yml`
- `scripts/prepare-trusted-native-artifacts.sh`
- `scripts/prepare-trusted-native-artifacts.test.sh`
- `scripts/verify-release-acceptance.sh`
- `scripts/verify-release-acceptance.test.sh`
- `scripts/publish-verified-package.sh`
- `scripts/publish-verified-package.test.sh`
- `package.json`
- `apps/docs/content/docs/releasing.mdx`
- `RELEASING.md`

Confirm the baseline with `git diff --stat addcdb9..HEAD -- .github/workflows/release.yml scripts/prepare-trusted-native-artifacts.sh scripts/prepare-trusted-native-artifacts.test.sh scripts/verify-release-acceptance.sh scripts/verify-release-acceptance.test.sh scripts/publish-verified-package.sh scripts/publish-verified-package.test.sh package.json apps/docs/content/docs/releasing.mdx RELEASING.md`. A difference requires rechecking the assumptions above. The plan file accompanies the implementation.

## Implementation and tests

1. Extend the tarball verifier to require the embedded .rust-artifacts/release-evidence.json and compare it with the trusted external reference before checking target bytes. Use the shell fixtures for valid, missing, and mismatched embedded evidence.

   Run `bash scripts/prepare-trusted-native-artifacts.test.sh`. The valid archive passes and the missing, altered evidence and binary drift cases fail as expected.

2. Have the Changesets publish callback pack into one fresh directory, verify the planned module tarball, and publish from that same directory. Use its machine-readable publish plan or exact expected artifact inventory, and preserve the action’s version-PR, no-op, prerelease, already-published/tag recovery and first-publication behavior. Keep staging, provenance, and secret handling intact. Exercise paths with local fixtures or command doubles, never a live publication.

   Run `pnpm verify:release-acceptance`. Inventory requires the actual verified-pack publication path.

3. Update release instructions and inventory fixtures to follow the new flow. Cover the callback success, verification failure preventing publication, and empty/no-new-archive cases with a shell test when using a wrapper. Wire that test into pnpm test.

   Run `bash scripts/verify-release-acceptance.test.sh`. The release wiring regression suite passes.

## Completion

- Use Node 24 and the repository-pinned pnpm (12.26.0) and Rust (1.100.1). Install with `pnpm install --frozen-lockfile`.
- Run `pnpm verify` for the full pre-push gate. It must exit 0. Run `git diff --check` before review. For release changes also run `pnpm verify:release-acceptance`.
- The reviewer maintains the plan index. Commit the implementation, its tests and this plan on the dedicated branch. Preserve the lockfiles, generated bindings and normal Git hooks.

## Stop conditions

Escalate if the installed Changesets cannot publish prepacked bytes or cannot preserve prerelease/version-PR behavior.

## Maintenance

Future changes to archive paths, evidence inventory or Changesets must preserve the identity of the inspected and published archive.
