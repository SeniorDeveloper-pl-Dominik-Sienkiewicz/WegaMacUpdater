# Features — Updates

← [All features](../features.md) · [How it works](../how-it-works.md)

## Reviewing and recovering a batch

Review shows likely consequences per tool. The trust panel combines the installed signature,
publisher baseline, checksum availability and rollback eligibility. Lower risk still requires
normal preflight and validation. A missing signal can leave risk unknown. During a foreground
scan Wega reuses one Homebrew response for installed paths, download metadata and artifact
profiles. Separate lookups remain available for missing profiles and failed combined reads.

After a foreground cask rolls back, fails to restore or changes publisher during validation,
Wega holds subsequent casks in that run, including queued replacements. Running operations
finish and other tools continue. The run report distinguishes held items from attempted failures
and suggests next steps based on the outcome. A new run evaluates the protections again.


### Update

Vendor handoffs retain pending state and offer **Check this app** in both the update row
and inspector. Verification targets one path and source, confirms the offered version/build
on disk (for Obsidian's shared package, the source's own answer) and records an external update in diagnostic history; a full scan whose selected
source finds the same bundle current closes the handoff the same way. Failure remains actionable;
no full Brew scan or background updater monitoring is started. See the
[completion workflow and limitations](../../USER_GUIDE.md#finishing-an-update-with-the-vendor).

One screen that checks every source in one pass, shows the exact commands before running
them, and reports one honest outcome per item afterwards.

A band above the list carries the flow. It counts the updates (*"N updates"*), sums up the
queue (*"4 queued · 2 to finish with the developer"*), says how far an undo reaches (*"Undo: 3 of
4"*, or *"Checking undo availability"* while a cask's verdict is still open — a cask without a
verdict is never counted as protected, and once the check has finished it counts as not covered),
links to the dry-run plan (**Show exactly what I will
do**) and holds the screen's one prominent action: **Update N**, or **Nothing selected** while
nothing is queued. The band keeps one height at every window width. Above the rows a scope bar
filters by category and the list-wide checkbox ticks the visible rows. Package rows and manually updated apps share one row layout: a row with nothing to
select keeps the checkbox column empty, so icons line up, and the version sits in the version
column. Release notes are read in the inspector instead of unfolding inside the list. Shared
cards and rows use consistent spacing, larger application icons and readable version changes.
Source labels stay neutral; warning, rollback and security states retain their semantic
colours. The inspector puts trust information, release notes and actions before routine
metadata. Selection, keyboard actions and vendor-update handoffs keep the same rules.

Every notice on the main screens is one shape, `WegaCallout`: a tinted field whose level
(information, success, warning, urgent) alone sets its colour and symbol, with the message
capped at three lines. The Homebrew invitation, result and error banners, the stale-cask
offer and the missing-checksum warning all use it. Wega has a fixed-height card at the
bottom of the sidebar on every destination: it says her line for the current screen, comments
on a scan that just finished, shows when she last looked and asks the one-time notification
question. It replaced the status footer, whose counts were already the sidebar's badges, and
the speech bubble that appeared over the list. Every minute or so a ball rolls along the card; Wega
glances after it, runs off the card's edge and comes back carrying it. The full Wega on the
"everything up to date" screen opens her repertoire of tricks with the same chase. Both are
offset-only animations that never move the layout, and "Reduce motion" turns them off. The
ball waits while an error, an update run or a confirmation is open. Wega's lines speak for
her in the first person and say only what happened: a check that failed reads as *"I couldn't
install X"*, never as cheer, and her cheerful line appears only after a complete check.

The sidebar has one **Updates** row; its badge turns red while a security fix is waiting.
The category — all, apps, CLI tools or security fixes — is a scope bar above the list, each
pill with its count, and becomes a pop-up menu when the window is too narrow for it.
The chosen scope is kept with the window's selection, so clicking the Updates row again does
not reset it. The toolbar carries the language menu (an icon that needs no
translation) and the inspector toggle, which disappears outside Updates instead of dimming. The scan control is the small round button beside the band on Updates (see *The scan button where the scan shows*).

The app icon uses the approved Wega portrait: broad ears with rounded tips, dark brows and
eye rims, a dark muzzle and a white chin. The animated mascot is her head, drawn the same
way. Its poses,
blinks and Reduce Motion handling remain available. The monochrome menu-bar icon uses
the same head and ear silhouette.

#### What it checks

Homebrew formulae + casks (greedy), Mac App Store, npm globals, and every manual-app
checker, in one pass.

- **Homebrew is optional.** Without it Wega still checks the Mac App Store, Sparkle, the 13
  vendor feeds and npm, and shows an *"install Homebrew to unlock more updates"* card
  instead of a wall.
- **A missing tool is not a failure.** A tool that is not installed is classified as **not
  applicable** (`SourceCheckOutcome.notInstalled`), never as a failed check — so a machine
  without brew no longer wears a permanent red "the list may be incomplete" banner over a
  list that is complete.
- **Grouped by urgency, or by install origin.** By default the list is grouped by what you
  do next: **Possible security fixes** (the manually updated apps whose release notes read as
  a security fix, the same set as the security scope), **Apps** and **CLI tools** that Wega
  updates in a batch, and **Needs your action** for what the vendor's updater or you finish.
  Those cards mix sources, so each package row names its source, and a row the rollback net
  cannot cover carries a muted shield whose tooltip says why. **Group › by source** restores
  the grouping by the same `AppOrigin` the Inventory window badges by, so a self-updating
  Homebrew cask like Postman appears under **Homebrew apps** — never "Manually installed" —
  keeping the two windows in agreement. The choice is remembered.
- Selectable list — update all or pick individually.

#### Installer applications and Java runtimes

The per-installation report resolves `.pkg` and script-installed applications separately
from direct `.app` cask artifacts. `PackageCaskAttribution` uses all owning `pkgutil`
receipt identifiers and literal absolute `.app` paths from a cask's `uninstall.delete`.
It ignores wildcard, relative and `zap` paths. Claims must identify one installation and
one installed cask; ambiguous claims, duplicate copies and App Store installations cannot
borrow another copy's Homebrew result. The catalog cache uses `casks-v4.json` so an older
cache without the added uninstall-path metadata does not silently hide that evidence; v4 also
keeps each cask's zap paths for the uninstall leftovers list, so the first run after updating
downloads the catalog once more.
An installed package cask matched by the catalog but lacking verified ownership remains
visible as an unconfirmed association. Inventory shows its candidate token and an explanation,
including when receipts are missing or ownership claims conflict. The note survives saved
scans, supplies no action token or policy alias, and cannot certify a current installation.

Java runtimes are scanned under the system and per-user `JavaVirtualMachines` directories.
`JavaRuntimeAttribution` preserves every discovered `.jdk` in the report, canonicalizes
symlink aliases and uses unambiguous package receipts to resolve a cask. A versioned cask
must match the runtime's Java major version. Installed and tracked runtimes can inherit
Homebrew's per-package outcome; a runtime already listed by `brew outdated` remains visible
without creating a duplicate manual update. Missing or conflicting evidence stays unconfirmed.

These are reporting associations. `CaskAppPathResolver` still supplies only direct app
artifacts to the snapshot and replacement machinery; recognizing a package's installation
does not promise a snapshot or rollback for it.

#### Vendor ownership and per-installation checks

A completed Mac App Store query can certify a copy only after its exact-path App Store ID
and installed version agree with `mas list`. Partial output, duplicate IDs and unresolved
copies cannot borrow a successful result. Vendor feeds run independently of Homebrew
management; comparable package/vendor offers retain the newer version and its action once,
including in background candidate selection. Raw evidence and incomparable offers remain.

WARP and Logi Options+ use vendor handoffs, with no batch/background Homebrew installation
or generic cask adoption. Exact package ownership may provide the handoff target; ambiguous
paths expose instructions instead of opening a guessed copy. Organizational WARP controls
remain with the vendor/administrator. Bitdefender's exact antivirus identity exposes product
version/build and separately unconfirmed product/signature freshness; Agent and VPN do not
supply the antivirus version.

Vendor-installed Office applications use a bounded MAU list query and a user-opened MAU
flow. Recognized newer offers are tracked; no-update messages lack per-copy registration
proof and remain unconfirmed. The parser recognizes the published text offer shape
and the locally observed ANSI progress/no-update variant, and fails closed on unknown
formats. App Store copies retain their own update route. No Office install or configuration
command is run by Wega.

#### Before anything runs — the dry-run panel

**"Show exactly what I will do"** in the band opens the **dry-run panel** as a sheet. It
shows the literal commands (`brew upgrade --cask -- a b`, `npm install -g -- x@latest`, …,
where the `--` fences package names off from option parsing — SEC-10) read from
`UpdatePlanner.commands(for:)` — *the same call the upgrade itself executes*, so the preview
cannot drift from reality, and **nothing outside that list runs**: an update no longer ends
with a global `brew cleanup` (it used to, even after an npm-only or App-Store-only run and
after a failed one, wiping the cached previous versions a recovery would reinstall from).

Per cask it also shows:

- the download host;
- whether Homebrew will verify its checksum;
- whether the rollback net covers it;
- whether it **may** ask for an admin password (a `pkg`/`installer`/`preflight` stanza is
  visible in the JSON; its contents are not, hence *may*);
- the download size from a `HEAD` probe. Homebrew's JSON carries no size, and a CDN may
  withhold `Content-Length`, so **"size unknown"** is a first-class answer shown as itself.
  The same measured sizes feed `DownloadGate` instead of the hard-coded 200 MB it used to
  assume.

**Homebrew app download conditions** uses the configured large-download threshold for
each unknown size when budgeting. The estimate adds download bytes, unpacking space
(rounded up using the configured multiplier), allocated bytes for each distinct known
backup path and one safety margin. Missing paths can leave the estimate incomplete.
The review lists all simultaneous restrictions in order of enforcement, including unknown
disk capacity, insufficient space, metered or constrained connections, heat and low battery.
Execution still probes live conditions and acts on the first blocking reason. A takeover
gets its own check during replacement.

#### One count, everywhere

The window header, the sidebar badge, the menu-bar badge and the background notification all
read the same `UpdatePlanner.unifiedCount`. Next to the queue the band names the updates you finish
with the developer in the category on screen — *"4 queued · 2 to finish with the developer"* —
because Wega never queues those: she hands them over instead of installing them. With nothing
queued it says only *"0 queued"*. The button counts only what Wega installs
itself, so it never promises an upgrade Wega cannot perform. A scan run from the
window reports its result to the menu-bar agent, which is the single owner of the dock badge.

#### Nothing is updated that you did not tick

The band's **Update** button acts on the queued rows and on nothing else. With an empty queue
it is disabled and says so — *"Nothing selected"* — rather than reading *Update all* and
upgrading every visible row on the first click. `UpdatePlanner.plan` no longer treats an
empty key set as "everything" either, so no caller can arrive without a selection and mutate
the whole machine.

Selecting in bulk is a choice you make, not a default you inherit: the list-wide checkbox
ticks visible package-manager rows, and each section header — *Homebrew tools*, *Homebrew apps*,
*Mac App Store*, *npm globalne* — carries its own tri-state checkbox that ticks or clears
just that group, leaving the other sections alone. All three controls share one column and
one glyph, so "select this row", "select this group" and "select everything" read as the same
choice at different widths.

Eligible app-bundle repairs and takeovers under **Updates through Homebrew** can be ticked
individually. The batch confirmation identifies the app and its path. Wega checks the
installation and catalog offer again before running the protected Homebrew action.
These replacements run one at a time as part of the same update run.

#### The window opens with a result, not an empty screen

The last scan is restored the moment the window appears — from disk (`ScanResultStore`, a
`Codable` snapshot) or from the lists the menu-bar agent already built during its last
background check, whichever is newer. An old result never passes for a fresh one:
`ScanFreshness` decides, and anything a day old reads *"Found 12 Jul, 21:14"* in a warning
tint instead of a bare time. Progress during a scan is **real** — the scan is strictly
sequential (brew → mas → npm → manual), the bar reports the phase it is genuinely in, and
**Cancel** stops it where it stands. Live log streamed into an inline panel.

**A young Homebrew catalog is kept at launch.** The launch scan skips `brew update` when the
last successful refresh is under 30 minutes old (`BrewCatalogFreshness`; a missing or future
stamp refreshes), and the band says so with a chip — *"Homebrew catalog from 12 min ago"*, the
age counted to the scan's start. **Check now**, **⌘R** and every other scan always refresh the
catalog first, and the queue waits until the scan ends either way.

Every scan that starts with a result on screen — the launch refresh, **Check now** and **⌘R** —
runs *in the band* rather than replacing the list. The band says
what the scan is doing: a line naming the step (*"Refreshing the Homebrew catalog…"* while
`brew update` runs, then one line per source — Homebrew, App Store, npm, vendors), the time the
patrol has taken (counted up from the start, never estimated down), what has been found so far,
and a ring and a chip per source, each done, running or not yet started. Once the vendor step
starts it adds a counter, *"Vendors: 12 of 31 apps"*; a vendor step with no app to ask keeps the
note instead of a counter of zero. Wega sniffs through the whole scan, with the binary code she
sniffs streaming behind her across the band (behind the *"Everything up to date"* heading when
there is no band); Increase Contrast leaves it out and Reduce Motion holds it still. The rows stay
readable but stop accepting selections. The scanner lies on them: the window's background at half
strength, a honey line sweeping down the visible list, and a lock label, *"The list unlocks when the
scan finishes"*; nothing is blurred, and the list still scrolls. Reduce Transparency leaves the veil
out and Reduce Motion stops the line. A note — *"Selecting comes back when the scan
finishes."* — says why: in the band, and in the list header where it fits, yielding to the scope
bar at the narrowest width. Only a scan with nothing to keep on screen — the very first one —
takes the whole window with the sniffing scene, with the same step caption. The check after an
update run and the rescan after any undo, whichever screen started it, run in the band as well
while results are on screen, with the list in place (see *The check after a run and the summary* below).
An empty state — *everything up to date*, or a list the last scan could not confirm — has no rows
to hold still, and Wega stays clear of it. The band's **Update** and its **⌘⏎**
shortcut are held back while the scan runs, because a batch approved against the restored rows
would otherwise install whatever the scan had settled on by the time the dialog was answered;
the button's tooltip names the running scan instead of blaming an empty selection.

**Finding an app on Updates.** **⌘F** (and **Find an app** in the toolbar) does not filter the
list. It shows one answer row above it. When the app is among the updates, the row links to the
matching rows. Otherwise it says what Inventory
knows: up to date and how it was checked, no known source to update from (with **Report app ›**,
Inventory's catalog report for that app), the check failed, no
current result, hidden by one of your rules, or not on this Mac. **Show Rules** accompanies an
answer about your rules, **Open Inventory** the others. It never starts an Inventory read; when
Inventory was never read it says so. An answer from an Inventory read that may have changed, or
that was incomplete, carries that caveat.

**The scan button where the scan shows.** The scan button is a small round button on the Updates
screen, not in the toolbar: beside the band's big **Update** circle (above it in the narrowest
band), beside the *"Everything up to date"* heading when there is no band, and beside the first
scan's progress bar. It shows ↻ **Check now**, and ■ **Cancel Scan** while a scan runs that can
be cancelled; the check after an update run cannot be, so it shows a greyed-out ↻. It is one size
in every state, so nothing beside it moves. To Homebrew keeps its own **Scan again** and Undo
updates re-reads its list on arrival, so neither carries it. **⌘R** and **⌘.** work on every
screen.

**Rules that hide updates.** *Don't update*, *Skip this version* and *Pin version…* (the **⋯**
menu on Homebrew, App Store and npm rows; the context menu on rows the developer finishes) each
write a rule. *Don't update* and *Skip this version* hide the row at once, and an **Undo** toast offers
the change back for 8 seconds; VoiceOver hears the toast, and while VoiceOver runs it stays until
it is closed. *Pin version…* has no toast and hides the row when the offer is above the
pin. A row any rule hides leaves the queue, wherever the rule was made. The line *"Hidden by your
rules: N · Show"* under the list (it also shows under the empty state, so hiding the last update
never leaves the list without the way back) opens the sheet of rules, where **Restore** removes
one; the row comes back to the list, never into the queue; the same rules are listed under **Settings → Checking & Background →
Paused updates**. A scan's note on a skipped version
says the next one will be shown.

