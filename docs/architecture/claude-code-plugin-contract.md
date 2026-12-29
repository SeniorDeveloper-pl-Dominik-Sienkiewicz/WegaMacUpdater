# Claude Code Plugin Contract

← [Architecture](../architecture.md)

Wega lists the plugins of a Claude Code profile from the files in `~/.claude` and compares each installed
plugin with the catalog it came from. For one action, a catalog refresh, it runs one CLI command. This page
records what was measured about those files and commands, which command Wega runs and how, and what was not
measured. The vendor release checkers have their own contract page, [release API contracts](release-api-contracts.md).

**Measured version:** Claude Code 2.1.358, measured on 2026-12-29 on macOS 27.4 (Darwin 27.4.0). The measurements
used isolated profiles with local fixture catalogs and a local Git server, and one refresh of the official catalog used the real network. Other versions, the managed scope and
other profile folders are not covered; see [Not measured](#not-measured).

Labels in Polish quotation marks, such as „Nie ustalono”, are the Polish labels that the app shows; the English
meaning is given once in the tables below. Quotations of English texts from the CLI use English quotation marks.

## Commands and their ratings

Every measured command has one rating:

- **Passive**: a read that writes nothing, contacts no address and runs no plugin hook. No command has this rating.
  The passive source is the files, which Wega reads itself.
- **On demand**: run only when a person asks for it.
- **Excluded**: not run by Wega in this stage.

| Command | Rating | What it writes | Addresses it contacts |
|---|---|---|---|
| `claude plugin marketplace update <name> --json` | On demand | The local copy of that one catalog and its date in `known_marketplaces.json`. The installs and the settings stay as they were. When `~/.claude.json` is missing, it creates that file, and a backup of it in `~/.claude/backups/`. | The source address of that catalog. Measured against a local Git server. For the official catalog, measured once on the real network, the address it contacted was not established (see Measured). |
| `claude plugin list --json` | Excluded | After a catalog refresh, the next list writes a full copy of each newer plugin version into `plugins/cache/<catalog>/<plugin>/<version>/`, plus an `.in_use` folder. Without a profile it creates `~/.claude/`, `~/.claude.json` and a backup file. Without the quiet environment (below) it writes a file into the profile's `telemetry/` folder. | None under the quiet environment. Without it, `api.anthropic.com`. |
| `claude plugin list --json --available` | Excluded | Not measured separately from the plain list. Excluded because it is the same list command, which writes into the plugin cache, and because it contacts addresses even under the quiet environment. | `storage.googleapis.com` and `api.anthropic.com`, also under the quiet environment. |
| `claude plugin marketplace update` without a name | Excluded | The copy and the date of every catalog. | The source address of each catalog. Not measured separately. |
| `claude plugin update`, `install`, `enable`, `disable` | Excluded | Changes the installs or the settings. `update` has no dry-run. | Not measured. |
| `claude plugin marketplace list --json` | Excluded | Not measured. Not needed: the list has no date of the last refresh and no `autoUpdate` field, and `known_marketplaces.json` has both. | Not measured. |
| `claude plugin details <name>` | Excluded | Not measured. Not needed: it prints text only, no JSON. | Not measured. |

Notes on the table:

- **Quiet environment.** The list measurements and Wega's refresh run with `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`,
  `DISABLE_TELEMETRY=1`, `DISABLE_ERROR_REPORTING=1` and `DISABLE_AUTOUPDATER=1`. Under these the built-in item
  `cc-plugin-telemetry@builtin` is missing from the list answer. Nothing else changed.
- **A rating was corrected.** The first measurement rated `list --json` passive under the quiet environment. A later
  measurement, made after a catalog refresh, found the cache writes described above, and the command is excluded.
- **`--available`** lists only plugins that are not installed, so it gives no candidate version for an installed one.
- **Hooks.** Neither the list nor the refresh ran a plugin hook. Starting a session did.
- **No update field.** The list has no field that says an update is available, also when the local catalog copy
  holds a newer version than the installed one (installed 1.9.0, catalog copy 1.10.0).

## Files that are read

Every path is below the profile folder `~/.claude`. The check reads the files below; the CLI command is used only for
a refresh. Reading runs away from the main thread and checks for cancellation between catalogs and between plugins.

| File | Fields read and used for | When it is missing or damaged |
|---|---|---|
| `plugins/installed_plugins.json` | The installs. The key is the identity `name@catalog`, split at its last `@`. Also `scope`, `version`, `gitCommitSha` (the revision) and `installPath` (the install folder, used while reading and then dropped). The file holds `version` 2 and a `plugins` object. Its dates are not used for the comparison. | Absent while Claude Code is found: zero plugins. Absent and Claude Code not found: „Nie znalazłam Claude Code”. Unreadable for lack of permission: „Nie mam dostępu do danych Claude Code”. Damaged (see the causes below): „Nie umiem odczytać danych Claude Code”. |
| `plugins/known_marketplaces.json` | The catalogs by name: `source` (kind `github`, `git` with `url`, or `directory`, with its `repo`, `url` or `path`), `installLocation` (the catalog folder), `lastUpdated` (the date of the copy) and the optional `autoUpdate`, the second source of the automatic update (see `settings.json`). | No catalogs: each plugin says its catalog is unknown. A damaged file leaves the plugins listed; the values that depend on it say „Nie ustalono” (not determined). When neither file states an automatic update, it says „Nie ustalono”: Claude Code applies a default that no file records, and Wega does not guess it. |
| `settings.json` | The enabled state of each plugin: `enabledPlugins`, looked up by `name@catalog`. The automatic update of each catalog: first `extraKnownMarketplaces.<catalog>.autoUpdate` in this file, then `autoUpdate` of the catalog in `known_marketplaces.json`. Only a true or false value counts. | Missing: the enabled state says „Nie ustalono”; automatic updates still come from `known_marketplaces.json` when that file states a value. Damaged: both say „Nie ustalono”, also when `known_marketplaces.json` has a value, because the damaged file could have overridden it. |
| `<catalog>/.claude-plugin/marketplace.json` | The catalog entries in `plugins[]`: `name`, `source`, and the optional `version`. The source is a relative path, or an object with `source` url, `git-subdir`, `github`, `npm`, `archive` or `command`, and the optional `ref` and `sha`. `metadata.pluginRoot` is only noticed (see Measured and Not measured). | „Uszkodzony katalog” (damaged catalog). |
| `<catalog>/<source>/.claude-plugin/plugin.json` | The `version` of a plugin that is kept inside its catalog. | Missing: the entry's own `version` is used. Damaged: no answer for that plugin (see How Wega compares an install with its catalog). |
| `<catalog>/.git/HEAD`, the ref that it names, `<catalog>/.git/packed-refs`, `<catalog>/.gcs-sha` | The revision of the whole catalog. For a Git catalog it is the hash that `HEAD` names, read from the loose ref or from `packed-refs`. The official catalog has no `.git`; its revision is the 40-character content of `.gcs-sha`. | No revision. |
| `<install>/.claude-plugin/plugin.json`, `<install>/skills`, `<install>/agents`, `<install>/hooks/hooks.json` | The counts in the details. Skills are the folders in `skills` that hold a `SKILL.md`. Agents are the files ending in `.md` directly in `agents`. Hook events are the event names under `hooks` in `hooks/hooks.json`. | A missing folder or file counts as 0, as long as the install folder can be read. A missing install folder, an install outside `~/.claude`, or a damaged manifest makes all three counts „Nie ustalono”. A missing manifest is allowed. A damaged `hooks/hooks.json` makes only the hook count „Nie ustalono”. A manifest that names its own place for skills, agents or hooks makes that one count „Nie ustalono”. When a plugin has several entries with different install folders, all three counts say „Nie ustalono”. |

The causes of a missing or damaged list, as the check reports them:

| Cause | Condition | What is shown | Number and previous result |
|---|---|---|---|
| No Claude Code | Neither the command nor the plugin list is found | „Nie znalazłam Claude Code” | No number; the previous result is removed |
| Zero plugins | The list is valid and holds no user install and no incomplete entry, or the list is absent while the command is found | „Nie masz jeszcze pluginów” (you have no plugins yet) | No number; the new, empty result replaces the previous one |
| No permission | Claude Code is found and the list or a folder above it cannot be opened for lack of permission | „Nie mam dostępu do danych Claude Code”, or the previous result marked as old | No number; the previous result is kept |
| Damaged data | The list is not a regular file, is larger than 16 MB, is not valid JSON, has no `version` or one other than 2, or has no `plugins` object | „Nie umiem odczytać danych Claude Code”, or the previous result marked as old | No number; the previous result is kept |

An error while reading that is neither permission nor damage, such as a disk error, counts as damaged data.

### Finding Claude Code

Claude Code is found when either answer is yes:

- `claude` is executable in `~/.local/bin/claude`, `/opt/homebrew/bin/claude` or `/usr/local/bin/claude`, in this order.
  A symbolic link counts.
- `~/.claude/plugins/installed_plugins.json` exists. “No such file or folder” means absent. “Permission denied” on the file
  or on a folder above it means present but unreadable, never absent.

The command is needed only for a refresh. Without it the plugins are listed as usual.

### Rules for every read

- The first three files are opened at their fixed place, also when that place is a symbolic link.
- Every other path comes from the data: the catalog folder, the relative `source`, the ref name and the install folder.
  Its links are resolved first, and it is opened only when it lies inside the resolved `~/.claude`.
  A relative `source` must also stay inside its own catalog folder, and a ref must stay inside that catalog's `.git`.
- Only regular files up to 16 MB are read. A larger file counts as unreadable.
- A catalog or an install outside `~/.claude` is not opened. Its plugins are listed and say „Nie ustalono”.
- Nothing is written, and no file is created, touched or locked by the check.

### Identity and scope

- **Identity.** The key of an install is `name@catalog`, as the CLI shows it in its `id`. It is split at its last `@`.
  The key has no `@`, an empty part, a part that is a path, or a `scope` that is missing or not text: the entry is
  incomplete. It is listed under the text that could be read, is marked as needing attention and can never be written to.
  It is not counted among the other scopes.
- **Paths in names and versions.** A text that begins with `/`, `~` or `file:` (any letter case) is a path, and Wega
  neither shows nor saves it. A key that is a path is listed under its last component, a path after an `@` is cut off, a
  catalog whose name is a path is left out of the catalogs, and a version that is a path states nothing.
- **Scope.** Only the scope `user` becomes a row. Every other scope is only counted, one per entry.
- **Scopes seen** in the CLI list: `user`, `project`, `local` and `synced`. The `project` and `local` installs carry the
  project folder as `projectPath`. The `synced` items are managed by claude.ai.
- **Scopes documented** in addition: `managed` and `session`. An unknown scope is tolerated, and it is counted.
- **Built-in and synchronised plugins are not installs.** The CLI list also returns built-in items, whose marketplace is
  `builtin` and whose version is `unknown`, even for a profile with no plugins. The `synced` items are not in
  `installed_plugins.json`. Neither is read as an install.
- **Missing version.** The literal text `unknown` means that the install has no version. A plugin without a version in a
  Git source shows a 12-character hash as its version in the CLI list.

## Versions, revisions and catalogs

### The order in which Claude Code decides a version (documented)

The documentation gives this order for the version of a plugin: the `version` in the plugin's `plugin.json`, then the
`version` of its catalog entry, then a fallback from the source: the 12-character commit hash for a Git source, and
`unknown` for a local folder or npm. Claude Code updates a plugin when the version it computes differs from the
installed one. The documentation says nothing about ordering versions. This order was read from the documentation and
was not measured as a whole.

Measured: for an unversioned plugin with a relative source, the version was the first 12 characters of the catalog's
commit, and it changed when the catalog got a new commit.

### What an install records

An install can record its revision beside its version: `installed_plugins.json` holds `version` and `gitCommitSha`
for the same install, and either can be missing.

Most entries of the official catalog state only a revision. On the measured machine the official catalog had 316
entries: 55 with a relative source, 160 with a `url` source and a `sha`, about 100 with a `git-subdir` source and a
`sha`, one with a `command` source, and only 14 with a `version` in the entry. The typical case is a plugin of the
official catalog: its entry states only a `sha`, while the install has a version number from the plugin's own manifest
and the same `sha` as `gitCommitSha`.

### A revision belongs to the whole catalog

Measured: a catalog with two unversioned plugins, `one` and `two`, got a new commit that changed a file of `two` only.
After the refresh the CLI cached a new version folder for both plugins, and updating `one` moved it to a new revision
although nothing in `one` had changed. So an equal revision proves that a plugin is the same; a different revision
proves only that the catalog changed.

### How Wega compares an install with its catalog

- Wega takes the install's version from `version`, unless it is empty, `unknown`, a path or a revision. It takes the install's
  revision from `version` when that is a revision, otherwise from `gitCommitSha` when that is one. A revision is exactly 12
  or 40 hexadecimal characters.
- The catalog gives its answer from the first source that answers: the plugin's `plugin.json`, then the entry's
  `version`, then a revision. A damaged manifest, a source folder that does not exist and a path that leaves the catalog
  end the search with no data; they never fall through to the next source.
- `gitCommitSha` never outranks a version: when both sides have a version, only the versions are compared.
- Equality applies only to two present values. A missing value on either side is no data, never equal.
- When the catalog file names `metadata.pluginRoot`, its plugins kept inside the catalog say „Nie ustalono” with the
  reason that the plugin's files in the catalog are missing, damaged or outside it.

## Catalog refresh

### What a refresh answers

The refresh runs `claude plugin marketplace update <name> --json`, with the name as a separate argument and never
through a shell. Measured answers:

- Success: exit code 0, with `outcome` `ok`, the `marketplace` name and a `message`. The message contains the source address.
- Source unreachable: exit code 1, with `outcome` `failed` and `failureCode` `error_unknown`. The reason is free text
  in `message` and on stderr, with the address.
- Unknown catalog: exit code 1, with `failureCode` `not_configured`.
- Unknown option: exit code 1, plain text on stderr. Wega never passes one.

The CLI's own limit for a refresh is 120 seconds, as its message states. Wega never decodes the `message` or the error
output into a stored type, never shows them and never logs them.

Wega maps the answer, and its own time limits, to an outcome. The first row that fits decides:

| What happened | Outcome |
|---|---|
| Stopped by the person with „Zatrzymaj” | No message; the row returns to its normal state |
| Either of Wega's time limits: 110 seconds in total, or 110 seconds without output | Too long |
| The command is missing or cannot be started | No command |
| No readable answer; `outcome` `ok` with an exit code other than 0; any other `outcome` with exit code 0 | Unexpected answer |
| `outcome` `ok` with exit code 0 | Done |
| `failureCode` `not_configured` | Claude Code does not know the catalog |
| Any other readable answer | Source unreachable |

Wega runs the command with a null input, with its output logging suppressed, in the working folder `/`, and with
`outputDrainLimit` of 2 seconds after the end, so that a helper left behind cannot keep the refresh running.

### What a refresh leaves behind

After the outcome, Wega runs a check again, unless the switch was turned off meanwhile. The check reads the catalog's
date from the files again. A failure names the date only when that catalog is still there.

### Rules Wega keeps for a refresh

- **One refresh at a time.** Wega keeps this rule, because whether two refreshes at once can lose one of the two dates
  has not been measured (see Not measured). The rule counts only a refresh that is still running; a stopped one that is
  still ending does not count.
- **Quitting Wega** does not stop a refresh. Wega does nothing to the confirmed command, which runs to its own end. The
  next start reads the files as they are then. After a restart Wega does not know that command or its outcome.

## Measured

Measured with Claude Code 2.1.358 on isolated profiles. The refresh items used a local Git server with smart HTTP; the
items on broken or unreadable files used local fixture catalogs; the empty-profile item used a local Git server. One
refresh of the official catalog used the real network; it is the last item of this section.

- Ending a refresh during the download, politely (SIGTERM) or by force (SIGKILL), left the old catalog copy, its date
  in `known_marketplaces.json` and the installs as they were, also 4 seconds later. Nothing was left in `marketplaces/`,
  and no output was printed. The next refresh succeeded. The server had delayed the download by 6 seconds, and the
  command was ended after 2.5 seconds.
- A refresh goes on and succeeds after the script that started it has ended and nobody reads its answer. The parent
  ended 2.5 seconds after it started the command; the command ended about 15 seconds later, with the new version and a
  new date in the catalog. The parent was a script that started the command in its own session.
- A refresh started through `Process` also goes on after the app that started it has quit. Setup: Claude Code 2.1.358,
  a throwaway profile, and a local Git server with smart HTTP that delayed the download by 6 seconds. A small
  command-line program used Wega's own `ClaudeCatalogRefresh` and `ProcessRunner`, which start the command through
  Foundation's `Process`. `LANG` was not set, as is common for an app started from the Dock. It was not the Wega app
  itself. The program quit (exit code 0) 2.5 seconds after the start. The command and its git processes ran on and
  ended by themselves about 16 seconds later. The catalog copy then held the new version and a new date; the plugin
  list and `settings.json` were byte for byte the same.
- Stopping such a refresh 2.5 seconds after the start, through the same code, gave the outcome "stopped", with no
  process left right after the stop. Five seconds later the catalog copy and its date were unchanged.
- Two refreshes of two different catalogs at once both succeeded, in one run: both answered `ok`, and both new dates
  were kept.
- A failed refresh of an unreachable source left the profile identical. An unknown catalog answered `not_configured`.
- A broken `installed_plugins.json`, an unreadable one, or an unreadable profile folder each made the CLI exit with 0
  and list only the built-in items, with empty stderr. That is the same answer as zero plugins, so the exit code and the
  CLI answer alone cannot tell zero plugins from damaged data or from missing permission.
- A broken `settings.json` made the CLI list every plugin as disabled. A broken catalog made it list the plugins with an
  error text for that catalog. Wega reads the files itself and does not take the CLI's answer for these.
- A profile with a catalog and no plugin has no `installed_plugins.json`. A profile that never touched plugins has no
  `plugins/` folder.
- A refresh of the official catalog (`claude-plugins-official`) on the real network, with the quiet environment above,
  gave outcome `done` after about one second. Setup: Claude Code 2.1.358, a throwaway profile without sign-in, and one
  refresh started by a small command-line program with Wega's own `ClaudeCatalogRefresh` and `ProcessRunner`; `LANG`
  was not set. The profile was prepared by hand: the catalog list named the official catalog with the source kind
  `github`, and the local copy was a stub with one entry and a placeholder `.gcs-sha`. The copy then held 316 entries,
  14 of them with a `version`. Its `.gcs-sha` held a new 40-character revision, there was still no
  `.git`, and `lastUpdated` moved to the date of the refresh. The plugin list and `settings.json` were byte for byte the
  same, no `plugins/cache` appeared, and no process was left. The check after the refresh compared two installed plugins,
  installed at 0.0.1, with the new copy, which holds 1.0.1 and 1.1.1; both came out as newer. The profile had no
  `~/.claude.json`, and the refresh created that file and a backup of it in `~/.claude/backups/`.
- The address that the official catalog was downloaded from was not established. The catalog list names GitHub as its
  source, but the copy has a `.gcs-sha` and no `.git`, so it is not a Git clone. The addresses that the command contacted
  were not established either. For that reason the refresh confirmation names an address only when the saved copy has a
  `.git` folder.

## Not measured

- A refresh of a catalog that is a Git clone from GitHub.
- The address that the official catalog is downloaded from. The catalog list names GitHub, but the copy is not a Git clone,
  and the addresses that the command contacted were not established (see Measured).
- A refresh ended at the moment when the new copy replaces the old one.
- Whether two refreshes at once can lose one of the two dates.
- `metadata.pluginRoot` of a catalog file.
- The `managed` scope.
- Another profile folder, for example one set by `CLAUDE_CONFIG_DIR` in a shell.
- Older versions of Claude Code.
