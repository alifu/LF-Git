# LF-Git

A native macOS **Git client** for everyday work in any repository, with a fast, VS Code-style **merge conflict resolver** for files of any size. Use it with every project you have: Swift, web, backend, docs, anything Git holds. Xcode `project.pbxproj` files get an extra semantic merge, but that is one feature among many, not the point.

> **Status:** v0.9 (active development). The app, the `lfgit` command line tool and the C engine work. Releases ship as a prebuilt app (Homebrew cask or zip), so you do not need Xcode to use LF-Git; the formula that builds from source remains for contributors.

## Install

```bash
brew install --cask alifu/tap/lf-git
```

Then open **LF-Git**, pick a repository on the dashboard (or **Clone** one), and work as you would in any Git client. More ways to install, update and uninstall are under [More ways to install](#more-ways-to-install).

## What you can do

- **Daily Git:** stage whole files, hunks or single lines, commit and amend, branch, merge, rebase, stash, tag, cherry-pick, bisect, fetch, pull and push, from one window. Everything runs through your own `git`, so your credentials, SSH agent, hooks and signing behave as in a terminal.
- **Clone and reopen:** the dashboard lists your recent repositories with a status chip each, clones an `https`/`ssh` address with progress (waiting and retrying when a VPN is down), and reopens the last repository at launch.
- **Rewrite history safely:** reword, edit, squash, fixup, drop and reorder commits, reword below merges without a rebase, and **Undo** the last HEAD move from the reflog.
- **See your history:** a commit graph, filters, and a diff with the **blame to its left**.
- **Resolve conflicts:** Accept Current / Incoming / Both / Base or Edit, on files from a few lines to millions, with syntax colors for Swift, Objective-C/C, JSON, YAML, Markdown and Xcode projects.
- **Watch your hooks:** the **hooks panel** shows live `pre-commit`, `commit-msg`, `pre-push` and other hook output, with your login-shell environment (`PATH`, tokens, SSH agent), and runs guardrails that would open Terminal inside the app.
- **Know what happened:** a **log panel** for every git command, and an error dialog (a third of the screen tall, scrollable, with Copy) that stays responsive even when git prints a huge log.
- **Make it yours:** light and dark mode, five accent colors, three layouts for Changes, two for Branches/History, custom commands and a command palette (⌘K).
- **From the terminal:** `lfgit` resolves conflicts, installs as `git mergetool` and a merge driver, and opens a repository in the app.

## Screenshots

| | |
|---|---|
| ![Changes](docs/images/changes.png) | ![Conflicts](docs/images/conflict.png) |
| **Changes**: staged and unstaged files in folders, a diff with selected lines (blue) ready to stage with Space or the button, *Stage Hunk* on each hunk | **Conflicts**: pick Current / Incoming / Both / Edit… for each conflict, or accept all; select and copy lines |
| ![Branches](docs/images/branches.png) | ![History](docs/images/history.png) |
| **Branches**: local and remote groups, `feature/…` folders, search, pull/push badges, double-click to check out | **History**: graph, files of a commit, and the diff with blame on its left |
| ![Branch menu](docs/images/branch-menu.png) | ![Accent color](docs/images/settings-accent.png) |
| **Branch menu** with search, new and delete | **Settings → Theme**: choose the accent color (teal by default) |

![Side menu](docs/images/side-menu.png)

The side menu on the left, the list and detail cards, and the log panel. To retake the pictures:
`xcodebuild test -scheme LF-Git -destination 'platform=macOS' -only-testing:LF-GitUITests/ScreenshotTourUITests`, then `Scripts/docs/export-screenshots.sh`.

## Languages

LF-Git supports two languages: **English** (base) and **Bahasa Indonesia**. *Planned: the app is English only today.* It will follow the macOS language setting; no extra setting is needed. Missing translations fall back to English.

## Layout

| Path | What |
|---|---|
| `LF-Git.xcodeproj`, `LF-Git/` | SwiftUI macOS app |
| `LFCore/` | Swift package: C engine (`LFCore`), Swift wrapper (`LFKit`), CLI (`lfgit`) |
| `Design/theme.json` | Theme source of truth (palette + light/dark tokens) |
| `Design/app-icon.png`, `LFCore/Scripts/gen_icon.swift` | The app icon (a merge of the Current and Incoming lanes) and the script that draws every size of it |
| `LFCore/Scripts/` | Theme generator, synthetic conflict generator |

## Build

Requirements: macOS 14+, Xcode 26 (Swift 6). Only needed to build LF-Git yourself; to use it, see [Install](#install).

```bash
# Engine + CLI
swift build --package-path LFCore
swift test --package-path LFCore
swift run --package-path LFCore lfgit --version

# App
xcodebuild -project LF-Git.xcodeproj -scheme LF-Git build
```

## The app

The window has ten sections, reachable from the grid at the top of the sidebar, with **⌃1 … ⌃0**, or from the
command palette (**⌘K**): **Changes · Branches · History · Stash · Tags · Remotes · Reflog · Worktrees ·
Submodules · Conflicts**. Everything runs through your own `git`, so credentials, hooks and signing work as in a
terminal, the **log panel** (⇧⌘L, or the terminal button in the side menu) shows what is happening, and the
**hooks panel** shows what your push and commit hooks print, including guardrails that would open Terminal.

| Section | What you can do |
|---|---|
| **Changes** | Staged and unstaged files in **collapsible sections and folders** (or a flat list; expand/collapse all; collapsed folders stay collapsed when you switch sections and come back). **Space** stages or unstages the selected files, and in the diff the selected lines (or the whole file when none is selected); stage/unstage **hunks** (the button on the `@@` row) or **single lines** (click lines, ⇧/⌘-click for several; new files too), discard (lines too), commit, amend, skip hooks (remembered per repository), ignore a file (`.gitignore` or local exclude), stash one file, file history. Diff options: ignore whitespace, context size, rename detection |
| **Branches** | **Local and remote branches in separate, collapsible groups** (the list keeps its place when you click a branch, however many there are) (remote names without `origin/`; folders for `feature/…` names; one group per remote when there are several), a **search box**, and a badge on each local branch with the commits to **pull (↓)** and **push (↑)** as of the last fetch. **Double-click** checks a branch out. The commit list, files, diff and blame are always shown: the newest commit of a branch is selected for you. Checkout, new, rename, delete (local and on the remote), merge (default / no-ff / ff-only / squash), rebase onto, reset (soft/mixed/hard), fast-forward from upstream, set/unset upstream, compare with the current branch. **Merge** and **rebase** first do a dry run and the confirmation lists the files that would conflict, with conflict counts (a rebase is checked up to the first commit that stops) |
| **History** | Graph, filter by message/author/file, or by content (**Changed text** is `git log -S`, **Changed regex** is `-G`), **reword, edit, squash, fixup, drop, move up/down**, amend an older commit with staged changes, fixup commits and autosquash, revert, **cherry-pick** (copy commits, paste on another branch), reset, detached checkout, branch/tag from a commit, **bisect**, compare any two commits, file history. A signed commit has a badge (**Verified** when git trusts the key). The **diff has the blame to its left** (who last changed each line, as of that commit; the *Blame* checkbox hides it). Select lines of any diff and **⌘C** copies them as code (without the `+`/`-` column). Select lines of a commit's diff to apply them, revert them, or cut them out of the commit |
| **Stash** | Stash all / with untracked / staged only / keep index, apply, pop, drop, rename, branch from stash, browse its diff |
| **Tags** | Lightweight and annotated tags, push, delete (local and remote), checkout, branch from tag |
| **Remotes** | Add, rename, change URL, remove, fetch, prune, browse remote branches |
| **Reflog** | Browse, checkout, reset, cherry-pick, branch; **Undo** the last HEAD move (the same button redoes it) |
| **Worktrees / Submodules** | Add, remove, open; add, update, remove submodules |
| **Pull Requests** (Remotes section or ⌘K) | GitHub (github.com) and GitLab merge requests of a remote: list open ones, open in the browser, check one out as `pr/<number>`, and create one from the current branch (it is pushed first). Uses the token saved for that exact server under **Settings › Account**; works with `https` and `ssh` remotes |
| **Git LFS** (Remotes section or ⌘K) | With `git-lfs` installed: files and whether they are downloaded, track a pattern, lock and unlock with the owner shown (**Force Unlock** is in the context menu and asks first). Committing a file somebody else locked asks first |
| **Recorded Resolutions** (⌘K, or the button under Conflicts) | Switch `rerere` on for the repository, so git reuses how you resolved a conflict; list the recorded resolutions and **Forget** one. A file resolved this way still needs **Mark Resolved** |

**Confirmations:** merge, rebase, reset, fast-forward, pull-and-merge, pull-and-rebase, cherry-pick, squash, fixup and autosquash first ask, naming what will happen (“Rebase ‘feature’ onto ‘main’?”).

**Side menu:** the sections are icon tiles down the left of the window: **Changes**, **Branches** and **History** on top, the others below a rule, with counts on the tiles (⌃1 … ⌃0 also switch). **Conflicts** appears only while files are conflicted. The log panel, Settings and the Git account sit at the bottom. The section's list and its detail are two cards beside it.

**Layouts:** Settings › Layout switches how **Changes** arranges the file list and the diff (Classic, Inline preview or Lanes), how **Branches** and **History** (with Stash, Tags and Reflog) place the commits beside the preview (Classic or Three columns), and whether the **Reflog** is a day-grouped timeline. Classic is the default, and the other layouts only change the arrangement, not what the app can do.

**Toolbar:** pills for the upstream and when it was last fetched (click to fetch; its menu pulls or reloads), a filled **"N upstream commits"** button that pulls while the branch is behind, Push with the waiting count, the project (switch to a recent repository, open, close) joined to the branch menu (a popover with a **search box**: type, press Return to switch to the first match), **Fetch**, **Pull** (fast-forward only, merge or rebase), **Push** (and **force push with
lease**) with ahead/behind counts. When the repository has a `pre-push` hook, the Push menu also has **Run pre-push
hooks** (see the hooks panel below). Fetch, pull, push and other network commands show a **Cancel** button and stop
by themselves after 5 minutes (30 minutes for a push that runs a `pre-push` hook); git never prompts for a password. A merge, rebase, cherry-pick or revert that stops
on conflicts shows a banner with **Continue**, **Skip** and **Abort**: resolve the files in Conflicts, save, and
press Continue, without a terminal.

The window follows edits made in an editor or terminal (file-system events), and **File › Open Recent** lists the
repositories you used.

**Log panel (⇧⌘L):** a panel at the bottom of the window that shows what happens, one line per event with its
time:

| Line | Meaning |
|---|---|
| ✓ / ✗ `git …` | every git command (and custom command) that ran, with its duration; ✗ when it failed |
| ▶ Started / Finished: *action* | an action you started (Fetching, Pulling, Merging…) and how long it took |
| ℹ Cancelled / stopped on conflicts / files changed outside the app | things that are not failures: you pressed Cancel, a merge waits for you in the banner, an editor or terminal changed files |
| ⚠ Failed: *action*: *reason* | what went wrong, with git's own message |

Filter by **All · Git · Actions · Problems**, copy the lines shown, clear the log, hide it, and drag its top edge to
resize it. It keeps the newest 500 lines per window. When a command fails, the error opens in a dialog one third of the
screen tall with a scrollable, selectable log and **Copy**; a very long error shows its start and its end, so the
dialog never freezes.

**Hooks panel:** when a push or commit runs one of the repository's hooks (`pre-push`; `pre-commit`,
`prepare-commit-msg`, `commit-msg`, `post-commit`), a panel opens at the very bottom of the window, below the log and all other views, with everything the hooks print,
live: their output and errors, a status (running, passed or failed, with the time), **Copy**, **Clear**, and a menu of
the last 20 runs. Show or hide it from the command palette. Nothing opens when the repository has no such hook.

* **Guardrails that open Terminal** run inside LF-Git instead. A hook that launches a check with
  `open -a Terminal check.command` (also iTerm, Warp, Ghostty, or `open check.command`) or with
  `osascript -e 'tell application "Terminal" to do script "…"'` gets the check run in place: its output shows in the
  panel between `── Terminal action: … ──` and `── finished (exit N) ──`, and no Terminal window opens. Any other use
  of `open` or `osascript` (a web page, a notification) works as usual. Settings › General › **Hooks** turns this off.
  Not caught: a hook that calls `/usr/bin/open` by its full path.
* **Run pre-push hooks** (Push menu): off pushes with `--no-verify`, skipping the `pre-push` hook. The choice is kept
  per repository, a shield on the Push button shows it is off, the log notes each such push, and **force push**
  warns that guardrails will be skipped.
* **Skip hooks** (commit box): commits with `--no-verify`, also kept per repository. `prepare-commit-msg` and
  `post-commit` still run, as git always runs them, and still show in the panel.
* Hooks get no keyboard input: a hook that waits for an answer fails instead of hanging. Colour codes are removed.
* Hooks run with your **login-shell environment** (what `~/.zprofile` and `~/.zshrc` export: `PATH`, `nvm`/`pyenv`/`asdf` shims, tokens), so a check that works in your terminal works here. The output stays visible when you switch to another app and back, and stays fast for thousands of lines.

**Custom commands:** put your own shell commands in `~/.config/lfgit/config.json`; they appear in the command
palette and run in the repository (`$LFGIT_REPO`, `$LFGIT_BRANCH` are set):

```json
{ "customCommands": [ { "name": "Prune merged branches", "command": "git branch --merged | grep -v '\\*' | xargs git branch -d" } ] }
```

**Settings (⌘,)** has a sidebar of six tabs: **General** (reopen the last repository; run hooks' Terminal actions inside LF-Git), **Account** (commit author and git server accounts), **Network** (SSL verification), **Environment** (terminal environment), **Theme** (dark mode and accent color) and **Layout** (the arrangements above). The table lists the settings with their tab:

| Setting (tab) | What it does |
|---|---|
| **Commit author** (name, email; Account) | Writes `user.name` / `user.email` to your global `~/.gitconfig`, so commits from the app and from the terminal agree. Empty fields remove the entry; an email without `@` is refused |
| **Commit signing** (Account) | `commit.gpgsign`, `gpg.format` and `user.signingkey`: sign with a GPG key or an SSH key. Saved with **Save** |
| **SSH keys** (Account) | Make an ed25519 key in `~/.ssh` (never overwrites), copy the public key, add it to the agent and keychain |
| **Verify SSL certificates** (Network) | `http.sslVerify`. On by default; switching it off shows a warning and applies to every https remote, so use it only for a server you trust |
| **Git server accounts (token, password or LDAP)** (Account) | For a server that signs in with a **personal access token** (GitHub, GitLab, Bitbucket; enter the token as the password) or a company (LDAP) account, for example an internal GitLab behind a VPN: enter the server, your username and the password or token. The password is handed to git's own credential helper (the macOS keychain; `osxkeychain` is set up if you have no helper), never stored by the app, so fetch, pull and push work without a prompt. Remove an account to forget the password. A server with a private certificate authority may also need *Verify SSL certificates* off |
| **Terminal environment** (Environment) | On by default. An app started from the Dock does not get what your shell exports, so a token login that works in a terminal can fail in the app (`gh auth` or `git-credential-manager` helpers not found, `GITHUB_TOKEN` or the SSH agent missing). The app asks your login shell once at launch (with an 8 s limit) and gives git your `PATH`, `SSH_AUTH_SOCK`, `GIT_ASKPASS`/`GIT_SSH_COMMAND`, `GH_TOKEN`/`GITHUB_TOKEN`/`GITLAB_TOKEN` and similar token variables, proxy variables and `GCM_*`. Hooks get the whole login environment (except variables that point git at a repository, such as `GIT_DIR`); git itself gets only the list above. Values are never shown or logged. The section shows which `git` is used and which names were imported; **Reload** re-reads the shell |
| **Run their Terminal actions inside LF-Git** (General › Hooks) | On by default. A guardrail hook that launches a check in Terminal gets it run inside the push or commit, with the output in the hooks panel (see above). Off: such hooks open Terminal as they would from a shell |
| **Dark mode** / **Follow system appearance** (Theme) | Dark or light for the whole app, or follow macOS |
| **Accent color** (Theme) | Green (default), Blue, Purple, Teal or Orange for buttons, the selected section/row and links; applies at once (the repository window is redrawn, so folders you had opened are closed again) |

If a push, pull or fetch fails because of a login, the error ends with a hint to add a token under Settings. Accounts are added and removed at once. Name, email and SSL are saved with the **Save** button (shown on both Account and Network) (**Revert** reloads the file); appearance applies at once.

Rewriting history works on the checked-out branch. **Reword** works anywhere in it, below merge commits too, and cannot
conflict: it leaves your files and staged changes alone. The other rewrites refuse ranges that contain merge commits; your
local edits are stashed and restored around them.

`lfgit open` (in a repository) or **File › Open Repository…** shows every conflicted file; pick one
and resolve it the way VS Code does, but on files of any size.

- Each conflict has **Accept Current · Accept Incoming · Accept Both · Accept Base · Edit · Compare**, on its header row and, for the selected conflict, in the toolbar (**Current · Incoming · Both · Edit…**). **Edit** (also a **double-click** on any line of the conflict) opens a box to write the result by hand when you need code from both sides (or something new): start from Current, Incoming, Both or Base, type, paste, select and copy, or **Copy** / **Add to Result** a whole side; Undo/Redo and a Windows-style file's line endings are kept; a
  resolved conflict stays visible with the discarded side struck through, and **Undo** is one click away.
- Lines are selectable (drag, ⇧-click, ⌘A) and **⌘C** copies them. To change lines outside the conflicts, **Open in Editor** opens the file in your default editor and the window follows the edit (the engine edits conflicts, not the rest of a multi-million-line file).
- The conflict map on the right shows where conflicts are and which are resolved; click to jump.
- **Re-merge Project** merges `project.pbxproj` object by object; binary files show both versions
  (images side by side or with a **Swipe** slider, PDFs you can scroll and select from, other files by icon and size),
  can be opened in the default app, and take *Use Current* / *Use Incoming* (a side that deleted the file is shown as such).
- Saving writes the file (open conflicts keep their markers) and, once everything is resolved, stages it.
- Light and dark mode follow the system, or choose in Settings (⌘,).

| Shortcut | Action |
|---|---|
| ⌥⌘↓ / ⌥⌘↑ | Next / previous conflict (unresolved first) |
| ⌘1 / ⌘2 / ⌘3 / ⌘4 | Accept current / incoming / both / base (in Conflicts) |
| ⇧⌘1 / ⇧⌘2 | Accept all current / all incoming |
| ⌘Z / ⇧⌘Z | Undo / redo a resolution |
| ⌘S | Save (and stage when fully resolved) |
| ⌘R | Reload (also reloads the diff on screen) |
| ⌥⌘F / ⌥⌘L / ⌥⌘P | Fetch / pull / push |
| ⌘↩ | Commit |
| ⌘K / ⇧⌘L / ⌘/ | Command palette / show or hide the log panel / shortcut list |
| ⌃1 … ⌃0 | Go to a section |
| ⌥⌘Z | Undo the last git move (reflog) |

A 2,000,000-line file with 1,000 conflicts opens in about 2.6 s from launch; rows are read from the
engine only when they scroll into view.

### Code guide

How the code is organised and which file does what (stage / unstage, hunk and line staging, selecting and copying
diff text, branches, the conflict editor, the engine) is in [docs/](docs/README.md).

### Redesigning the UI in Xcode

Every screen has a SwiftUI preview (open a view file and show the canvas, ⌥⌘↩). Views that need a repository
use `PreviewRepository` (`LF-Git/Preview/PreviewRepository.swift`, debug builds only), which builds a small sample
repository on the fly: history with a feature branch and a tag, a stash, a remote, local edits and a merge stopped on
a conflict, so lists, diffs, the graph and the Conflicts section all show real data.

| File | Previews |
|---|---|
| `Repository/RepositoryView.swift`, `SectionRail.swift` | whole window (light, dark), Conflicts sidebar; the side menu |
| `Repository/CardStyle.swift`, `ToolbarPills.swift` | cards, card header, dotted canvas, empty panes; toolbar pills |
| `Repository/RepositoryToolbar.swift`, `RepositoryDialogs.swift` | branch menu, fetch/pull/push, operation banner, bisect banner, message editor |
| `Changes/ChangesSidebar.swift`, `ChangesViews.swift` | sidebar, commit box, detail |
| `Branches/`, `History/`, `Stash/`, `Refs/` | each sidebar and detail (branches, commit list, history detail, stash, tags, reflog, remotes, worktrees, submodules) |
| `Palette/PaletteActions.swift` | command palette, command log, keyboard help |
| `Editor/EditorView.swift` | a conflicted file |
| `Settings/`, `Welcome/`, `ContentView.swift`, `Repository/SectionListSupport.swift` | settings, accounts, welcome, rows |

Colors come from `Design/theme.json` through `LFThemeToken`, so a redesign changes the tokens, not the views.

## Command line

```bash
lfgit status                          # conflicted files: type, number of conflicts, size
lfgit status --json                   # the same list for scripts and agents
lfgit mcp -C path/to/repo             # MCP server over stdio (see below)
lfgit resolve --all-current  a.txt    # also: --all-incoming, --all-both, --all-both-incoming-first, --all-base
lfgit resolve --all-incoming --stage  # no file arguments = every conflicted file; --stage runs git add
lfgit tui path/to/file                # interactive: [c]urrent [i]ncoming [b]oth [B]oth-reversed [a]ncestor [e]dit [k]eep [q]uit
lfgit install                         # register as `git mergetool` + merge driver (this repo; --global for all)
git mergetool                         # now opens lfgit's interactive resolver for each conflicted file
lfgit open [file]                     # open this repository (and file) in the app
lfgit install --attributes '*.pbxproj'   # merge project files object by object during every merge
lfgit remerge [--stage]               # already conflicted? re-merge project.pbxproj from git's index (old file kept as .orig)
```

- Binary files can take a whole side (`--all-current` / `--all-incoming`).
- `-C <dir>` works like in git. `NO_COLOR` disables colours.
- Base sections (`--all-base`, `a` in `tui`) need `git config merge.conflictStyle diff3`; the merge driver always writes diff3 markers.

### AI agents (MCP)

`lfgit mcp` lets an AI agent resolve a repository's conflicts over the Model Context Protocol. It serves one repository,
chosen when it starts. For example, with Claude Code:

```bash
claude mcp add lfgit -- lfgit mcp -C /path/to/repo
```

| Tool | What it does |
|---|---|
| `list_conflicts` | Conflicted files with type, number of conflicts and a `file_hash` |
| `get_conflict` | Current, base and incoming text of one conflict (at most 64 KiB a side) |
| `resolve_conflict` | Current, incoming, both, base or custom text for one conflict; returns the new list |
| `remerge_project` | Semantic `project.pbxproj` merge; a preview unless `dry_run` is false |
| `stage` | `git add`, only for files resolved through the server with no conflicts left |

There is no tool to push, reset, rebase or commit. A change is refused when the file changed since the agent read it,
and only files git reports as conflicted can be touched (not through symbolic links). Modify/delete conflicts are left to
you. File content reaches the agent as data, but an agent can still be misled by it: review the result before you commit.

### Xcode project files

`project.pbxproj` is merged **object by object** instead of line by line: an object changed on one
side takes that side's text, objects changed on both sides are merged field by field (build
settings key by key, file lists as ordered sets). Only real disagreements remain, as small conflict
blocks around one setting or one object, which `lfgit tui` / `resolve` can finish. Safety rules: flag
lists inside `buildSettings` are never merged as sets, a deletion the other side still uses becomes a
conflict, and files that are not in Xcode's format fall back to git's line merge.

Replayed on real merge commits of three open-source iOS apps (`LFCore/Scripts/pbxproj_corpus.py`):

| Repository | Both sides changed the project | git conflicted | lfgit resolved those |
|---|---|---|---|
| wikimedia/wikipedia-ios | 96 | 22 | 22 |
| wordpress-mobile/WordPress-iOS | 93 | 8 | 8 |
| kickstarter/ios-oss | 29 | 15 | 14 (1 broken input left to git) |

No result disagreed with the committed project in a way lfgit could have known. Known limits: a file
kept by resolving a modify/delete conflict loses its project entry (`lfgit remerge` warns), and two
differently named files that contain the same code are both kept.

### Performance

`swift run -c release lf-bench` generates a conflicted file and measures it. On an Apple-silicon Mac:

| File | Open + index + scan (warm) |
|---|---|
| 10 million lines (305 MB), 10,000 conflicts | 0.07 s |
| 100 million lines (3.1 GB), 100,000 conflicts | 0.8 s |

Files are memory-mapped and indexed sparsely (one offset per 1024 lines), so memory use stays small.

### Theme

Colors are defined once in `Design/theme.json`. After editing it, regenerate the asset catalog color sets:

```bash
python3 LFCore/Scripts/gen_theme.py          # regenerate + check WCAG AA contrast
python3 LFCore/Scripts/gen_theme.py --check  # CI: fail on drift or low contrast
```

**Accent choices** are listed under `accentChoices` in `theme.json`: each one replaces `accent`, `accentHover`, `accentSubtle`, `accentText` and `accentVivid` with a `[light, dark]` pair of palette colors. The generator writes an extra color set per choice (`lfAccentBlue`, …), checks the same contrast pairs for every choice, and generates `LFAccentChoice`. To add a color, add an entry and rerun the script; the first entry (`teal`) is the default and uses the base tokens.

### Test data

```bash
python3 LFCore/Scripts/gen_conflicts.py --lines 1000000 --conflicts 1000 --kind pbxproj --out big.generated.pbxproj
```

## More ways to install

With [Homebrew](https://brew.sh) (no Xcode needed; this installs the prebuilt app and the `lfgit` tool):

```bash
brew install --cask alifu/tap/lf-git
```

Update and uninstall:

```bash
brew upgrade --cask lf-git
brew uninstall --cask lf-git          # add --zap to also remove its settings
brew uninstall lfgit
```

Or download `LF-Git.zip` from the [latest release](https://github.com/alifu/LF-Git/releases/latest), unzip it and
drag `LF-Git.app` into `/Applications`. The zip also holds the `lfgit` command line tool; copy it to a folder in your
`PATH` (for example `/usr/local/bin`).

Then, in a repository:

```bash
lfgit --version
lfgit install                     # use lfgit as `git mergetool` (--global for every repository)
lfgit open                        # open this repository in the app
```

### "LF-Git can't be opened" warning

LF-Git isn't notarized by Apple (that needs a paid developer account), so macOS blocks it the first time you open
it. You only have to allow it once:

1. Open LF-Git. macOS shows a warning that it couldn't verify the app; click **Done**.
2. Open **System Settings › Privacy & Security** and scroll down to the **Security** section.
3. Next to "LF-Git was blocked to protect your Mac", click **Open Anyway**, then confirm with your password or
   Touch ID and click **Open Anyway** again.

Or, from the Terminal, remove the quarantine flag instead:

```bash
xattr -dr com.apple.quarantine /Applications/LF-Git.app
xattr -dr com.apple.quarantine /opt/homebrew/bin/lfgit
```

### LF-Git won't open or run

Run the check script. It only reads, and changes nothing. It tests the macOS version, the app and its quarantine flag, git, and recent crash reports:

```bash
bash Scripts/diagnose.sh
```

Without the repository, `curl -fsSL https://raw.githubusercontent.com/alifu/LF-Git/main/Scripts/diagnose.sh | bash` runs the same script. Send the output to the maintainer.

### Build from source

Only needed to work on LF-Git itself (see [Build](#build)). Homebrew can also build it for you, which needs Xcode 26 or
later and takes a few minutes; software compiled on your Mac is never quarantined:

```bash
brew install alifu/tap/lfgit
ln -sf "$(brew --prefix lfgit)/LF-Git.app" /Applications/LF-Git.app   # optional: Launchpad and Spotlight
```

Maintainers: see [RELEASING.md](RELEASING.md).

## License

MIT, see [LICENSE](LICENSE).

### Design credits

The window layout (side menu, card panes, toolbar pills) and the warm-neutral and teal palette are adapted from
**[GitButler Desktop 3.5](https://www.figma.com/community/file/1681830162435296285/gitbutler-desktop-3-5)** by
GitButler, published on the Figma Community. The alternative layouts (Inline preview, Lanes, Three columns, the Reflog
timeline and the Settings sidebar) follow the same file.

* **Usage rights:** files published to the Figma Community are shared under
  [Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/), which
  allows copying and adapting the design, commercially too, as long as credit is given, the license is linked, and
  changes are indicated.
* **Changes made:** LF-Git uses only the layout and colors. The colors were adjusted to meet WCAG AA contrast (see
  `Design/theme.json`), a dark palette was derived from them, and LF-Git's own sections, wording and SF Symbols icons
  are used. No illustrations, logos or GitButler-specific features were copied.
* **Trademarks:** "GitButler" and its logo belong to their owners. CC BY 4.0 does not cover trademarks, and LF-Git is
  not affiliated with or endorsed by GitButler.

The MIT license above covers LF-Git's code; it does not relicense the design it adapts.