#### Running the update

The band shows the run in progress. Its heading reads *"Updating ·
since 08:14"* (the start time, never an estimate of the end), the stage line names the work
(*"Installing firefox — 3 of 7"*; *"Installing packages — 3 of 7"* while several run at once),
a ring counts whole packages as *3/7*, and the band holds **Stop After Active Installs** (and **Show log** once you have closed the log
that opens with the run). During installation the list dims and reads *"The list unlocks
when the update finishes"*. Its checkboxes and install actions are disabled. **Reduce
Transparency** keeps the text and removes the dimming. Casks and npm
globals show their own state on the row — *waiting*, *installing…*, *installed, checking*,
*failed* or *won't start* (a row the run will not begin after a stop request or a vendor
signature change); the Homebrew formula batch and the App Store batch say *in progress* once in
the group header, and an update the vendor finishes says *with the vendor*. A row keeps its
height when its state appears. The log panel under the list opens by itself when the run starts; **Show log** in the band reopens it after you close it. The band is the
one place the stop button lives, so it stays enabled while the list is locked.

- **Selected updates run side by side.** A run no longer walks its selection one package at a
  time: each cask and each npm global gets its own package-manager process, with **at most
  three in flight**, while the Homebrew formula batch and the App Store batch run alongside
  them. Formulae stay one `brew upgrade` on purpose — they share dependencies, and a process
  each would rebuild the same dependency several times over, which is slower rather than
  faster. Casks whose stanza can raise an admin-password prompt (`pkg`, `installer`,
  `preflight`) are upgraded strictly **one at a time**, as is any cask whose artifact profile
  is not known, so two Touch ID sheets can never compete for the screen. Concurrency adds
  exactly one new failure — brew refusing because another brew already holds a lock it needs
  — and because nothing was installed when that happens, that cask is **retried once**. The
  live log prefixes every line with the package it came from (`[figma] ==> Downloading…`),
  and the band counts whole packages, naming the one that is installing only while it
  is the only one. **Stop** still stops at a package boundary: the processes already running
  finish, nothing new is started, and everything still queued is reported as skipped rather
  than as anything else.
