# Features — Migration & Inventory

← [All features](../features.md) · [How it works](../how-it-works.md)

### Migration
The To Homebrew screen opens with the Wega band: its one honey button scans `/Applications` (**Scan again** once there are results).

Finds manually-installed apps that have a Homebrew Cask equivalent and offers to migrate them with `brew install --cask`. The row's **Move** button (the screen is **To Homebrew**) opens a sheet titled *"Move <app> to Homebrew?"* that names the backup Wega makes first and says the backup is restored if the new version fails the signature check; its **Move** button starts the migration. Runs `mas search` in parallel for apps without a cask match to find App Store equivalents. Running detection covers every matched app: the exact standardized/resolved bundle path wins, with a unique bundle ID as fallback; ambiguous duplicate bundle IDs stop the migration. Wega sends that exact process a normal application **Quit** request and waits for it to stop. Only an app that remains open produces a separate warning about unsaved data; after explicit consent Wega identifies the target again, sends `SIGKILL` only to that PID, and confirms the app stopped. A failed or ambiguous force-quit cancels the migration instead of being ignored. A match too weak to trust (the **"niepewne"** / low confidence level) is refused before anything runs: since `brew install --cask --force` overwrites the app in place, a low-confidence `.app`→cask match could replace it with a *different* program, so Wega blocks the automatic takeover and asks you to verify the token manually (`MigrationAutoTakeover` consuming `CaskMatchConfidence.allowsAutoConfirm` — the confidence score now gates execution, not just the badge). The confidence comes from **how** the match was found (`CaskMatchProvenance`, decided by `CaskMatcher` and carried on the scanned app): an already-installed cask, a curated entry in `customCaskMappings` or an exact token hit is certain; a match on one of a cask's display names is plausible and asks for confirmation; an app tied to no cask at all is the case that stays blocked. A publisher mismatch still overrules all of it. Previously the scorer re-derived this from strings its callers could not supply, so the curated table — whose whole purpose is apps whose name does not normalize to their token — scored lowest and had every one of its entries refused. Before Homebrew replaces an existing `.app`, migration takes the shared upgrade mutex, passes the same hard disk/network/power gate as an upgrade, verifies and preserves the installed publisher baseline, and requires a copy-on-write snapshot. The installed result must pass the shared Gatekeeper/Team-ID canary; otherwise Wega restores the snapshot and reports failure. The manual cask-adoption action in Updates uses this same protected transaction, so neither `brew install --cask --force` entry point can bypass it. A cask that installs **no `.app` at all** — a `pkg` cask such as `zoom` or `google-drive` — is refused up front with "Nie można przejąć", before brew runs: there is no bundle to snapshot, nothing for the Gatekeeper/Team-ID canary to validate, and nothing to restore. Adoption previously ran the force-install on these anyway and then reported the missing app artifact as `.rollbackFailed` ("the new version failed the check and could not be restored"), which described neither a check nor a rollback — both had been skipped. This is the same `RollbackProtection` question the batch upgrade path already asks, now asked by the adoption path too. A successful brew migration ends there: Wega **touches nothing in `~/Library`**. The old "clean leftovers" sheet was removed (SEC-01) — for a migration the app keeps its bundle id, so those "leftovers" are the live Application Support, preferences and container of the app you just adopted, and the sheet offered to delete them permanently with everything preselected. **npm ↔ brew duplicate row** — for CLIs installed via both `npm -g` and Homebrew (e.g. `@openai/codex` + `codex` cask), inline "Usuń z npm" / "Usuń z brew" buttons run the corresponding uninstall (`npm uninstall -g -- <pkg>` via `NpmGlobalService.uninstallEvents`, or `brew uninstall -- <token>`; the `--` terminator is SEC-10) after a confirmation alert; the duplicate disappears from the list on exit 0.

Docker migration uses the controlled Desktop shutdown gate instead of generic force
termination, including when a stale confirmation requests force termination.

### Inventory

**Inventory health** counts every listed installation, including filtered rows. The last confirmed
check is a separate dimension. A check at least 30 days old gets a reminder in the inspector.
Missing dates and future timestamps count as unknown. Scan for updates to refresh the checks.

**Size history** appears in the inspector after two complete measurements. The existing local
`inventory-footprints.json` retains at most twelve complete totals per installation. A change of
path, bundle identifier or measured scope starts a new series. An old single measurement can
seed the series. A new measurement drops absent installations. Opening the inspector does
not measure disk usage.

