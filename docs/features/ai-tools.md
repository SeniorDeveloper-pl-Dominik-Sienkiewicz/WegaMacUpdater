# Features — AI Tools (Claude Code plugins)

← [All features](../features.md) · [How it works](../how-it-works.md) · [Claude Code plugin contract](../architecture/claude-code-plugin-contract.md)

The AI Tools section lists the Claude Code plugins installed for you and says which of them have a newer version in the catalog copy saved on this Mac. It reads Claude Code's files and changes nothing: it installs, updates, enables, disables and removes no plugin. The one command Wega runs is a catalog refresh, and only after you confirm it.

The section sits in the **Library** group of the sidebar, under Inventory. **⇧⌘9** opens it, and **⌥⌘I** opens its side panel. It has no search field. It is shown only when Claude Code is found on this Mac, or when you have turned its checks on by hand (see [The switch](#the-switch)).

Claude Code counts as found when either of these is true: the `claude` command is executable in `~/.local/bin/claude`, `/opt/homebrew/bin/claude` or `/usr/local/bin/claude`, or the plugin list `~/.claude/plugins/installed_plugins.json` exists. Finding it runs no process.

## What the section shows

The band at the top has the title **AI Tools**, one summary line and a **Check again** button. The summary counts the plugins, the plugins with a newer version and the plugins that need attention, for example "9 plugins · 2 with a newer version · 3 need attention". A count of zero is left out. The line under it says when the check ran and where the data comes from: "Checked today, 14:14 · from Claude Code's files on this Mac, without a network connection".

While the first read runs, the band says "Reading Claude Code data…", shows a progress bar and disables its button. A later check keeps the list on the screen and shows the normal summary in the band.

Each row is one plugin, with its name, its state and its version. The state compares the install with the catalog copy on this Mac:

- **Newer in the catalog**: the saved copy holds a higher version than the install.
- **Matches the catalog**: the versions are the same.
- **Older in the catalog**: the install is newer than the saved copy.
- **Can't tell which is newer**: both sides say something, but the two cannot be put in order, for example two different revisions, or a version against a revision.
- **Damaged catalog**: the saved copy of the catalog cannot be read.
- **Not determined**: there is nothing to compare with. For example, the catalog does not list the plugin, Claude Code does not know the catalog, the catalog lies outside `~/.claude`, or a side has neither a version nor a revision. An incomplete entry, whose key in Claude Code's list has no `@`, an empty part, a part that is a folder path, or no readable scope, also shows **Not determined**, and its details say that Wega does not know where it comes from. Rows with **Damaged catalog** or **Not determined** need attention and are not counted as newer.

A catalog that states only a revision, a commit rather than a version, gives a row that says whether the revision is the same. The revision belongs to the whole catalog, so the plugin itself may not have changed.

Selecting a row and pressing **⌥⌘I** opens the side panel. It shows the count of skills, agents and hooks, the scope and the catalog the plugin came from, and it says that Wega does not update plugins: you can do that in Claude Code, in the `/plugin` menu.

Only installs with the scope `user` become rows, that is, plugins for you in all projects. Plugins of projects and of local scopes are counted, not listed. Built-in and synchronised plugins are not installs and do not appear at all.

## Catalogs and the copy on this Mac

The comparison uses the catalog copy saved on this Mac. It does not look at GitHub or at the official catalog. An old copy can therefore hide a newer version: a plugin can read **Matches the catalog** while the real catalog already has a newer one. A catalog refresh brings the copy up to date.

Each catalog has a card with its name, its source, the date of its copy and a **Refresh catalog…** button. A catalog that is a folder on this Mac has no refresh, because there is nothing to download.

## Refreshing a catalog

A refresh is started only by your click and your confirmation. The confirmation asks "Refresh the acme-tools catalog?", says that Claude Code will download the catalog from its source, and explains two things: the saved copy of this catalog changes, and no installed plugin changes. It also says that later Claude Code may download files of newer versions by itself and, with automatic updates on, install them too. Confirm with **Refresh catalog**. The confirmation names the catalog's address only when the saved copy is a Git clone; for any other copy, such as that of the official catalog, it says "from its source".

The refresh runs Claude Code's own command, `claude plugin marketplace update <name> --json`, for that one catalog. Wega waits at most 110 seconds for it, because the command prints nothing until it ends. The command, its rating and what it writes are in the [contract page](../architecture/claude-code-plugin-contract.md#commands-and-their-ratings).

A refresh ends with one of these results:

| Result | Text in the section |
|---|---|
| Done | No message. The date and the comparison come from the check that follows. |
| Too long | "The refresh took too long, so I stopped it." |
| No command | "I didn't find the claude command, so I can't refresh the catalog." |
| Unexpected answer | "Claude Code answered in a way I didn't expect." |
| Claude Code does not know the catalog | "Claude Code doesn't know this catalog." |
| Source unreachable | "The catalog couldn't be refreshed. Check the network and your access to the source." |

A stopped refresh shows no message. A failed one adds "The catalog from 11 Dec 2026 stays." only when that catalog really is still there. Without a readable date the sentence is left out. The result stays at its catalog until the next refresh of that catalog, until the checks are turned off or until Wega quits. It is not saved.

Some refreshes are refused before any command starts, and the text at the catalog says why: the catalog's name holds characters Wega does not pass to a command, the catalog is a folder on this Mac, Claude Code does not know the catalog, the command is missing, or another refresh is still running ("Wait until I finish refreshing the acme-tools catalog.").

While a refresh runs, its row says "Refreshing the catalog…" and the refresh buttons of all other catalogs are disabled. The list, the filters, the details and **Check again** keep working. **Stop** returns the row to its normal state at once, even when the command has not started yet; a command that has started is ended: Wega asks the command to stop and ends it by force if it has not stopped after 2 seconds. A new refresh starts only once the stopped command has really ended, and a check then reads the files again. If the stop comes during the download, the old catalog copy and its date stay as they were.

### Quitting Wega during a refresh

Quitting Wega does not stop a refresh that is running. The confirmed command runs to its own end, and Wega does nothing to it. The next start reads the files as they are then, and it knows neither that command nor its result, so the section shows no "Refreshing the catalog…" and no message about it. The 110-second limit of Wega ends with Wega. Claude Code's own limit of 120 seconds still applies to the command.

## The switch

The switch is in the card "Check Claude Code plugins", which is one of the cards in Settings → **Checking & Background**. It has three states:

| Switch | Checks | Section |
|---|---|---|
| Never moved (the default) | When Claude Code is found. The switch is on when Claude Code is found and off when it is not. | Shown when Claude Code is found |
| On, set by hand | When Claude Code is found | Always shown |
| Off, set by hand | Never | Shown when Claude Code is found |

Moving the switch stores its position, and nothing returns it to the default.

- Turning it on starts a check at once.
- Turning it off stops a running check and a running refresh, empties the saved result and removes the plugin counts from the menu bar panel. Nothing from the plugins is counted from then on.
- When Claude Code is not found, the section shows no result in any state, and no check runs.
- The app's own update check, its counts, the Dock number and notifications do not depend on this switch.

## Attention states

When Claude Code is found but the plugins cannot be listed, the section shows one centred message instead of a list:

| Situation | Message |
|---|---|
| Claude Code is not found | "I didn't find Claude Code" |
| The list is absent while Claude Code is found, or the list holds no plugin installed for you | "You have no plugins yet" |
| Claude Code is found, but macOS does not let Wega read its folder | "I have no access to Claude Code data" |
| The list is damaged or in a format Wega does not know | "I can't read Claude Code data" |
| The switch is off | "I'm not checking plugins" |

A result that can no longer be read is kept and marked as old, with the sentence "This is the result from 11 Dec 2026. It may have changed." A catalog that cannot be read keeps its plugins in the list; only the values that depend on it say "Not determined". A refresh that timed out or could not reach its source leaves the list and its numbers as they were, with the message from the table above.

The file formats behind these states, and what Wega reads from each file, are described in the [contract page](../architecture/claude-code-plugin-contract.md#files-that-are-read).
