# Contributing to Wega Mac Updater

Thanks for your interest in improving Wega. This guide covers how to build, test and
submit changes — and, importantly, the **one CI gate that trips up first-time
contributors**: the catalog signature check. Read [The catalog signature gate](#the-catalog-signature-gate)
before you touch `app-catalog.json`.

If you are a **user** looking for how to install and use the app, see the
[User Guide](USER_GUIDE.md) instead. To report a **security vulnerability**, follow
[`SECURITY.md`](SECURITY.md) — please do not open a public issue for that.

## Prerequisites

- **macOS 26.6 or newer** and **Xcode 27.2 / Swift 6 language mode** — the toolchain CI pins; Xcode 27.2
  itself requires macOS 26.6. The app still runs on macOS 26 (Tahoe) or newer.
  A Command Line Tools–only toolchain is not enough: SwiftLint needs a SourceKit that
  only the full Xcode provides, so `./scripts/check.sh` refuses to run without it.
  Point `xcode-select` at Xcode, not CommandLineTools:

  ```bash
  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
  ```
- **[SwiftLint](https://github.com/realm/SwiftLint)** — `brew install swiftlint` locally. CI pins the version in `SWIFTLINT_VERSION` (`.github/workflows/build.yml`); if `--strict` disagrees between your machine and CI, match that version.
- **Homebrew** and **`mas`** are optional at build time but useful for exercising the app.

## Build and test

```bash
swift build                 # compile app + helper + core
swift test                  # run the full unit-test suite
swiftlint lint --strict     # zero violations (warnings fail too)
```

Before opening a pull request, run the full local quality gate — the build, test and lint
gates CI enforces, plus the shell guard tests. CI also checks the package, the catalog
signature and Markdown links (see [Continuous integration](#continuous-integration)):

```bash
./scripts/check.sh
```

`scripts/check.sh` runs, in order: the `sign-catalog.sh` in-repo-key guard, the `merge.sh`
guard-rail tests, the source-path guard, the `clean.sh` guard, the artifact-gate guard
(`verify-bundle.sh` still recognises a Developer ID, and therefore still enforces
notarization), the catalog-envelope guard (the signature covers the payload, not the
wrapper), the coverage-bundle guard (the SonarQube coverage step resolves a test
bundle covering the app target under both SwiftPM build-system layouts), the `release.sh`
guard, the release-signing guard, the wall-clock-suites guard (below), the sign-retry guard
(a Developer ID signature is retried after a timestamp-server timeout), then
`swift build`, `swift test` — the wall-clock suites
serially, then the rest — and `swiftlint lint --strict`. If your machine has no full Xcode toolchain,
`check.sh` stops after the guards and tells you so — push the branch and open a pull request
to let CI run the build/test/lint jobs.

The source-path guard is the one that needs explaining: `swift build`, `swift test` and
SwiftLint only ever look at Swift code, so a shell script or a CI workflow that reads a
source file *by path* is invisible to all three. Moving that file between modules then
leaves a dangling reference the whole gate still reports as green — which is exactly how
packaging broke once a module boundary moved. The guard checks that every
`Sources/**.swift` path hard-coded in `scripts/` or `.github/` still resolves.

### Test framework

**New tests are written in Swift Testing** (`@Test` / `@Suite`). The suite currently holds
both frameworks, and the migration is incremental: move an XCTest file over when you are
already changing it, never as a separate sweep.

XCTest stays where its features have no Swift Testing equivalent — `XCTWaiter` and the
tests that spawn and wait on a real process, for example
`Tests/MacUpdaterUITests/ScanControlLayoutTests.swift`. Those are a deliberate exception,
not leftovers, so do not "finish the migration" by rewriting them.

### Tests with a wall-clock limit

A suite that holds a real process or the async runtime to a wall-clock limit
(`#expect(elapsed < …)`) must be listed in `scripts/timing-sensitive-suites.sh`. So must a
suite that runs `OllamaModelTransport` or `UVToolRegistryTransport`, whose sessions time out
after a few seconds even when the answer only waits for a free thread. Run in
parallel with the rest of the suite, those limits failed on a loaded runner — a different
test each time, on unchanged code. CI and `scripts/check.sh` therefore run the listed suites
first, alone and with `--no-parallel`, and skip them in the main run;
`scripts/test-timing-suites-guard.sh` fails when such a suite is missing from the list.
Do not raise a limit to make a test pass on a busy machine.

The main run starts at most 16 tests at a time
(`--experimental-maximum-parallelization-width`). Without that limit Swift Testing starts
every test at once, and each wait inside a test queues behind all the others.

### Isolated `UserDefaults`

A test that needs its own defaults domain takes it from `TestDefaults.isolated(_:)`
(`Tests/WegaTestSupport`), never from `UserDefaults(suiteName:)` directly:

```swift
let (defaults, teardown) = TestDefaults.isolated("my-feature")
defer { teardown() }
```

`TestDefaults` returns an in-memory test double for injected settings stores. Each fixture
owns its values, validates and copies property-list inputs, and uses Foundation's typed
getters for conversions. Teardown clears that fixture immediately. Normal value writes
never reach `cfprefsd`, so the daemon cannot recreate a test plist after the process exits.

The double covers value reads/writes, URL conversion, removal and dictionary snapshots.
It is not a fixture for registration domains, persistent-domain APIs, cross-process
persistence or KVO; tests for those behaviors need a real `UserDefaults` fixture.
Existing store-reload tests reuse the same defaults instance.

For compatibility, the first fixture in a process still removes legacy `wega.tests.*.plist`
files older than ten minutes. To remove old files manually, when no Wega tests are running:

```bash
find "$HOME/Library/Preferences" -maxdepth 1 -type f -name 'wega.tests.*.plist' -print -delete
```

`ArchitectureReviewRegressionTests` fails the build if any test under `Tests/` builds a
suite by hand.

### Forcing a UI language

A test that needs Polish or English text wraps the code under test in `withLanguage(_:_:)`
(`Tests/MacUpdaterUITests/WithLanguage.swift`) and never assigns `LocalizedStrings.current`:

```swift
withLanguage(.en) {
    #expect(presentation(total: 2).headline == "2 updates")
}
```

Swift Testing runs suites in parallel in one process. The helper binds the language to the
test's own task and the child tasks it starts, so a test comparing translated strings in
another suite keeps seeing the default, Polish. Writes made inside the block, such as
`LocalizationManager`'s, stay inside it too. Code that leaves the task (`Task.detached`, a GCD
callback) sees the process-wide language instead. `LanguageScopeTests` fails if any test under
`Tests/` assigns `LocalizedStrings.current` directly.

## Making a change

- **Branch** from the latest `main` and keep the change focused.
- **Commits** follow [Conventional Commits](https://www.conventionalcommits.org/) —
  `feat:`, `fix:`, `refactor:`, `docs:`, `test:`, `chore:` — matching the existing
  history and the `CHANGELOG.md` convention.
- **Changelog**: add user-visible changes under the `[Unreleased]` section of
  [`CHANGELOG.md`](CHANGELOG.md).
- **Version**: never hard-code a version string, and never bump it by hand. The version
  lives in exactly one place, `AppMetadata.version`
  (`Sources/WegaHelperKit/AppMetadata.swift`); the release workflow refuses a tag that
  disagrees with it. Releases are cut with `./scripts/release.sh` — see
  [`RELEASING.md`](RELEASING.md).
- **Tests**: cover new behaviour. Coverage is measured on `Sources/`, minus the files
  listed in `sonar.coverage.exclusions` (`sonar-project.properties`),
  and SonarCloud's gate expects ≥ 80% coverage on new code there. Keep logic testable by
  putting it in Core (pure, no SwiftUI) rather than in the View layer.
- **User-facing strings**: Wega is bilingual. Every `tr("…")` / `trf("…")` /
  `trp("…")` key you add must have an English counterpart under
  `Sources/MacUpdaterCore/Localization/`: `tr` and `trf` keys in `Translations.en`
  (assembled in `Translations.swift` from per-feature sections), `trp` keys as plural forms
  in both languages in `Plurals.swift`. `LocalizationCompletenessTests` scans the
  app sources and **fails the test run** if a key is missing — not a silent Polish fallback.
- **Wega's tone**: Wega speaks in the first person. She jokes and chases her ball only in
  empty states, during scans and on success. On errors, a publisher change, a password
  prompt or a removal confirmation she speaks calmly (PL „Nie udało mi się zainstalować %@.
  Spróbuj jeszcze raz.”, EN “I couldn't install %@. Try again.”), and her ball waits while an
  error, an update run or a confirmation is open: a screen that adds one reports it with
  `.wegaAttention(…)` (`WegaAttention.swift`). `.danger` and `.warning` texts never contain
  „Ups” or „Hau”; `WegaToneTests` guards it.
- **Never commit secrets.** `*.pem` files are git-ignored; the Ed25519 catalog signing
  key must live outside the repository (see below).

## Continuous integration

Every pull request to `main` runs the jobs below. Unless the table names another file, a job is defined in the **reusable workflow** [`.github/workflows/build.yml`](.github/workflows/build.yml), invoked by [`.github/workflows/ci.yml`](.github/workflows/ci.yml). The release pipeline (`release.yml`) `uses:` the same reusable workflow, on the same `xcode-27` runner and pinned Xcode 27.2 and SwiftLint toolchain. The publishing job repeats the Xcode pin in `release.yml`. Keep it aligned with the four selections in `build.yml`.

| Job | What it checks |
| --- | --- |
| **Build & Test** | `swift build --build-tests` + `swift test`, with coverage: the wall-clock suites serially first, then the rest; both runs feed the coverage report. Also runs the wall-clock-suites and coverage-bundle guards |
| **SwiftLint** | `swiftlint lint --strict` (warnings fail), the exact `SWIFTLINT_VERSION` pin |
| **Package slice** | compiles the release binaries for arm64 and x86_64, one runner each, in parallel (`BUILD_PHASE=compile scripts/build-pkg.sh`) |
| **Package** | `scripts/build-pkg.sh` assembles a universal `.pkg` from the two slices (`BUILD_PHASE=assemble`), then `scripts/verify-bundle.sh` gates bundle layout, helper signature and required resources (notarization/stapling on signed release builds). Also runs the artifact-gate guard and `scripts/test-app-launches.sh` (the packaged app reads its own resources) |
| **Catalog signature** | verifies the catalog's Ed25519 signature, in whichever shape it ships, and runs the in-repo-key and catalog-envelope guards — see below |
| **CodeQL** | workflow files on every pull request and push to `main`; Swift weekly and on manual dispatch only; defined in `codeql.yml` |
| **Verify Markdown links** | relative links in tracked Markdown files resolve; defined in `ci.yml` |
| **SonarCloud** | static analysis + coverage gate (skipped until `SONAR_TOKEN` is set); defined in `ci.yml` |
| **Weakened tests** | a warning, never a failure, about tests the pull request removes, changes or disables; defined in `test-weakening.yml` |

### Dependency update proposals

[Renovate configuration](.github/renovate.json) prepares weekly reviewed pull requests
for SHA-pinned GitHub Actions and the exact SwiftLint version in the reusable workflow,
with at most three concurrent PRs, no automerge and no independent vulnerability-fix
queue. GitHub's existing security alerts remain available for manual review. Xcode,
the runner image and the organization-owned Platform workflow stay manually managed.
The repository owner activates the Renovate GitHub App separately if desired; the
configuration does not grant permissions or run the bot by itself.

## The catalog signature gate

**This is the gate that will fail a first-time contributor who edits the app catalog —
and it is working as designed.** Here is why, and what to do about it.

### What the catalog is

`Sources/MacUpdaterCore/Resources/app-catalog.json` maps each supported app to how Wega
updates it (GitHub repos, JetBrains IDE codes, Synology identifiers, Sparkle feed
overrides…). Wega can refresh this catalog **over the air** without shipping a new
build, by fetching a newer `app-catalog.json` from `raw.githubusercontent`. To stop a
tampered catalog from redirecting update sources, the catalog carries an **Ed25519
signature**, and the app verifies it before trusting an overlay (`CatalogSignature`,
fail-closed).

That signature ships in one of two shapes, and Wega, `sign-catalog.sh` and
`verify-catalog.sh` all handle both:

- the **signed envelope** — payload and signature in a single document. This is the
  format the repository publishes today; see
  [The envelope](#the-envelope-one-document-instead-of-two-sec-07) below;
- the **detached pair** — a flat `app-catalog.json` next to `app-catalog.json.sig`. This
  is the legacy shape: still accepted, no longer what ships.

The detached pair is what motivated the envelope. `raw.githubusercontent` caches the JSON
and the `.sig` as **two separate entries**, so a client can fetch a fresh catalog next to
a stale signature; with two files the only place their consistency can be enforced is the
commit — which is what the CI gate does. One document cannot skew against itself.

### What the gate does

The **Catalog signature** job (the `catalog-signature:` job in the reusable
`.github/workflows/build.yml`) runs on every pull request to `main` and every push to `main`. It:

1. runs `scripts/test-sign-catalog-guard.sh` — a regression test proving
   `sign-catalog.sh` refuses a private key that lives inside the repository (SEC-06);
2. runs `scripts/verify-catalog.sh`, which checks the catalog's signature against the
   **public** key committed in `Sources/MacUpdaterCore/Security/CatalogSignature.swift`.
   It detects the shape itself: for an envelope it verifies the embedded signature over
   the exact payload bytes the app decodes; for a flat catalog it verifies the detached
   `app-catalog.json.sig` against the file; and
3. runs `scripts/test-catalog-envelope-guard.sh`, which proves the envelope's signature
   covers the payload and that unwrapping is lossless (SEC-07).

Verification needs **no secret and no write access**: Ed25519 is deterministic, so
verifying with the public key proves exactly what re-signing would. The gate **goes red
the moment `app-catalog.json` changes without its signature being regenerated to match**
(exit 1). It is skipped (exit 3, reported as a neutral notice) only while the
committed public key is still the `REPLACE_ED25519_PUBKEY` placeholder — i.e. before
signing has been configured for the project.

### Why your PR can't regenerate the signature

Regenerating the catalog signature requires the **private** signing key, and by policy
(SEC-06) that key never enters the repository — `scripts/sign-catalog.sh` refuses any key
that resolves to a path inside the working tree, and the maintainer keeps it outside the
repo (e.g. `~/.secrets/wega-catalog.pem`). **Only a maintainer can produce a valid
signature.** So if your pull request edits `app-catalog.json`, the **Catalog signature**
gate will fail on your branch — not because your change is wrong, but because the
matching signature can only be regenerated by someone holding the maintainer's key. This
is expected; it is not a defect in your PR.

### How to contribute a catalog change

The published catalog is an envelope, so its payload is base64 rather than editable JSON.
Unwrap it first — this needs no key:

```bash
./scripts/sign-catalog.sh --unwrap
```

Your branch then carries the catalog in flat form. That is expected and not a regression of
the envelope: the maintainer who re-signs your change publishes it as an envelope again.

Then pick whichever fits:

1. **Ask for the app to be added (no CI friction).** Open an issue requesting the
   catalog entry. Wega even builds this for you: in the **Inventory** window, an app Wega
   has no known way to update shows a **report button** that opens a pre-filled
   "add update support" issue. A maintainer adds the entry and regenerates the signature
   in one commit.
2. **Open a pull request with the `app-catalog.json` change.** Expect the **Catalog
   signature** job to go red — say so in the PR description. A maintainer will re-sign
   with `scripts/sign-catalog.sh` and land the result **in the same commit as** your
   catalog change before the branch merges: for the envelope that is the single rewritten
   file, for the legacy detached pair the JSON and its `.sig` together. Do not attempt to
   hand-edit or fake a signature.

### For maintainers

Unwrap the published envelope, edit the flat JSON, then re-sign it as an envelope:

```bash
./scripts/sign-catalog.sh --unwrap
```

```bash
WEGA_CATALOG_KEY=~/.secrets/wega-catalog.pem ./scripts/sign-catalog.sh --envelope --bump
```

```bash
./scripts/verify-catalog.sh
```

```bash
git add -A Sources/MacUpdaterCore/Resources/
```

`--bump` raises `generation`, which belongs in **every** publication. `--envelope` is what
keeps the catalog in the shipped shape: without it `sign-catalog.sh` writes the legacy
detached pair instead, and then `app-catalog.json` and `app-catalog.json.sig` must land in
a single commit together.

### The envelope: one document instead of two (SEC-07)

The detached two-file layout has a flaw no amount of care at signing time removes — the JSON and
the `.sig` are separate CDN entries, so a client can still fetch a fresh catalog beside a
cached signature and see a mismatch that is indistinguishable from tampering. The
**envelope** carries the payload and its signature in one document, and one document
cannot skew against itself:

```json
{ "wegaCatalogEnvelope": 1, "payload": "<base64 of the catalog JSON>", "signature": "<base64 Ed25519 over those bytes>" }
```

The envelope's own fields are untrusted. Everything a decision rests on — `schemaVersion`
and the monotonic `generation` that makes a replay detectable — lives **inside** the
payload, which is exactly what the signature covers.

This repository has made that switch: `app-catalog.json` is an envelope, and the detached
`app-catalog.json.sig` no longer exists here. Wega reads both formats, so the legacy shape
keeps working — but the envelope is the published one, and re-signing keeps it that way:

```bash
WEGA_CATALOG_KEY=~/.secrets/wega-catalog.pem ./scripts/sign-catalog.sh --envelope
```

That rewrites `app-catalog.json` as an envelope and deletes any now-meaningless `.sig`.
To edit the catalog by hand, unwrap it first (no key needed), edit, then re-sign:

```bash
./scripts/sign-catalog.sh --unwrap
```

Bump `"generation"` in the catalog on every publication. Wega remembers the highest
generation it has accepted and refuses anything lower, which is what stops an old but
perfectly-signed catalog from being replayed at a client forever. `verify-catalog.sh`
checks either format, and `scripts/test-catalog-envelope-guard.sh` (part of `check.sh`
and CI) proves the signature covers the payload rather than the wrapper.

## Integrating a branch

Merges into `main` go through `./scripts/merge.sh <branch> "<merge message>"`, which
fetches `origin/main`, rehearses the merge, commits the `--no-ff` merge, runs the quality
gate on the merged result, and only then removes the branch and its worktree. A red gate
leaves the merge commit and the branch in place. See "Integrating a feature branch" in
[`docs/building.md`](docs/building.md) for details.

## Planning and documentation

The maintainer keeps project proposals, plans, and the backlog in the project’s private Notion space.
Keep maintained guides in Git. The ignored `docs/concepts/` directory holds local review material and
evidence. Retain the execution files an ongoing workflow needs to resume.