- **Checking never mutates your system.** `brew update` runs before the outdated check — but
  **not** on the post-upgrade re-query, which is a plain `brew outdated` with no second
  metadata refresh and no second stale-cask sweep. Casks Homebrew still tracks but whose app
  is gone are *detected*, excluded from the list (so the count never offers an upgrade for an
  app you don't have), and offered as a **"Deregister"** card — Wega does not run
  `brew uninstall --force` behind a button labelled "check for updates".
- **An interrupted previous upgrade recovers itself.** A cask upgrade that fails because
  brew bails with "already an App at '…/Caskroom/…'" — the leftover staged app from a
  cut-short upgrade (the tell-tale `…upgrading` version) blocking it — is **automatically
  retried once with `--force`**, which overwrites the leftover and completes; without that it
  would fail on every attempt until cleaned by hand.
- **Restart after update.** Any running app whose bundle the upgrade just replaced is
  detected **by bundle URL — across the whole catalog, not a 16-app hardcoded list** — and
  offered a one-click restart (`RunningCaskDetector` matches each upgraded cask's resolved
  bundle against the live applications; the restart map only *overrides* the process/app name
  to quit and reopen for apps whose running process is named unusually, e.g. the `zoom` cask
  running as `zoom.us`).

#### Untrusted Homebrew taps — fixed from the brew log

Homebrew 7 ignores formulae, casks and commands from third-party taps you have not trusted,
and prints a tap-trust warning into the output of most brew commands. When the brew log on
the Updates screen carries that warning, a notice above the log offers the fix as buttons —
no commands to copy into a terminal:

- **A tap something installed came from** gets the **narrowest trust**: *"Zaufaj
  zainstalowanym caskom"* / *"…formułom"* runs `brew trust --cask -- <tap>/<token>` (or
  `--formula`) for exactly those installed items. Whole-tap trust, which also covers
  everything the tap publishes in the future, is never offered.
