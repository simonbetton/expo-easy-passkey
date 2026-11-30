# Releasing Expo Easy Passkey

The full release process is documented in `apps/docs/content/docs/releasing.mdx`.

Quick path:

```sh
pnpm changeset
pnpm build:rust-artifacts
pnpm verify
pnpm test:acceptance
pnpm verify:release-acceptance
pnpm bindgen:check
pnpm --filter expo-easy-passkey prepublishOnly
pnpm --filter expo-easy-passkey pack --dry-run
```

Release automation runs from GitHub Actions on `main`. Trusted jobs rebuild every supported Android ABI and Apple device/simulator slice from the release commit and locked Cargo graph into isolated runner temp roots, upload those outputs as immutable workflow artifacts with toolchain/lockfile/checksum metadata, smoke-test the packed package against those exact artifacts, and stage only the trusted natives into the publication job. Checkout binaries are gitignored and are never used as release evidence. The publication job also runs the cross-platform contract acceptance suite and verifies the acceptance plan is still wired; any contract, native artifact, packed-consumer, or web import failure blocks publish. The Changesets publish callback verifies the embedded `release-evidence.json` against the trusted runner copy, checks the native libraries, and publishes the same verified archive. npm provenance and the embedded evidence tie the published package to the source commit, lockfile digest, toolchain, target inventory, and checksums. Review the Release evidence checklist in `apps/docs/content/docs/releasing.mdx` before merging a release PR, including required real-device association, signing, system UI, and user verification notes.

Required repository setup:

- `NPM_TOKEN` GitHub Actions secret.
- `CHANGESETS_TOKEN` GitHub Actions secret, if repository settings do not allow `GITHUB_TOKEN` to create pull requests. Use a fine-grained personal access token with read/write access to contents and pull requests for this repository.
- Workflow permissions for `contents: write`, `pull-requests: write`, and `id-token: write`.
- npm permissions to publish `expo-easy-passkey` with provenance.

Only `expo-easy-passkey` is published to npm. Internal workspaces and Rust crates are not published by this release process.
