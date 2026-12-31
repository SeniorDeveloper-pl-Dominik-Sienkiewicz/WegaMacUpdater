# CONTEXT.md — WegaMacUpdater

A macOS app that checks for and installs updates of other apps, with a privileged helper for root work.
Swift package, Swift 6 language mode, SwiftUI. Setup, test conventions and the contribution flow are in
[CONTRIBUTING.md](CONTRIBUTING.md); read it before the first change.

## Commands

Default gate (there is no formatter; lint needs a full Xcode, not only the Command Line Tools):

```bash
swiftlint lint --strict
```

One suite:

```bash
swift test --filter <SuiteName>
```

Only when the owner asks: the build, the full suite (wall-clock suites serially, then the rest), the whole
local gate with its shell guard tests, and the package build. The debug build and the one throwaway render test of
[run-app](.claude/skills/run-app/SKILL.md) need no request.

```bash
swift build
swift test --no-parallel --filter "$(./scripts/timing-sensitive-suites.sh)"
swift test --experimental-maximum-parallelization-width 16 --skip "$(./scripts/timing-sensitive-suites.sh)"
./scripts/check.sh
./scripts/build-pkg.sh
```

To check the build and look at rendered screens without starting the live app, follow
[the run-app skill](.claude/skills/run-app/SKILL.md).

CI runs [build.yml](.github/workflows/build.yml) and [ci.yml](.github/workflows/ci.yml); the latter also fails
on dead relative links in tracked Markdown. The SwiftLint version is pinned in `build.yml`.

## Layout

- `Sources/WegaHelperKit`: XPC contract and root-side validation; depends on no other target. The root daemon
  `Sources/WegaPrivilegedHelper` links only this, so keep HTTP, parsing and UI out of it.
- `Sources/WegaSudoPolicy`: the sudo gate, on top of HelperKit. `WegaAskpass` and `WegaSudoShim` must not
  link Core.
- `Sources/MacUpdaterCore`: logic without SwiftUI; re-exports HelperKit. Put testable logic here.
- `Sources/MacUpdater`: the app target `WegaMacUpdater` (views and stores).
- `Tests/MacUpdaterTests` (Core), `Tests/MacUpdaterUITests` (app), `Tests/WegaTestSupport` (fixtures).

## Rules that break things when ignored

- Many tests and scripts read source files by path and match their text. After moving, renaming or splitting
  a file, search `Tests/`, `scripts/` and `.github/` for its name (`test-source-paths-guard.sh` covers only
  the last two).
- `app-catalog.json` is a signed envelope. Never hand-edit the payload or signature, and never touch a signing
  key. Follow [the catalog gate](CONTRIBUTING.md#the-catalog-signature-gate); a red signature job on an
  unsigned catalog change is expected.
- Never use `Bundle.module`: it traps in the packaged app (`ModuleResourcesTests`).
- In Core and the app, wait on child processes only through `ProcessRunner`, and give each `ProcessRequest` a
  `timeouts:` policy or both `timeout:` and `idleTimeout:` (`REL12UnboundedProcessGuardTests`).
- Views do no process, network or file-system work; `Cleanup*.swift` sources move to Trash, never delete
  permanently and never spawn `Process` (`ArchitectureReviewRegressionTests`).
- UI strings use Polish text as the key of `tr`/`trf`/`trp`; add the English entry under
  `Sources/MacUpdaterCore/Localization/` (`LocalizationCompletenessTests`).
- Fonts come from `Font.wega(…)`, not `.system(size:)` (`SemanticTypographyTests`).
- A test with a wall-clock assertion goes in a suite listed in `scripts/timing-sensitive-suites.sh`
  (`test-timing-suites-guard.sh`). Tests never build `UserDefaults(suiteName:)` or assign
  `LocalizedStrings.current`; see [CONTRIBUTING.md](CONTRIBUTING.md#test-framework) and the sections after it.
- README and `docs/` claims are tested against the code, for example the checker count
  (`QA04CheckerCountDriftTests`). Update them with the behavior.
- A new or changed helper verb bumps the protocol version and that verb's minimum, as described in
  `Sources/WegaHelperKit/WegaHelperProtocol.swift`.
- New scripts in `scripts/` must be committed executable (`QA03CIReleaseParityTests`).
- `.gitignore` ignores `docs/` except `docs/architecture/` and `docs/features/`; a new file elsewhere in
  `docs/` is silently left out. Keep project plans, proposals and backlog in the project’s private Notion space.
  Keep local audits, evidence and required workflow artifacts in their existing locations.

## Read before changing

| Before changing | Read |
|---|---|
| Module structure, scans, evidence, snapshot schema | [docs/architecture.md](docs/architecture.md) |
| Helper, sudo, askpass, signing checks, catalog trust | [SECURITY.md](SECURITY.md) |
| Vendor release checkers | [release API contracts](docs/architecture/release-api-contracts.md) |
| Feature behavior | [docs/features.md](docs/features.md) |
| Build, resources, focused tests | [docs/building.md](docs/building.md) |
| Packaging and self-update | [docs/distribution.md](docs/distribution.md) |
| Releasing or catalog publication | [RELEASING.md](RELEASING.md) |

## Branches and handoff

- Conventional Commits; user-visible changes go under `[Unreleased]` in [CHANGELOG.md](CHANGELOG.md).
- Linked worktrees live in `.worktrees/<name>`. The maintainer integrates into `main` with `scripts/merge.sh`.
- Never bump `AppMetadata.version` by hand. Releases are made only through
  [the release skill](.claude/skills/release/SKILL.md), after the owner approves.
- Before handing off a change a user can see, or a build or resource change, follow
  [the run-app skill](.claude/skills/run-app/SKILL.md); never start the live app to check a change.
- Commit locally and report that the work is ready; push only when the owner asks to finish.