- **A tap nothing installed came from** is unused: **Remove Unused Package Sources** runs
  `brew untap -- <tap>`, Homebrew's own first suggestion. Each tap has its own action,
  so a failure on another tap never retries a removal that already succeeded.
- **"Came from" is read from Homebrew's install receipts** (`source.tap` in
  `Caskroom/<token>/.metadata/INSTALL_RECEIPT.json` and
  `Cellar/<name>/<version>/INSTALL_RECEIPT.json`), never from a token that happens to share
  a tap's name — a `cmux` cask installed from `homebrew/cask` does not keep the
  `manaflow-ai/cmux` tap in use.
- **Nothing runs until you click**, and each row shows the exact command its button runs.
  The command goes through the same write gate, mutex and quit guard as every other brew
  change; its output is appended under the warning. A button is withdrawn only after a
  successful exit; failed or unfinished actions remain available. The list is locked during
  an update, so it offers no buttons.
- **A trust refusal during untap has a separate recovery action.** Homebrew can load a
  same-named package from the tap before checking its install receipt, even when the
  installed copy came from another tap. Wega recognizes the exact cask/formula refusal
  for the attempted untap and offers `brew trust --cask -- <tap>/<token>` (or `--formula`)
  for that definition. This does not assert that the installed copy came from that tap.
  The row explains that the trust remains saved. Trust requires its own click, and untap
  requires a separate retry; neither runs automatically. Wega does not use whole-tap trust,
  `untap --force`, or disable Homebrew's trust checks as a fallback.

#### When a check can't complete

