# Wega Mac Updater

**Designed and maintained by [Dominik Sienkiewicz](https://www.linkedin.com/in/dominik-sienkiewicz/), built with AI coding agents:** I set the architecture, write the specifications, define the quality gates enforced in CI and review every change.

Native macOS app that keeps every application on your Mac up to date — Homebrew casks, Mac App Store, JetBrains IDEs, GitHub Releases, and Sparkle apps — from a single window. Daily use never needs a terminal; on Apple Silicon, Homebrew itself can be installed from inside Wega via its signed `.pkg` installer (Terminal remains a fallback on Intel or on demand), leaving Touch ID for `sudo` without the optional Wega helper as the one setup step that uses Terminal.

The five-step **Meet Wega** tutorial uses a practice queue and sample backups.
Start a scan from the last step or return to the window. Replay it from
**Help → Open tutorial**. **Help → Wega User Guide** opens the guide. Settings → General
offers Friendly and Professional message styles and System, Light and Dark appearances. Press **⌘K** to find a command in English
or Polish, including navigation, a scan and duplicate application review. Updates
and Inventory remember their table density, visible columns, widths and sorting separately.

The collapsible sidebar groups destinations under **Library**, **Management**,
**Automation** and **Diagnostics**. Source Status (⇧⌘0) shows which checks returned results and when.
The menu-bar panel identifies the latest result, follows live work and opens a pending
update directly. On smaller windows, opening the inspector temporarily makes room by
hiding the sidebar. The [keyboard shortcuts](USER_GUIDE.md#keyboard-shortcuts) keep their
original numbers.

Updates shows the last scan and its sources above a sortable list. Collapse groups or choose
**Needs attention** to review items that need a decision. A fixed queue below the list shows
the selection, undo coverage, plan and update button. The rows stay readable during
scans and updates. During a run the queue shows active installations, waiting items and
checks. The summary separates signature changes from successful installs and lets you
review a new plan for selected failures or skipped items. **History** groups the last 40 runs by local day and
distinguishes manual, background and external changes. An eligible app links to its own
backup. **Undo updates** (⌘4) lists the available restores for each app.

**Automation** groups Update Rules (⌘9) and Schedule (⌘0). Inspect which updates a rule
hides, undo the latest edit and review background install permissions separately.
The window, Settings and menu bar share one check interval.

Tool screens use a compact header with the primary action and relevant filters. Inventory
has an inspector for installed copies, while Cleanup and Uninstall review the selected
paths before changing files.
Wega's portrait — broad ears with rounded tips, dark brows and muzzle, a white chin — is the app icon and the animated mascot.

![Swift](https://img.shields.io/badge/Swift-6.0-orange?style=for-the-badge&logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-macOS_26%2B-blue?style=for-the-badge&logo=apple&logoColor=white)
![Homebrew](https://img.shields.io/badge/Homebrew-optional-FBB040?style=for-the-badge&logo=homebrew&logoColor=white)
![Architecture](https://img.shields.io/badge/Architecture-SPM_Modules-purple?style=for-the-badge)

[![CI](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/WegaMacUpdater/actions/workflows/ci.yml/badge.svg)](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/WegaMacUpdater/actions/workflows/ci.yml)

![The Updates screen in dark mode after a scan: scan status above the version columns and the selected updates in a fixed queue below](docs/assets/updates-window.png)

*Updates and the open inspector in Polish, shown in dark mode with demonstration data.*

## The Vision: one window, zero terminals

Package managers have proliferated — Homebrew casks, formulae, Mac App Store, Sparkle auto-updaters, JetBrains Toolbox, GitHub Releases. Each lives in a different UI or CLI. Wega centralises all of them: one native SwiftUI window that knows where every app came from and how to update it correctly. No `brew upgrade` in muscle memory, no App Store tab left open, no missed JetBrains IDE because Toolbox uses `auto_updates: true` and `brew outdated` never fires.

## Documentation

Wega's docs are split by audience. **Start with the one that matches what you want to do.**

| You want to | Read |
|---|---|
| Keep your Mac up to date | **[User Guide](USER_GUIDE.md)** — installation (the `.pkg` is recommended) → first scan → update → diagnostics |
| Know what the app actually does | [Features](docs/features.md) — every screen and every guard, in the order you meet them |
| Understand the pipeline | [How it works](docs/how-it-works.md) — scan → classify → check → compare → act |
| Read the module layout | [Architecture](docs/architecture.md) — module tree and the sudo/helper boundary |
| Build or test it | [Building and testing](docs/building.md) — requirements, commands, CI gates, versioning |
| Ship a release | [Distribution](docs/distribution.md) — cutting a release and how the app self-updates |
| Contribute code | [CONTRIBUTING.md](CONTRIBUTING.md) — build/test setup, CI gates, the catalog-signature gate |
| Report a vulnerability | [SECURITY.md](SECURITY.md) — the private disclosure channel; please don't use public issues |
| Cut a patch release | `./scripts/release.sh` shows the commits and Claude Code's draft. Review the notes and answer `Y` to publish. See [RELEASING.md](RELEASING.md). |

## Architecture

Wega is one Swift package that builds four executables and two libraries besides its test
targets ([`Package.swift`](Package.swift)). The app does its work in its own process and reaches the
rest of the Mac through package-manager command lines, HTTPS update sources and an optional
root helper over XPC. Everything it remembers stays in local files.

### What it is made of

Read it from the user to the right: every arrow names the interface it crosses and what
travels over it.

```mermaid
flowchart LR
    user["User"]
    app["WegaMacUpdater<br/>SwiftUI window, menu bar agent"]
    core["MacUpdaterCore<br/>scanner, checkers,<br/>planner, journal"]
    net["Update sources, HTTPS<br/>vendor feeds, Sparkle appcasts,<br/>GitHub, formulae.brew.sh"]
    brew["Homebrew<br/>brew CLI"]
    sudo["WegaSudoShim, WegaAskpass<br/>sudo with a password dialog"]
    pms["mas and npm CLIs"]
    helper["WegaPrivilegedHelper<br/>launchd daemon, root, optional"]
    apps[("Installed apps<br/>/Applications, ~/Applications, JDKs")]
    updaters["Vendor updaters<br/>the app itself, Toolbox,<br/>Creative Cloud, MAU"]
    support[("Application Support<br/>last scan, operation journal,<br/>rollback clones")]
    claude[("Claude Code files<br/>~/.claude: plugins, catalogs, settings")]
    claudeCLI["claude CLI<br/>plugin marketplace update"]

    user -->|"Scan, Update, Cleanup"| app
    app -->|"Swift calls"| core
    core -->|"HTTPS: newest versions, signed catalog"| net
    core -->|"Process: outdated, upgrade --cask"| brew
    brew -->|"sudo-shim on PATH, SUDO_ASKPASS"| sudo
    core -->|"Process: outdated, upgrade, install -g"| pms
    core -->|"XPC: bundle swap, .pkg, Touch ID"| helper
    core -->|"reads Info.plist, receipts; clones bundles"| apps
    helper -->|"writes as root"| apps
    core <-->|"JSON files"| support
    app --->|"LaunchServices: open"| updaters
    core -->|"reads JSON and catalog files, read-only"| claude
    core -->|"Process: one catalog refresh, after a confirmed click"| claudeCLI
```

The privileged helper is registered only when the user turns it on in Settings. Without it,
Wega still scans and runs Homebrew; the helper adds a root fallback for restoring a bundle,
a headless install of Wega's own `.pkg`, moving a root-owned app to the Trash and the Touch ID
setting for `sudo`. The shim and the password dialog are used only while Touch ID for `sudo`
is off. Logs and the JSONL diagnostic traces live in `~/Library/Logs/WegaMacUpdater/`. The Claude Code
plugin check only reads `~/.claude`; its one command is the catalog refresh that you confirm.

### How the code is split

The arrows are the target dependencies declared in `Package.swift`: the root helper links
only the small WegaHelperKit, never the HTTP clients and parsers in MacUpdaterCore.

```mermaid
flowchart TB
    app["WegaMacUpdater<br/>SwiftUI window and menu bar"]
    askpass["WegaAskpass<br/>password dialog for sudo -A"]
    shim["WegaSudoShim<br/>sudo wrapper on Homebrew's PATH"]
    core["MacUpdaterCore<br/>scanner, checkers, planner,<br/>brew, mas and npm clients"]
    kit["WegaHelperKit<br/>XPC contract, signature checks,<br/>PAM writer"]
    helper["WegaPrivilegedHelper<br/>launchd daemon, runs as root"]

    app --> core
    askpass --> core
    shim --> core
    core --> kit
    helper --> kit
```

## Integrations

Every external service and tool the production code calls. Vendor feeds are asked only when a
matching app is installed. The logos only identify the services.

| Service | Used for | Interface | Status |
|---|---|---|---|
| <img src="https://cdn.simpleicons.org/homebrew" alt="Homebrew" height="16"> Homebrew | Cask and formula versions, upgrades, adoption into Homebrew and cleanup | `brew` CLI: `update`, `outdated --json=v2 --greedy`, `upgrade --cask`; the cask database from `formulae.brew.sh/api/cask.json` | Optional; without Homebrew the cask source is absent |
| <img src="https://cdn.simpleicons.org/appstore" alt="App Store" height="16"> Mac App Store | App Store updates | `mas` CLI: `outdated`, `upgrade`, `list`, `version`; `mdls` reads each copy's App Store ID | When `mas` is installed; on macOS 27.4 and newer `mas` 7.0.0 or older cannot install, so Wega opens the App Store |
| <img src="https://cdn.simpleicons.org/npm" alt="npm" height="16"> npm | Outdated global packages and their upgrade | `npm` CLI: `outdated -g --json`, `install -g <pkg>@latest` | When `npm` is found through Homebrew, Volta, fnm, nvm or the login shell |
| <img src="https://cdn.simpleicons.org/github/181717/ffffff" alt="GitHub" height="16"> GitHub | Releases of catalog-mapped apps such as Bruno and UTM; Wega's own releases and release notes; the signed app catalog | REST `api.github.com/repos/{repo}/releases`; `app-catalog.json` from `raw.githubusercontent.com`, checked against its Ed25519 signature | On; the catalog refresh runs at every launch; a GitHub token in the Keychain is optional |
| <img src="https://cdn.simpleicons.org/jetbrains/000000/ffffff" alt="JetBrains" height="16"> JetBrains | Latest release of each installed JetBrains IDE; the update opens Toolbox | REST `data.services.jetbrains.com/products/releases` | For installed JetBrains IDEs |
| Sparkle appcasts | Newest version of any app that publishes a feed, including VLC | HTTPS appcast from the app's `SUFeedURL`, catalog or architecture-specific VideoLAN feeds | For apps with a usable HTTPS feed |
| <img src="https://cdn.simpleicons.org/brave" alt="Brave" height="16"> Brave Browser | Stable desktop releases, matched to the installed executable architecture | HTTPS `versions.brave.com` public release version endpoint | For supported stable Brave installations |
| <img src="https://cdn.simpleicons.org/googlechrome" alt="Google Chrome" height="16"> Google Chrome | Stable, Beta, Dev and Canary versions | REST `versionhistory.googleapis.com` | When Chrome is installed |
| <img src="https://cdn.simpleicons.org/googledrive" alt="Google Drive" height="16"> Google Drive | Drive for desktop version | Omaha v3 XML `POST tools.google.com/service/update2` | When Drive is installed |
| Antigravity | Version of Google's Antigravity IDE | REST update endpoint on `run.app` | When installed |
| <img src="https://cdn.simpleicons.org/mozilla/161616/ffffff" alt="Mozilla" height="16"> Mozilla | Firefox and Thunderbird versions per channel | REST `product-details.mozilla.org/1.0/*_versions.json` | When installed |
| Microsoft Edge | Published Stable, Beta and Dev macOS Universal packages, with manual vendor handoff | REST `edgeupdates.microsoft.com/api/products?view=enterprise` | For matching installed Edge channels |
| Microsoft AutoUpdate | Offers for Word, Excel, PowerPoint, Outlook and OneNote; the update hands off to MAU | `msupdate --list --format plist`, read-only | When MAU is installed |
| Adobe Creative Cloud | Versions of Creative Cloud apps | REST product catalog on `oobesaas.adobe.com`, once per scan | Only when Creative Cloud lists installed products |
| OpenAI ChatGPT and Codex | Desktop app versions | Sparkle appcasts on `persistent.oaistatic.com` and `updates.oaistatic.com`, the latter with a placeholder installation ID | When installed |
| <img src="https://cdn.simpleicons.org/postman" alt="Postman" height="16"> <img src="https://cdn.simpleicons.org/discord" alt="Discord" height="16"> <img src="https://cdn.simpleicons.org/signal" alt="Signal" height="16"> Postman, Discord, Signal | Versions of desktop apps that ship no Sparkle feed | Squirrel feeds on `dl.pstmn.io` and `discord.com/api/updates`; `latest-mac.yml` on `updates.signal.org` | When installed |
| <img src="https://cdn.simpleicons.org/obsidian" alt="Obsidian" height="16"> Obsidian | Version of the self-updated app package | `desktop-releases.json` on `raw.githubusercontent.com` | When installed |
| <img src="https://cdn.simpleicons.org/zedindustries" alt="Zed" height="16"> Zed | Stable and Preview versions | REST `cloud.zed.dev/releases` | When installed |
| Parallels | Parallels Desktop version | XML feed on `update.parallels.com` | When installed |
| <img src="https://cdn.simpleicons.org/synology" alt="Synology" height="16"> Synology | Synology Drive Client build | REST `synology.com/api/releaseNote/findChangeLog` | When installed |
| Claude Code | Plugins installed for you and the catalog copies they come from; a catalog refresh only after you confirm it | Reads `~/.claude` (`plugins/installed_plugins.json`, `plugins/known_marketplaces.json`, `settings.json` and the catalog folders) read-only; looks for `claude` at fixed paths without running it; runs `claude plugin marketplace update <name> --json` only for a confirmed refresh | When Claude Code is found on this Mac; without it the section is not shown unless you have turned its checks on |
| <img src="https://cdn.simpleicons.org/docker" alt="Docker" height="16"> Docker Desktop | Confirmed shutdown and restart around a Homebrew replacement | Docker's bundled CLI: `desktop stop`, `desktop start`, `info` | When Docker Desktop is installed; excluded from bulk and background updates |
| <img src="https://cdn.simpleicons.org/githubactions" alt="GitHub Actions" height="16"> GitHub Actions | CI on pushes and pull requests to `main`; releases on `v*` tags | Workflows in [`.github/workflows/`](.github/workflows/) | On |
| <img src="https://cdn.simpleicons.org/apple/000000/ffffff" alt="Apple" height="16"> Apple notary service | Notarizes and staples the `.pkg` and `.dmg` | `xcrun notarytool`, `xcrun stapler` in `release.yml` | When the Developer ID and notary secrets are set; otherwise the release is a prerelease |
| SonarCloud | Static analysis and coverage | `sonarqube-scan-action` in `ci.yml` | When the `SONAR_TOKEN` secret is set |

Every fixed URL comes from [`endpoints.json`](Sources/MacUpdaterCore/Resources/endpoints.json);
Sparkle feeds, release-notes links and the size probe of a cask's download use the URLs the
app or the cask names. A file at `~/Library/Application Support/WegaMacUpdater/endpoints.json`
can override the bundled URLs, but a templated URL must stay on https and on a host the
bundled file already uses, or the bundled value is kept. Nothing is uploaded on its own: crash diagnostics are opt-in and stay local,
**Export diagnostics** saves a ZIP where the user chooses, and a bug report opens a prefilled
e-mail or GitHub issue for the user to send.

## A scan and an update, end to end

### A scan

One window scan, from the button to the list: the package managers are asked one after
another, then the per-app vendor checks run in parallel.

```mermaid
sequenceDiagram
    autonumber
    actor User
    participant Store as ScanStore
    participant Brew as brew CLI
    participant PMs as mas and npm CLIs
    participant Scanner as ManualUpdateScanner
    participant Net as Update sources over HTTPS
    participant Disk as Application Support

    User->>Store: start a scan
    Store->>Brew: brew update, under the write lease
    Note over Store: a read lease covers the rest of the scan
    Store->>Brew: brew outdated --json=v2 --greedy
    Store->>PMs: mas outdated, then npm outdated -g --json
    Store->>Scanner: scanReport
    Scanner->>Net: formulae.brew.sh cask database
    Note over Scanner: ApplicationScanner reads every Info.plist,<br/>AppOrigin tags each app as brew, App Store or manual
    Scanner->>Net: vendor checks for installed apps, up to 12 at once
    Net-->>Scanner: newest versions
    Scanner-->>Store: offers and installation evidence
    Note over Store: UpdatePlanner merges the offers per installation<br/>and applies the update policies
    Store->>Disk: last-scan.json
    Store-->>User: Updates list and band count
```

The scan at launch skips `brew update` while Homebrew's catalog is still fresh, and the
menu-bar check never runs it.

### Updating a Homebrew cask

What happens between **Update** and the result for an app installed as a cask: the journal
is written before anything changes, and a failed check puts the previous copy back.

```mermaid
sequenceDiagram
    autonumber
    actor User
    participant Store as ScanStore
    participant Journal as UpdateOperationStore
    participant Guard as CaskRollbackGuard
    participant Brew as brew CLI
    participant Sudo as WegaSudoShim and WegaAskpass
    participant Helper as WegaPrivilegedHelper

    User->>Store: Update in the queue, then Update selected
    Note over Store: write lease, upgrade mutex,<br/>download preflight, publisher veto
    Store->>Journal: recordPlanned, requirePersisted
    Store->>Guard: snapshot
    Guard->>Journal: clonefile copy of each app, recordSnapshotted
    Store->>Journal: recordInstalling, requirePersisted
    Store->>Brew: brew upgrade --cask -- token
    opt the cask needs an administrator password
        Brew->>Sudo: sudo -A from the shim, password dialog
    end
    Store->>Guard: verify
    Note over Guard: Gatekeeper, publisher Team ID,<br/>version arrived, launch test when supported
    alt every check passes
        Guard->>Journal: verified, committed
    else the version did not change
        Guard->>Journal: aborted
    else a check fails
        Guard->>Guard: restore the snapshot
        opt the restore fails and the helper is enabled
            Guard->>Helper: XPC replaceBundle
        end
        Guard->>Journal: rolledBack
    end
    Store->>Store: verify results with a quiet rescan
    Store-->>User: pending updates and expandable run results
```

Up to three casks upgrade at once; a cask that may ask for an administrator password, or
whose artifacts are unknown, runs in a serial lane. A cask that installs no app bundle, such
as a `.pkg` cask, gets no snapshot and no checks. If a snapshot cannot be made, no cask in
that run is upgraded and the update is reported as postponed.

### The phases of one update

Each app in a run moves through these phases in its operation's `operation.json`
([`UpdateOperationJournal.swift`](Sources/MacUpdaterCore/Updates/UpdateOperationJournal.swift)); only
`committed`, `rolledBack` and `aborted` are final.

```mermaid
stateDiagram-v2
    [*] --> planned: journal written before any change
    planned --> snapshotted: clone of the app saved
    snapshotted --> installing: brew is about to run
    installing --> verified: every check passed
    verified --> committed
    installing --> rolledBack: a check failed, snapshot restored
    installing --> aborted: version unchanged, or the app's own updater replaced it
    planned --> aborted: run stopped before brew
    snapshotted --> aborted: run stopped before brew
    committed --> rolledBack: the user chose Undo update
    committed --> [*]
    rolledBack --> [*]
    aborted --> [*]
```

A crash leaves an item in an unfinished phase, and the next launch settles it: `planned` and
`snapshotted` become `aborted`, `verified` becomes `committed`, and an `installing` item is
checked on disk. An unchanged version is aborted, a new version gets the same checks again,
and a missing app gets its snapshot back. A failed restore leaves the item in `installing`.
Committed snapshots are kept for seven days, which is how long **Undo update** stays possible.

## How a release reaches a Mac

A maintainer reviews the release notes before publishing the tag. Only a signed and
notarized build becomes a stable release that Wega offers as a self-update.

```mermaid
flowchart LR
    tag["release.sh<br/>review notes, confirm, tag"]
    claude["Claude Code CLI"]
    ci["GitHub Actions<br/>build.yml gate, then release.yml"]
    notary["Apple notary service"]
    rel[("GitHub Release<br/>WegaMacUpdater.pkg and .dmg")]
    wega["Wega on a Mac<br/>WegaSelfUpdateChecker"]
    helper["WegaPrivilegedHelper<br/>root"]
    user["User"]

    tag -->|"commit subjects and bodies"| claude
    claude -->|"proposed release notes"| tag
    tag -->|"atomic push of main and the v* tag"| ci
    ci <-->|"notarytool submit, stapler staple"| notary
    ci -->|"gh release create; prerelease unless signed and notarized"| rel
    user -->|"downloads .pkg or .dmg"| rel
    wega -->|"REST: releases/latest, prereleases skipped"| rel
    wega -->|"XPC: verified .pkg when the helper is enabled"| helper
    helper -->|"installer -pkg, target /"| wega
```

Without the helper, Wega downloads the verified package and opens it for the user to
finish. The release steps and secrets are in [Distribution](docs/distribution.md) and
[RELEASING.md](RELEASING.md).

## What it updates

Homebrew casks, Mac App Store apps, JetBrains IDEs, GitHub Releases, Sparkle apps and
Microsoft AutoUpdate share one list, with npm globals as a third package manager.
Open the queue in the inspector or review it before installation. The confirmation sheet lists
versions, download sizes, backup coverage, vendor steps and expandable commands. Remove an item to
recalculate the plan. A change to the selected installations or their sources requires a fresh review.
Homebrew repairs and takeovers require individual selection. Supported cask replacements can
restore the previous bundle when replacement fails.
For Homebrew apps the plan estimates space for downloads, unpacking, backups and the
configured margin. It marks estimated sizes and lists simultaneous disk, network,
thermal and battery restrictions. Wega checks live conditions again at execution.
When a Homebrew update needs more disk space, Wega shows the shortfall and opens Cleanup
on request. **Check space again** compares the newly available space with that
update's requirement. **Back to Updates** returns to the previous list so you can retry the queue.
Vendor handoffs open the owning updater. For a known bundle target, scan completion requires the on-disk version to reach that target. An outdated answer from any source keeps the handoff open. Details in
[Features](docs/features.md).

## Installation evidence and repair

Installer-based apps and Java runtimes are associated with Homebrew through exact
installation evidence: package receipts or literal application paths declared by the cask.
Ambiguous claims and duplicate installations do not inherit a package's update result.
When an installed package cask matches by name but its ownership is unverified, Inventory
shows **Homebrew association unconfirmed** with the candidate token. This note does not
mark the copy current or grant it a cask update action or policy alias.
JDKs remain in the scan report even when their source is unknown or Homebrew already
lists their update. These reporting associations do not extend app-bundle rollback to
installer packages or Java runtimes.

In **Cleanup → Tools**, choose **Check tools** to review additional copies and files left by updates.
Each result has its own card. **Show details** reveals locations and the evidence for that result.
When the order of two copies is uncertain, Wega can read the shell’s search path with your
confirmation and refresh the report.

Cleanup also offers two on-demand file reviews. **Old installers** finds `.dmg` and `.pkg`
files in a folder you choose. The folder summary shows their count and combined size.
Tick the files you want gone and clean them in one batch: the band's **Review and clean up** lists every ticked file before anything moves to the Trash. **Xcode cleanup** lists each project's build data and
shows release archives separately. Both views display file sizes and modification dates.
**Simulator runtimes** lists the platforms and versions reported by the selected Xcode
installation and opens Xcode for component management.

Cleanup lists distinct copies of an application by bundle identifier, path, and version.
From there you can review the copies and choose one to uninstall with its shared app data
preserved. Links to an existing copy count as part of that installation. The same
copy check applies in **Uninstall**. Build a selection across searches and review the
chosen installations before confirming. Wega keeps local profiles and settings by
default. The file report shows what reached the Trash, what was already absent and
what stayed on disk.

In the update plan, **Simulate without installing** groups selected items by risk
and planned rollback protection. Each group previews the package commands for a
separate run. The review explains version sources and keeps the original queue intact.

Select an Inventory row to inspect that installation, open its update or rule,
or review uninstallation. The inspector explains missing updates and shows the versions
reported by each source, including releases hidden by a rule. It flags conflicting
reports and explains match confidence for that copy. Source Status separates failed
checks, missing tools and absent reports. History summarizes recorded failures by
source and package name, keeping unconfirmed results and publisher alerts separate.
The **Update diagnostics center** in History highlights issues seen in at least
two of the last 40 runs and saves an anonymous text file of counts on request.
History links failures to Logs, where Wega labels the
general filter if it cannot identify the exact operation and package.

In Inventory, choose **Size** from the **Sort** menu to measure installations and list the largest first.
Click a result for the bundle, cache and application support breakdown. **Change** in the same
menu ranks their growth since the previous local measurement. Change details identify the
largest growing measured component, including ties, when the measurements are comparable.
Inventory also compares bundle sizes across consecutive measurements of the same
installation when the observed numeric version increased.
Refresh Inventory while viewing sizes to take another measurement.
**App disk usage** in Inventory and **Cleanup → Tools** shows the measured total,
cache and user data subtotals, and how many results were incomplete or bundle-only.
The summary uses the whole inventory and provides no removal controls.
The **Large and last opened 90+ days ago** filter combines sizes with Spotlight's
last-opened date and offers an uninstall review for the selected copy.

Cask repair checks version and build changes before recording success. Homebrew and
Discord's own updater can both act on the same bundle. Wega verifies Discord Stable on
disk because an unattended launch can trigger a downgrade. When another app has a
Squirrel/ShipIt update that Wega cannot confirm it withdrew, the launch test leaves the
app running. Details are in [Features](docs/features.md).

## Vendor and App Store update sources

App Store checks identify each installed copy by its exact-path Spotlight App Store ID,
validated against `mas list` and the installed version. Only successful, complete queries
can confirm a current or outdated copy; missing identities and duplicate copies stay unconfirmed.

When you confirm an update, Wega opens the App Store for apps with a Safari app extension,
web extension or content blocker. It checks the plug-ins of the identified copy. A store
title ending in **for Safari** also qualifies when Spotlight cannot identify the app.
Only the remaining eligible IDs go to `mas upgrade`. Opening a product page never counts
as installing an update.

Vendor feeds run even when Homebrew tracks an app. Comparable offers for the same verified
installation appear once, using the newer version and its update action. Raw source evidence
is retained; incomparable versions and Obsidian's separate package updates remain distinct.
When Sparkle and a vendor feed report different targets, Wega compares compatible version
fields and schemes, then uses source priority for ties or incomparable offers. A bare build
number cannot replace a cask release. A vendor build of the release a cask names counts as
that release. A cask build the vendor does not state stays incomparable. The same reconciliation controls background update candidates.
Apps already listed by `brew outdated` skip the redundant cask-version lookup while keeping
their independent vendor checks. Missing versions for other cask candidates remain visible
as incomplete checks.
Google Gemini is matched by its bundle identifier to Homebrew's `google-gemini` cask.

WARP and Logi Options+ updates use the vendor's application instead of bulk or background
Homebrew installation. Inventory also recognizes Bitdefender Antivirus for Mac and shows
its installed product version/build separately from the unverified freshness of the product
and threat signatures. WARP's vendor handoff leaves organizational rollout policy in control.

Vendor-installed Word, Excel, PowerPoint, Outlook and OneNote use a read-only Microsoft
AutoUpdate listing and an explicit MAU handoff. App Store copies retain their App Store route.
Only recognized, newer version offers create update rows; an empty or unknown listing never
certifies a particular copy as current. Wega does not install Office through `msupdate`.

Manually installed Firefox and Thunderbird use Mozilla's channel-specific releases. Wega
reads each bundle's channel metadata and keeps Release, ESR and Beta separate, including
overlapping ESR branches. Unknown channels do not inherit a stable-release result. Beta
copies exposing only a base version without the `bN` sequence remain unconfirmed.
Firefox and Thunderbird update actions open the installed app's own updater. Edge compares
published macOS Universal packages for Stable, Beta and Dev, opening Microsoft’s package
page for a manual update. Its release feed does not indicate individual rollout eligibility.
Bruno and UTM use their official GitHub releases without requiring a Homebrew installation.
Bruno opens its own updater with a release-page fallback; UTM requires a macOS release
asset and opens the official releases list, while App Store copies retain the App Store route. Zed checks Stable and Preview
separately and opens the installed app's updater. Cask channel checks also guard migration candidates
and inherited update policies. Opening an updater alone never confirms
that the installed version changed.

## Claude Code plugins

Wega lists the Claude Code plugins installed for you and shows which have a newer version in the catalog
copy saved on this Mac. The **AI Tools** section (⇧⌘9) reads Claude Code's files under `~/.claude` and
installs, updates, enables, disables and removes nothing. Its one command is a catalog refresh,
`claude plugin marketplace update <name> --json`, which starts only after you click **Refresh catalog…**
and confirm. The comparison uses the catalog copy on this Mac, so an old copy can hide a newer version
until it is refreshed. Quitting Wega does not stop a refresh that is already running. The switch
**Check Claude Code plugins** in Settings → **Checking & Background** turns the checks and their counts
off. Without Claude Code the section is not shown unless you have turned its checks on, and the app's own
update counts never include plugins. Details are in [AI Tools](docs/features/ai-tools.md) and the
[Claude Code plugin contract](docs/architecture/claude-code-plugin-contract.md).

## Diagnostics

If Homebrew refuses to load a package definition while untapping, the brew log offers
trust for that exact cask or formula, with its command and persistent effect shown before
the click. Retrying untap is a separate action. Failed remedies remain available; only
a successful command dismisses its action. Wega never automatically trusts a whole tap
or forces removal to bypass this error. Unused taps are removed through separate actions,
so retrying a failed removal does not include a tap that was already removed.

Update operations keep local JSONL traces with a run identifier, stage events, subprocess
output and exits, HTTP attempts, and observed vendor-check results. **Export diagnostics**
includes these traces and a manifest of retention limits, incomplete runs and recording
failures in the existing redacted ZIP. It saves locally through a file picker; nothing is
uploaded. Traces are bounded to 8 MiB per run and retained for up to 14 days, 50 files or
64 MiB in total. They describe what Wega observed, including an interrupted operation;
they do not establish why a vendor's own updater crashed. See
[Diagnostics & troubleshooting](USER_GUIDE.md#4-diagnostics--troubleshooting).

## Docker Desktop updates

Docker Desktop has a separate supervised update flow. The default action opens its own
updater; Homebrew remains an explicit alternative with confirmation. Docker is excluded
from bulk and background upgrades, including previously saved background consent.
Before a Homebrew replacement or rollback, Wega requires confirmed shutdown through
Docker's bundled CLI. It does not force-kill Docker or reset its settings.

An explicit restart checks the local engine with a bounded wait; installing the package
alone never proves engine readiness. Rollback covers only the application bundle, not
settings, VM disks, images, containers or volumes. Docker is excluded from automatic
launch/quit smoke checks, including aliases and renamed bundles. See
[Docker Desktop](USER_GUIDE.md#docker-desktop) and the focused checks in
[Building and testing](docs/building.md).

## Requirements

macOS 26+, Apple silicon or Intel. Homebrew is optional — without it the cask source is simply
absent and the other sources keep working. Full list in [Building and testing](docs/building.md).

## Testing

Tests cover Core policies and app orchestration. Tap-remedy, foreground-diagnostics and
Docker mutation checks run in sequential XCTest suites, separately from Swift Testing migration checks
that share the update mutex. Source guards also check the protected reinstall call chain,
the smoke-test opt-out before launch, generic restart detection, publisher-veto reporting
before mutation, and token-aware manual rollback before journaling and version pinning.
Signature tests sign a throwaway bundle ad hoc with a borrowed Team ID and check that the
post-upgrade publisher read finds no Team ID in it and that **Trust the New Signature** refuses it;
one test expects at least one of the three Developer ID apps in `/Applications` with the smallest
resource seal to keep its Team ID, and is skipped where none is installed.
The check of Wega's own code is tried on a clone of such an app with one byte flipped in the
slice this Mac does not run, then in a nested executable; both copies must be refused, the
untouched app must pass, and the tests are skipped where no universal app with nested code is installed.
A source test keeps the release gate on the same check: the requirements `scripts/verify-bundle.sh`
uses must equal the ones the app builds, and its codesign options must match the app's validation
flags. `scripts/test-verify-bundle-guard.sh` checks with stubbed tools that the gate refuses and names
a mis-signed app, askpass, sudo shim, `.dmg` or `.pkg` payload.
Standalone-source tests cover channel identity, Mozilla beta ordering, GitHub macOS assets,
unknown/error evidence and updater completion.
Scanner regression tests also cover already-listed casks, independent vendor results and
missing versions for candidates that still require a cask check.
Unit-test settings fixtures keep values in memory and clear them during teardown, avoiding
`wega.tests.*.plist` files in the user's preferences directory. They cover settings logic,
not persistence between processes; see [isolated defaults](CONTRIBUTING.md#isolated-userdefaults).
The operation coordinator tests synchronize against actual queued operations and reader
release events. [Dependency update proposals](CONTRIBUTING.md#dependency-update-proposals)
cover pinned GitHub Actions and SwiftLint. Commands and quality gates are documented in
[Building and testing](docs/building.md#build-and-test).

## License

[MIT](LICENSE)
