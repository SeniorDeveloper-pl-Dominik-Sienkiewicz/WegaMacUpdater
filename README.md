# Wega Mac Updater

**Designed and maintained by [Dominik Sienkiewicz](https://www.linkedin.com/in/dominik-sienkiewicz/), built with AI coding agents:** I set the architecture, write the specifications, define the quality gates enforced in CI and review every change.

Native macOS app that keeps every application on your Mac up to date — Homebrew casks, Mac App Store, JetBrains IDEs, GitHub Releases, and Sparkle apps — from a single window. Daily use never needs a terminal; on Apple Silicon, Homebrew itself can be installed from inside Wega via its signed `.pkg` installer (Terminal remains a fallback on Intel or on demand), leaving Touch ID for `sudo` without the optional Wega helper as the one setup step that uses Terminal.

![Swift](https://img.shields.io/badge/Swift-6.0-orange?style=for-the-badge&logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-macOS_26%2B-blue?style=for-the-badge&logo=apple&logoColor=white)
![Homebrew](https://img.shields.io/badge/Homebrew-optional-FBB040?style=for-the-badge&logo=homebrew&logoColor=white)
![Architecture](https://img.shields.io/badge/Architecture-SPM_Modules-purple?style=for-the-badge)

[![CI](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/WegaMacUpdater/actions/workflows/ci.yml/badge.svg)](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/WegaMacUpdater/actions/workflows/ci.yml)

![The Updates screen in dark mode after a scan: scan status above the version columns and the selected updates in a fixed queue below](docs/assets/updates-window.png)

*Updates and the open inspector in Polish, shown in dark mode with demonstration data.*

## Get started

- [Install Wega and run your first scan](USER_GUIDE.md#1-installation). macOS 26+ runs on Apple silicon and Intel. Homebrew is optional.
- [Explore features](docs/features.md), [learn how updates work](docs/how-it-works.md), or [read the keyboard shortcuts](USER_GUIDE.md#keyboard-shortcuts).
- [Build and test](docs/building.md) and [contribute](CONTRIBUTING.md).
- [Read the releases](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/WegaMacUpdater/releases) or [report a vulnerability privately](SECURITY.md).

Review a plan before installation. It shows the source, version, available backup and
actions the installer will take. The [user guide](USER_GUIDE.md) covers update history,
undo, background checks, cleanup and troubleshooting.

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
    claudeCLI["claude CLI<br/>catalog refresh, plugin update"]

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
plugin check only reads `~/.claude`. Two `claude` commands change anything there, a catalog refresh and
a plugin update, and each runs only after you confirm it. The other AI Tools pages read local data until you
confirm an update of one skill, one `uv` tool or one Ollama model.

## How a scan works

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

## Integrations

| Service | Purpose | Interface |
|---|---|---|
| <img src="https://cdn.simpleicons.org/homebrew" alt="Homebrew" height="16"> Homebrew | Cask and formula updates | `brew` CLI and cask metadata API |
| <img src="https://cdn.simpleicons.org/appstore" alt="App Store" height="16"> Mac App Store | App Store updates | `mas` CLI and App Store handoff |
| <img src="https://cdn.simpleicons.org/npm" alt="npm" height="16"> npm | Global package updates | `npm` CLI |
| <img src="https://cdn.simpleicons.org/github/181717/ffffff" alt="GitHub" height="16"> GitHub | Releases and signed catalog | GitHub Releases API and raw catalog endpoint |
| <img src="https://cdn.simpleicons.org/jetbrains/000000/ffffff" alt="JetBrains" height="16"> JetBrains | IDE updates | Release API and Toolbox handoff |
| Sparkle and vendor feeds | Versions and vendor handoffs | HTTPS appcasts and [release API contracts](docs/architecture/release-api-contracts.md) |
| Claude Code | Installed plugins, catalog versions and plugin updates | Local profile files and [confirmed `claude` commands](USER_GUIDE.md#claude-code-plugins) |
| Other AI tools | Skills, agent programs, Codex plugins, Gemini CLI extensions, editor extensions, MCP servers and Ollama models | [Local data and confirmed single updates](USER_GUIDE.md#other-ai-tools) |

## License

[MIT](LICENSE)