Offline or with a source down, the screen says **"couldn't check — check your connection"**
instead of falsely reporting "everything up to date" — **and it stays said across a
restart**: the snapshot records what each source answered, its error and whether the scan was
complete (`ScanSourceReports`), a Brew result that never arrived is stored as *absent* rather
than as an empty list, and a failed `brew update` counts as a silent source instead of being
discarded. A restored scan that was incomplete raises its own banner, and an empty list from
one reads *"I can't tell whether everything is up to date"*.

#### Publisher baseline safety

Immediately before a cask upgrade, Wega reads the installed
bundle's Team ID and compares it with the known-good publisher. If the installed bundle
already differs, Wega blocks that cask before snapshotting or running `brew` and raises a
sticky security alert. A different post-upgrade Team ID never replaces the baseline: Wega
restores the pre-upgrade snapshot from a working copy. Replacement flows carry the
pre-mutation Team ID directly into the canary and resolve the installed bundle again after
Homebrew returns, so validation and rollback follow an app that moves between
`~/Applications` and `/Applications`. Resolution retains the exact snapshotted artifact
name and bundle ID, so a cask that installs several apps cannot redirect validation or
rollback to its first arbitrary artifact; a missing or ambiguous target fails closed and
retains the snapshot. In particular, the same artifact existing in both `/Applications`
and `~/Applications` is ambiguous rather than resolved by preferring one directory.
After a publisher mismatch, the original snapshot remains available even after a
successful rollback. A bundle-identity mismatch preserves it in the same way.