**Size** measures allocated disk space in the background when you sort by it: choose **Size** from the **Sort** menu.
The first choice orders installations from largest to smallest; choosing it again reverses the order. Click a value to see
the bundle, cache and application support measurements. **Change** (in the same **Sort** menu)
orders comparable totals by growth and shows component changes for installations with
the same path and bundle identifier. Comparable measurements also identify the
component with the largest positive change, including all ties. Missing measurements
or changed attribution prevent a largest-growth comparison. The [user guide](../../USER_GUIDE.md#checking-status-in-inventory)
describes which locations contribute to the estimate.

After a size measurement, **App disk usage** in Inventory and **Cleanup → Tools**
summarizes the whole inventory, even when filters hide rows. The total includes only
installations with a complete result for their measured scope. The summary counts
bundle-only results separately. Cache and user data subtotals include only installations
with attributable Library folders. An unavailable subtotal differs from zero. The
summary reads the measurement already in memory and offers no removal action.

The **Large and last opened 90+ days ago** filter pairs the size estimate with the
last-opened date for that installation and opens its uninstall review. Unknown dates
and sizes are excluded from the filter.

The **State** column (*Stan*) and the **Needs checking** pill expose the latest per-installation
update-check evidence: current, update available, incomplete, no recognized source,
policy-hidden, unconfirmed or stale. Details include sources, attempt time and the last
complete check. The inspector and status popover use the newer scan from the window or
menu bar. They show reported versions and identify a matching ignore, skip or pin rule.
**Needs checking** also includes disagreements between distinct sources for the same
installation. Two different release labels are flagged unless their complete numeric
versions compare equal. This does not select a winner. Incomplete answers, conflicts,
an unverified Homebrew link or a display-name match limit confidence. A missing or
stale check cannot establish a match.
A stale result prompts a fresh check and does not attribute a current rule to an old offer.
This is separate from install origin and the file's modification time.
Missing per-path evidence (including App Store) stays unconfirmed. See the
[status rules and limitations](../../USER_GUIDE.md#checking-status-in-inventory).

**The read is kept.** Inventory is one store shared with the window, so its last read survives
moving between screens: the line *"Read today, 08:12"* (the day moves at midnight, after sleep
and after a clock change) turns to *"Read today, 08:12 — the list may have changed"* when an
update run, a background round that installed something, an install from the list through
Homebrew, a reinstall, an undo, a Cleanup removal, a move to Homebrew or an uninstall finishes, also while the window is closed (the stores that run them count each
one, and the inventory compares the counts with those of its last read). **Refresh Inventory**
only reads the disk again and says so in its tooltip (*"Does not check for new versions"*);
**Check for updates** starts the same scan as **⌘R** and navigates to Updates. When the filters
hide every app the list says *"No apps match these filters."* and offers **Clear Filters**; when
the read found nothing, it points at the scan directories.

Full list of every `.app` on the system with source badge (Brew / App Store / Manual), version, bundle ID, and last-modified date. Filterable by source, sortable by any column, searchable by name or bundle ID. Four stat cards at the top show counts: tap **Total** or **Homebrew** to filter; **Outdated** and the npm card, a counter of global packages, do nothing when clicked. The list has a sort header (**Name**, **State**, **Version**, each clicked again to reverse) and a **Sort** menu for the other keys; each row shows its check state as a chip. Any app Wega has **no known way to update** — not managed by Homebrew or the Mac App Store, and absent from the `AppCatalog` (so a hand-installed app the catalog already tracks does *not* qualify) — carries a **report button** in its source cell: one tap opens a prefilled GitHub issue (built by `CatalogIssueBuilder`) asking the maintainers to add update support, closing the community-catalog loop from the UI. **A failed scan is never passed off as a complete one**: each source (Homebrew, the cask catalog, the filesystem, App Store, npm) is tried independently, and any that fail are collected per source and raised as a banner over the table naming them — so a partial list reads as partial instead of as an authoritative empty or short list. **Export** — the toolbar's *Eksportuj* menu writes the whole inventory (not the filtered view) to a chosen location as a **Brewfile** (a `brew bundle` manifest: Homebrew casks and Mac App Store apps become installable `cask` / `mas` entries, while manual apps and global npm packages are preserved as comments so the file stays a faithful record even though `brew` cannot reinstall them) or as a **CSV** (one row per app, followed by the npm globals). The bytes are built by `InventoryExport` in the core module — deterministic and locale-independent, so re-exporting an unchanged inventory yields an identical file — and unit-tested without a save panel.