A Team ID read from a signature is only that signature's claim: an ad-hoc signature can claim
any Team ID, and a bundle edited after signing still reports its publisher's. The check after
an upgrade and **Trust the New Signature** count a Team ID only when a Developer ID certificate
carries it and the whole bundle validates against it, in every architecture, including nested
code and under the strict rules (`CodeSignatureVerifier.validatedTeamID`). The same team's Apple
Development or Apple Distribution certificate, which any team member can make, does not count. A
bundle that fails validation reads as having no Team ID there: against a baseline the check
after an upgrade rolls it back, and trust is refused. Everything else still reads the claim:
the check before an upgrade (which also records a first-seen baseline), adoption's pre-check,
the helper's rollback gate, the Trust panel, Uninstall's leftovers, migration and diagnostics.
So a Mac App Store build keeps its Team ID there (its leaf certificate is Apple's), an
installed app whose own signature broke does not block the update that replaces it, and the
helper can still roll back an upgrade whose signature fails as long as the failed bundle claims
the snapshot's Team ID (its gate refuses a bundle with no Team ID or a different one, as before).

#### When the package manager installed nothing

Homebrew exits 0 without touching the disk whenever its own Caskroom record already names the
version the cask offers — a state a self-updating app can leave behind, and one the confirming
rescan cannot see, because that rescan asks `brew` and brew's record is the thing that is
wrong. Observed with Obsidian: `Caskroom/obsidian/1.13.7` alongside an
`/Applications/Obsidian.app` still reporting `1.13.6`, so `brew outdated --cask --greedy`
printed nothing while every scan — which reads the bundle's `Info.plist`, not brew's record —
kept calling it outdated. Each upgrade was announced as applied and the next scan contradicted
it.

So before any gate describing the artifact, Wega asks whether an artifact arrived at all. The
snapshot **is** the pre-upgrade bundle, so the version on disk is compared against it directly,
read straight from `Info.plist` rather than through `Bundle(url:)` and its per-URL cache. An
unchanged version is `notUpgraded`: journaled as **aborted** — never `verified`, never
`committed`, and its snapshot restores nothing — reported as **still outdated**, and left out
of the rollback ledger in both directions, since a run that changed nothing must not disturb
what the ledger already remembered. The check comes first on purpose: run later, the canary
would inspect the *old* app, pass it, and talk the no-op up into a success. An unreadable
version on either side counts as replaced — absence of evidence must not turn every unparsable
bundle into a failed upgrade.

What decides whether the reading may be applied is not which brew command ran, but whether the
run promised to move the version at all. `brew upgrade` always does, by definition of the item
being outdated. `brew install --cask --force` — which no Caskroom record can make skip — serves
two intents through one command, and only one of them makes that promise:

- **Moving an app to Homebrew** (adoption) adopts an app that already *is* the version the cask ships. Nothing is
  expected to move, an unchanged version says nothing about whether the bundle was replaced, and
  the check stands down so the takeover is reported as the success it is. That the app arrived
  where the cask says it did is established before validation, by artifact resolution, whose
  failure fails closed.
- **"Aktualizuj przez Brew"** runs against a cask offering something newer than the bundle, so
  an unchanged version afterwards is the same no-op an upgrade would have caught, and is read
  as one.

Keying the stand-down on the command instead let the loop through a second time, on the path
the first fix did not cover: Discord, `Caskroom/discord/0.0.413` recorded against an
`/Applications/Discord.app` still reporting `0.0.412`, announced as applied on 10, 15 and 22
September while every following scan listed it as outdated again.

When the check fires on an adoption, the "Nic nie zainstalowano" banner offers **„Przeinstaluj
przez Brew"**: `brew reinstall --cask -- <token>` run through the same protected transaction.
Unlike `install --force`, `reinstall` does not trust the stale Caskroom record — it removes the
cask and downloads it again, rebuilding the record and the bundle together. The banner names
that button rather than a command to type in a terminal. If that run lands nothing either, the
banner says so and offers the log instead of the same repair again.

The banner is the fallback, not the usual path. Before "Aktualizuj przez Brew" runs anything it
asks Homebrew what its Caskroom records for the cask (`brew info --installed --json=v2`); when
that record already equals the version the row offers, `install --force` is a guaranteed no-op
("Not upgrading …, the latest version is already installed"), so the update runs `reinstall`
straight away (`CaskAdoptionCommand`). The log names the command that actually ran. That is the
state an app's own updater leaves after it puts an older build back over a brew install — see
the Squirrel note under the launch smoke test below — and the state a REL-07 rollback leaves.

#### Docker Desktop

`DockerDesktopUpdatePolicy` keeps Docker out of batch targets, previews and background
eligibility. The supervised row prefers the vendor updater, preserves pending handoffs,
and offers Homebrew behind an explicit confirmation. An unresolved installation stays
visible without an executable action. Local completion of a cask-sourced handoff checks
the installed identity and offered version/build with two stable reads; it does not claim
the engine is ready or replace a real vendor check for other sources.

`DockerDesktopStopper` uses the CLI inside the resolved Docker bundle, a bounded stop and
local process probes. Bundle replacement, force retry, migration, automatic recovery and
Undo all require a confirmed stop; there is no force-kill or factory-reset fallback.
`DockerDesktopRestarter` runs only on an explicit restart, starts the installed Desktop
and polls its local user socket with a bounded deadline. The installation result and
engine readiness are reported separately. A failed readiness check leaves a retry action.

`RollbackProtection.Scope` and the rollback UI identify Docker protection as application
bundle only. Settings, VM disks, images, containers and volumes are outside that snapshot;
restoring the bundle cannot guarantee compatibility with migrated data.

Manual cask repair also compares build and prerelease information. An unchanged
`0.4.16+1` does not satisfy an offered `0.4.16,2`, and unchanged `1.2.3-beta` does not prove
installation of `1.2.3`. A zero Brew exit does not commit such an unchanged older bundle.
An intentional same-version takeover keeps its existing semantics.

#### Launch smoke test

The identity, Gatekeeper and publisher gates all describe what the new bundle **is**; none
of them says whether it **runs**. A correctly signed build from the right publisher that
dies on startup — a missing framework, an incompatible architecture, a truncated bundle —
cleared every one of them and landed on the user as a working update.

So the canary ends with a fourth gate. Once the other three have approved the build, Wega
launches it through `NSWorkspace` **hidden and non-activating**, watches the instance for
five seconds, and then stops it (polite quit, short grace, then a kill, the same escalation
a cancelled subprocess gets). An instance that exits before the window closes, or a launch
the system refuses outright, restores the pre-upgrade snapshot through the same
`restoreSnapshot` path every other gate uses — so the verdict keeps flowing into the
rollback ledger and the LT-01 journal, and there is no second way to undo an update.

The gate runs last on purpose: a bundle whose identity or publisher is in doubt is the last
thing that should be executed. Five cases produce no evidence and therefore never trigger
a rollback — an app the user already has open (Wega will not quit it to make room), a cask
with nothing launchable, a run cancelled mid-window, and the two that exist because stopping
the app would be destructive rather than tidy: an instance holding an **open system
authorization prompt**, and a cask named as doing a **privileged first run**.

That last pair is the Docker Desktop lesson. An app whose bundle was just replaced may come
up asking for authorization to reinstate privileged state. Older Docker Desktop versions
used this path for `vmnetd`; the historical incident below does not imply that every
current release uses that helper. The prompt is drawn by a helper process that dies with its parent, so
the teardown cancels an installation the user is still answering: Docker's password dialog was
killed 7.4 seconds after it appeared (the five-second window plus the two-second grace), and
because the privileged step never finished, every later launch re-prompted and crashed. So an
open prompt — detected through `SecurityAgent`, which exists only while an authorization sheet
is on screen — suspends the teardown and leaves the instance running for the user to answer.
Detection alone would race, since Docker's dialog took about four seconds to appear against a
five-second window, so casks known to repair privileged state on first run are never launched
by the smoke test at all. Docker aliases and tap-qualified tokens retain this exemption,
and the uncached `com.docker.docker` bundle identity blocks a renamed app before any launch.
Both are "no evidence", never a failure: not learning whether an app
runs must not be spent as a reason to undo an upgrade.

The teardown also has to keep the app's **own updater** from taking the quit as its cue.
Electron apps update through Squirrel.Mac: once one has downloaded an update, Squirrel submits
ShipIt as a launchd job that waits for the app to quit and then swaps the bundle. Discord's feed
lags its cask and answers any other version, newer ones included, with its current build — so a
freshly upgraded Discord downloaded the older build inside the five-second window, and the
smoke test's quit let ShipIt put it back two seconds later (`0.0.420` → `0.0.419`, twice on
2026-10-27), after the update had already been reported as applied. So before it asks the
instance to quit, the teardown removes every ShipIt job whose program lives inside the bundle
under test (`SquirrelShipItJob`, the same `launchctl remove` Homebrew's `discord` cask runs on
uninstall). ShipIt touches nothing while the app it updates is running, so this cancels an
install that has not begun; Squirrel downloads the update again whenever it next decides one is
due. The withdrawal runs even when the update is being cancelled. If listing or inspecting
jobs, reading their program paths, or removing an owned job fails, teardown is suspended:
the app remains running and the smoke result is `skipped(selfUpdatePending)`. Diagnostics
record the incomplete inspection or failed labels; this is not proof that no updater remains. Once the instance is gone — quit, killed or dead on its own — the teardown also
waits (up to 20 s) until no ShipIt job of the bundle is running, because ShipIt swaps the bundle
seconds after the app exits and nothing may read or restore it mid-swap. Should an install slip
through anyway, the guard reads the bundle's version once more after the test: a version that changed while the app was running is reported as **replaced by the
app's own updater** (`replacedByAppUpdater`) — not as an update and not as a rollback — and the
item is settled as aborted, so no "Cofnij aktualizację" entry points at a version that is gone.

On 24 November 2026 Discord Stable's updater restored 0.0.423 over Homebrew's 0.0.424
during validation, even after the ShipIt withdrawal was logged. A bundle identified as
`com.hnc.Discord` now skips unattended launch and records `skipped(selfUpdaterMayDowngrade)`.
The Gatekeeper, publisher, and on-disk version checks still run.

Liveness is read repeatedly while
the window is open **and once more on its closing edge**, and always through the handle the
launch returned rather than by process name, so neither a death in the last poll gap nor a
recycled pid can pass as a survivor. The test is on by default and can be switched off in
**Settings → Advanced → Post-update launch test**; it costs about five seconds per cask.

#### The rollback net

Each Homebrew cask row carries a **🛡 rollback badge**: a shield where snapshot → canary →
auto-rollback covers the upgrade, and an honest **"no protection"** slash where it cannot (a
cask that installs no `.app` — a bare `pkg` or `installer` — has nothing to clone; that hole
is now logged as a warning instead of being skipped silently). Sources Wega cannot roll
back at all — formulae, the Mac App Store, npm and vendor-direct apps — say so under
their section headers instead of implying the net.

**Undo update (LT-01).** Every upgrade runs inside a *journaled operation*: the phases
`planned → snapshotted → installing → verified → committed/rolledBack` are written to
disk, per cask, in a unique directory per operation
(`~/Library/Application Support/WegaMacUpdater/update-operations/<uuid>/`), before the
mutation they describe. A healthy upgrade no longer deletes its snapshot — it is kept
for a **7-day retention window**, which is what makes a manual **„Cofnij aktualizację"**
(Undo update) possible: the Updates window lists committed upgrades whose pre-upgrade
copy is still retained, and undoing one restores that copy through the same code path as
the canary (root-helper fallback included) and then **auto-pins the restored version**,
so the update you just took back is not offered again on the next scan. A crash, kill or
power loss mid-upgrade is settled at the next launch: operations whose journal stopped
before `installing` never touched the disk and are swept; one stuck at `installing` is
probed — an untouched disk settles as aborted, a landed-but-unvalidated upgrade is run
through the same canary chain (and can roll back), an app missing outright is put back
from its snapshot — and anything restored this way is announced, never silent. Expired
snapshots are pruned at launch and after each run.

The bundles the guard clones are
located **when the upgrade starts** (`CaskAppPathResolver`), not when the scan ran — so the
net also covers the most ordinary flow there is: open Wega, tick the list it restored from
disk, press **Update**. Banners **queue** rather than overwrite, so a *publisher changed*
alert is sticky: while the upgrade summary is open the warning is folded into it, and when the
summary closes it comes back as the sticky notice.

#### The check after a run and the summary

When the last install finishes, the window stays as it is: the post-run check runs in the band,
under *"Checking the result · 0:07"*, with the same phase chips and source ring as a scan, Wega
sniffing and the line *"I'll show the result after the check."* The list stays locked and the
rows of updated apps leave it as each source answers; nothing takes over the window. Only then
does Wega say how the run went. **Update** stays held back while the check runs, **Check now**
is disabled and there is no **Cancel** for it, because the check cannot be cancelled.

**A package counts as updated only when every phase succeeded.** An upgrade is one result per
item (`UpdateRunOutcome`) built from all four phases — the package manager's own verdict, the
Gatekeeper canary, the rollback, and the post-upgrade rescan. The result is then summed up
once, in an `UpdateRunReport` that places **every item the run planned in exactly one result**:
updated, failed, rolled back, not confirmed, or not started (stopped before its turn, or never
run). An item that produced no outcome is never dropped, and a run is never called successful
just because the items that did report all passed.

- After the check, the band and list show the remaining updates. A compact status reports
  how the run ended and flags a result that needs attention. If the run emptied the current
  category while other updates remain, the list switches to **All**.
- **Show summary** opens the detailed results. They group what needs your attention (*Needs attention*:
  failed, rolled back, not confirmed, a changed developer signature), one for what was not started
  (*Not started*), one for the updates left to finish with the developer (*To finish with the
  developer*), and one for what was updated (*Updated*). Each row says in one line what happened
  and, where it helps, offers the action — **Undo** on an updated cask whose pre-update copy is
  still kept (the note then reads *undone to …* afterwards), **Trust the New Signature** on a
  changed signature (also in *Not started*, for a publisher mismatch found before the upgrade),
  and a **Show log** link that opens the run's log (in *Not started* too). A cask row shows the
  app's name with its token beneath it.
- A cask whose publisher changed during the run does not count as confirmed until the check
  agrees: if the check still lists it, or could not answer for it, the summary says so rather
  than calling it updated. An update Wega never offered is never added to the summary.
- A **rollback that failed** — the new version rejected *and* the old one not restored —
  still raises its own **red sticky banner** telling you to check that app before using it,
  in addition to its row in the summary.
- Collapsing the details keeps the latest result available in the current session. You can
  choose and start the next update on the normal list. A new check or update replaces the
  report, and an unresolved publisher warning stays visible.
- What stays a banner: errors of the check itself (an incomplete or failed scan, a Homebrew
  error), a missing App Management permission, the Touch ID hint, a failed undo, and a failed
  rollback. The old result banners (*Updated N packages*, *Update incomplete*, *Update stopped*)
  are gone; the summary replaces them.

#### Error banners say what to do next

A foreground cask update blocked by the disk check shows the estimated additional space
needed. **Review Cleanup** opens Cleanup and **Back to Updates** restores the previous
update filter. A retry checks capacity again. If a mixed run already updated some apps,
only still-offered replacements held for insufficient space stay selected.

On Updates, during an update run and on Undo updates, every error banner carries a button. Most
are **Show in Logs**, which opens Logs on the entry that explains the failure; a failure of macOS permission leads with the permission, offers
**Open privacy settings** and never points at Logs, and a developer-signature change offers
**Trust the New Signature**, which asks for confirmation. A banner that names many apps or
packages shows the first few and a **Show All** button for the rest, and a banner that replaces
another starts collapsed. A failed pre-update backup says to check free disk space and try
again. The red banners on To Homebrew that report a failed duplicate removal also carry **Show in
Logs**; the other error banners on To Homebrew, and those on Inventory, Cleanup and Uninstall,
name the failure but carry no button. The word *snapshot* no longer appears in what Wega says: the user-facing name is
the backup, or the pre-update copy.

**"Why isn't my app here?"** Under the rows and under both empty states, a line — *"Can't see
an app? Missing from the list doesn't mean up to date — check its status in Inventory"* —
opens Inventory, since an app that is missing from Updates has not necessarily been checked.

#### Per-row control

**Use the ⋯ menu on a Homebrew, App Store or npm row** — or right-click any row, which is
the only way on rows the developer finishes — to choose **Don't update** ("don't update Zoom"),
**Skip this version** (hide just that version; the next one is shown) or **Pin version…** ("pin
Parallels to 18" — only updates up to that ceiling are shown). **Don't update** and **Skip this
version** hide the row at once with an **Undo** toast that offers the change back for 8 seconds;
**Pin version…** shows no toast. The line **"Hidden by your rules: N · Show"** under the list
opens the rules, where **Restore** removes one. Rules are also managed under **Settings →
Checking & Background → Paused updates** and persist across launches.

**A row names the app, with the token under it.** The name is the app's own; the Homebrew
token (`visual-studio-code`) sits in small monospaced type under it, joined to the source
(`token · source`), and only when it differs from the name. The undo toast, the inspector and
the confirmation dialogs use the name too, and the dialog tells same-named casks apart by token.
**Keyboard and VoiceOver.** Each group of rows is one Tab stop: **Tab** moves between groups,
**↑** and **↓** between the rows inside one, **Space** queues or unqueues the focused row and
**Return** opens its details; a click moves the group's Tab stop to the clicked row. The **⋯**
button is a 28 × 28 pt target and its own Tab stop, and Space on it opens the menu without
queueing the row. VoiceOver reads a row as one sentence — name, token, versions, source,
whether an automatic undo is possible, queued or not — with the hint *"Space adds to the queue,
Return shows details."*, and offers **Show details**, **Don't update** and **Skip this version**
as custom actions.

Two colour codings carry meaning:

- **The version target** is coded by change kind: **honey** (normal bump), **caramel** (major
  version bump), **toffee** (forced/`--force` update), **red** (security fix).
- **The source badge** is coded by **provenance family** (`Provenance`, unit-tested in Core)
  rather than one flat blue: Homebrew (honey), App Store (blue/info), JetBrains (coral),
  GitHub (lavender), Sparkle (lavender), Synology (blue/info), and the self-updating
  vendor-direct apps — Antigravity, Parallels, Google Drive, ChatGPT, Postman, Discord,
  Signal, Chrome — share **success green**. So the 17 update sources — 14 vendor checkers
  plus Homebrew, the Mac App Store and npm — read as 7 visually distinct families at a
  glance.

#### The detail inspector

The inspector starts collapsed so the main window can complete its initial layout safely,
then opens automatically when you **select any update** — click its row (the checkbox still
toggles it for batch update independently). The toolbar button can show or hide it at any
time. On the right it carries the app icon, name and version arrow up top, then four
sections:

- **Zaufanie (Trust)** is the differentiator — for a real installed `.app` it verifies, **off
  the main thread**, the code signature (Gatekeeper), the signing **Team ID against a local
  ledger** (a *changed publisher* is flagged loudly as a possible takeover — a supply-chain
  signal no competitor surfaces, reusing the same `TeamIDLedger` the post-update watchdog
  writes — for a Homebrew cask it reconciles the watchdog's `cask:<token>` key with the app's
  real bundle id, so a cask whose publisher the watchdog has been tracking correlates as
  *unchanged/changed* instead of falsely reading as a first sighting — but **read-only** so
  inspecting never mutates the baseline), and, for Homebrew casks, whether the download is
  **checksum-verified**. Batch items with no inspectable bundle (formulae, npm, App Store)
  honestly read *"weryfikacja niedostępna"* rather than a faked verdict.
- **Co nowego** shows the real release notes for every version you are behind, not just the
  newest one, wherever the source publishes them — a Sparkle appcast or a GitHub release. When
  the feed publishes a link instead of the text, Wega fetches that page when you open the
  inspector, never during a scan. Sources that publish nothing show nothing. The advisory
  "možliwa poprawka bezpieczeństwa" badge reads the whole history, so a security fix two
  releases back is still flagged.
- **Akcje** reuses the row's own per-source update control.
- **Szczegóły** lists versions, install origin and path.

Homebrew casks also offer **Check release notes** in the inspector, even when
duplicate suppression skipped their manual checker. Fetching is deferred until requested;
only the offered Sparkle version/build or GitHub tag is shown, never a guessed newer release.

The probe runs in a `.task(id:)` that **cancels and restarts** as you change selection, so it
never blocks the list or shows a stale verdict.
