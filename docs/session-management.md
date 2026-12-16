# Session Management

How `git-wt`, `dirsesh` and `tmux` fit together in this config.

The whole arrangement rests on one chain of equivalences:

> **a branch is a worktree → a worktree is a directory → a directory is a tmux session**

Each tool owns exactly one link. `git-wt` turns branches into directories, `dirsesh`
turns directories into sessions, and `tmux` is where that is driven from. Nothing in the
middle knows about the layers on either side of it, which is why each piece stays small.

```
  git-wt            dirsesh                tmux
  ───────           ───────                ────
  branch  ──────→   directory  ──────→   session
  wt-add            at <path>            prefix + w
  wt-park           get-path             status-left
  wt-setup          init (kill hook)     session-closed
```

---

## Layer 1 — `git-wt`: branches become directories

[`git-wt`](https://github.com/ryanburda/git-wt) is a set of git external commands that
enforce one repo layout: a bare `.git` with worktrees beside it.

```
~/code/config/
├── .git/     <- bare repo              (git seed)
└── base/     <- worktree on `main`     (git seed, locked)
```

Everything under `~/code` is laid out this way, created by `git seed` from
[`repos/setup.sh`](https://github.com/ryanburda/repos). That is why the working directory
for this repo is `~/code/config/base` and not `~/code/config` — `~/code/config` is a
*container*, holding the bare repo and every worktree of it. The first worktree is always
`base`, and it is locked so nothing prunes the one that is always meant to be there.

| Command | What it does here |
| --- | --- |
| `git seed <url> [root]` | Clone into the layout above. Used by `repos` for every project. |
| `git sprout <root>` | Same layout for a project that does not exist yet. |
| `git wt-add <name> <base> [<new>]` | Add a worktree, optionally branching. Prints its path. |
| `git wt-setup <name>` | Run `<root>/.wt-setup/setup` inside a worktree (per-project prep; no hook → no-op). |
| `git wt-park <name>` | Detach HEAD, freeing the branch, keeping the directory and its setup. |

Two properties of `git-wt` are what the other layers lean on:

- **A worktree is named by its path relative to the project root**, never by git's internal
  short name, and that path is always joined onto the project root — so the same command
  from any worktree or subdirectory lands in the same place. A branch like `fix/foo` can
  live at `~/code/project/fix/foo`.
- **`wt-add` prints the absolute path on stdout.** That single line is the seam the
  session layer plugs into: `lazygit-wt add` pipes it straight to `dirsesh at`.

`wt-park` is the piece that makes a worktree-per-branch habit survivable. Git allows a
branch in one worktree at a time, so an idle worktree holds its branch hostage; parking
detaches HEAD so the branch can be deleted or moved elsewhere while the directory —
and anything `wt-setup` put in it — stays put.

---

## Layer 2 — `dirsesh`: directories become sessions

[`dirsesh`](https://github.com/ryanburda/dirsesh) is one tmux session per directory.
`dirsesh at <path>` is the only verb that matters; everything else is a way of producing a
path to hand it.

### Identity is the directory, not the name

A session is recorded against the directory it was started at
(`~/.local/state/dirsesh/sessions/<server pid>/<session id>/.dirsesh_path`), so
`dirsesh at` is idempotent: asking for a directory that already has a session switches to
it instead of opening a second one, even if the session has since been renamed.

This config leans on that hard, because **sessions are not named after anything**. The
`code` configuration below defines no `name` verb, so tmux names sessions `0`, `1`, `2`.
Where you *are* is read off the status line instead — see
[the status line](#the-status-line) — which means a session's identity never goes stale
when a branch is renamed or a worktree moves.

`dirsesh get-path <session>` and `dirsesh get-name <path>` are the two lookups that make
that work, and both are used in anger here (status line, `lazygit-wt`).

### The configuration: `~/.config/dirsesh/code_config.sh`

A dirsesh configuration is an executable that answers verbs (`glob`, `name`, `start`,
`kill`) with tmux commands. Two of them are installed, both symlinks into the `repos`
repo rather than copies:

```
~/.config/dirsesh/
├── code_config.sh   -> ~/code/repos/base/dirsesh/code_config.sh
└── nvim-tmux-wm.sh  -> ~/code/repos/base/nvim-tmux-wm/dirsesh.sh
```

`code_config.sh` claims `$HOME/code/*` — every directory under `~/code` at any depth,
which is to say *every worktree of every project*:

```zsh
case "$1" in
  glob)  echo "$HOME/code/*" ;;
  start)
    # 'code' window: nvim left, `ai` (claude) right at 35%
    # 'bg' window:   a spare shell at the same root
    # focus lands on nvim
    ;;
esac
```

So opening any worktree produces the same two-window shape, with an agent already running
beside the editor. `nvim-tmux-wm.sh` claims the narrower `$HOME/code/nvim-tmux-wm/*` and
wins there by dirsesh's longest-glob-wins rule — it builds a `nav` window and a 3×3 grid
for exercising that plugin's resize bindings. `dirsesh config-match` answers which one
claims a given directory.

Neither defines `kill`, so teardown is just dirsesh removing the state directory.

### Teardown is a hook, not a command

```tmux
run-shell "dirsesh init"
```

That one line in `tmux.conf` is the whole of dirsesh's tmux setup. It installs the
`session-closed` hook that teardown runs through — so a configuration's `kill` fires
whether the session is killed explicitly or its last pane simply exits — plus the
`session-created`/`session-closed` hooks that keep `bm-status` current.

---

## Layer 3 — tmux: the driver

### Keybindings

Prefix is `C-Space`. Everything session-shaped hangs off it:

| Key | Command | What it opens |
| --- | --- | --- |
| `d` | `dirsesh ls` (popup) | any directory under `~`, depth 8, with `$HOME/go` and the macOS media libraries excluded |
| `f` | `dirsesh git -p` | any git worktree under `~/code`, no depth limit |
| `F` | `dirsesh git -brief -fetch -filter` | only repos with something waiting (`↑↓ +- ?`), against fetched remotes |
| `w` | `dirsesh git-wt -p` | **the worktrees of the repo you are standing in** — the inner-loop key |
| `T` | `dirsesh at "$(mktemp -d)"` | a throwaway session in a fresh scratch directory |
| `b` | `dirsesh bm` (popup) | the bookmark list |
| `'` | `dirsesh bm '%%%'` | jump to a bookmark by one keypress (`command-prompt -1`) |
| `m` / `M` | `dirsesh bm-set` / `bm-rm` | set / remove a bookmark, also one keypress |
| `s` | `dirsesh switch -p` | the running sessions, minus the current one |
| `;` | `dirsesh last` | bounce back to where you came from |
| `K` | `dirsesh kill -p` | kill a session |
| `L` | `tmux-toggle-window dirsesh-logs dirsesh logs` | tail a configuration's `start`/`kill` output |
| `g` | `tmux-toggle-window git lazygit` | lazygit, in a real window (see below) |

`switch`, `kill` and `git-wt` go through `run-shell` rather than `popup -E` so their own
`-p` sizes the popup to what it is about to list, instead of tmux opening a fixed-size one
for them to run inside.

Bookmarks are the declared half of navigation, pickers the searched half. The current set
points at the projects that get opened daily:

```
b  ~/code/blink-cmp-layout.nvim/base
c  ~/code/config/base
d  ~/code/dirsesh/base
g  ~/code/git-wt/base
h  ~
r  ~/code/repos/base
```

### The status line

`status-left` is where the "which worktree am I in" question is actually answered, since
the session name is just a number:

```tmux
set-option -g status-left '#[bg=colour8]#[fg=colour3] #{session_name} #(p=$(tmux-session-path "#{session_name}"); b=$(git -C "$(dirsesh get-path "#{session_name}" ...)" rev-parse --abbrev-ref HEAD ...); ...) #(dirsesh bm-status "#{session_path}")'
```

Three things are packed in there:

1. **`tmux-session-path`** (`~/.local/bin`) asks `dirsesh get-path` where the session
   started — *not* `#{session_path}`, which drifts as panes move around. When that path is
   a worktree beside a bare repo, it prints it relative to the container's parent, so
   `/home/ryanburda/code/config/base` shows as `config/base`. That collapsing is exactly
   the `git-wt` layout showing through into the status bar.
2. **The branch**, read from the session's own directory. When the path already ends in the
   branch name (the common case, since worktrees are named after their branches) the
   branch is not repeated — the trailing segment is just recoloured, so `config/base` on
   branch `main` reads as one path with the branch highlighted rather than `config/base main`.
   Falls back to `#{pane_current_path}` when the session has no dirsesh record.
3. **`dirsesh bm-status`** appends the characters of bookmarks that have a session open,
   the current one styled differently — a live "where can I already jump to" strip. The
   `session-created`/`session-closed` hooks from `dirsesh init` are what make it update
   immediately rather than on the next `status-interval`.

### Hook coexistence

`dirsesh init` *appends* to `session-closed`, and this config's own settings machinery
claims index `50` of that array outright:

```tmux
set-hook -g 'client-session-changed[50]' 'run-shell -b "tmux-settings apply \"#{session_name}\""'
set-hook -g 'session-closed[50]'         'run-shell -b "tmux-settings reset-if-empty"'
```

Indexing keeps the two systems out of each other's way: re-sourcing `tmux.conf` overwrites
index 50 rather than stacking a second copy, and a bare `set-hook -g` is never used (it
would wipe what `dirsesh init` appended). `exit-empty off` exists for the same reason —
with it on, the server starts shutting down the instant the last session goes and runs only
the *first* entry of `session-closed`, which is dirsesh's.

The per-session settings this enables (`.` and `,` for colorscheme, font, transparency) are
the other half of "a session is a workspace": each one carries its own look, applied on
`client-session-changed`.

---

## lazygit: the worktree control panel

`prefix g` opens lazygit via `tmux-toggle-window` — a real window rather than a popup, so
copy mode, scrollback and splits still work inside it, and it returns to the previous
window when it quits.

Its worktrees and branches panels are where the two lower layers get stitched together,
through `~/.local/bin/lazygit-wt`:

| Panel | Key | Command | Effect |
| --- | --- | --- | --- |
| worktrees | `a` | `lazygit-wt add <name> <base> [<new>]` | `git wt-add` **and** open a session at the path it printed |
| worktrees | `A` | `git wt-add -d <name>` | detached worktree, no session |
| worktrees | `s` | `lazygit-wt jump <path>` | `dirsesh at` that worktree |
| worktrees | `S` | `git wt-setup <path>` | run the project's setup hook |
| worktrees | `p` | `git wt-park` | free the branch, keep the directory |
| worktrees | `d` | `lazygit-wt delete-worktree <path>` | remove worktree **and** its session |
| branches | `a` | `lazygit-wt add <new> <selected> <new>` | branch + same-named worktree + session, in one prompt |
| branches | `s` | `lazygit-wt jump-branch <branch>` | jump to the session of whichever worktree has it checked out |
| branches | `d` / `D` | `lazygit-wt delete [-f] <branch>` | branch + worktree + session, merged-check first |

`lazygit-wt` is small but carries the three rules that make this safe:

- **Worktrees are found by asking git which one has a branch checked out**, never by
  guessing a path from the branch name.
- **Anything that would kill a session asks first**, in a `display-popup` confirm; declining
  is not an error, because nothing has been touched yet. The session is killed *last*, only
  after the worktree and branch are actually gone.
- **`dirsesh at` runs before lazygit is told to quit.** Lazygit lives in a window that
  closes when it exits, taking any still-running command with it — so the jump happens
  first and the `q` keystroke is sent only once it succeeded. Outside tmux it degrades
  cleanly: `jump` says why, `add`/`delete` skip the session half.

---

## The shell half

Every picker is bound twice — once in `tmux.conf` for when a server is running, once as a
shell alias for when one is not — so the muscle memory is the same either way:

```zsh
alias ds='dirsesh'      alias d='dirsesh ls'     alias b='dirsesh bm'
alias s='dirsesh switch' alias f='dirsesh git'   alias F='dirsesh git -brief -fetch -filter'
```

The configuration itself lives in **`.zshenv`, not `.zshrc`**:

```zsh
export PATH="$HOME/.local/bin:$PATH"
export DIRSESH_LS_ROOT="$HOME/"
export DIRSESH_LS_MAX_DEPTH=8
export DIRSESH_LS_EXCLUDE="$HOME/Library:$HOME/Music/Music:...:$HOME/go:"
export DIRSESH_GIT_ROOT="$HOME/code"
export DIRSESH_GIT_MAX_DEPTH=0
```

That placement is load-bearing, not stylistic. tmux runs `popup -E` and `run-shell` through
`$SHELL -c` — neither interactive nor login — and zsh reads only `~/.zshenv` for such a
shell. Exported from `.zshrc`, these would work only as long as the tmux server happened to
inherit them, and would quietly fall back to defaults the first time the server was started
by a login script or a service manager. The same goes for `PATH`: it is why `dirsesh` is
findable from a keybinding at all.

`DIRSESH_GIT_MAX_DEPTH=0` (no limit) is what lets `prefix f` see worktrees nested a few
levels down, like `~/code/project/fix/foo`. `dirsesh git` finds repos by their `.git` —
a worktree carries a `.git` *file* — so linked worktrees appear alongside ordinary clones
while the bare container itself is skipped, having no working tree to sit in.

---

## The loops

**Start work on a branch**

```
prefix g                      lazygit
a  (branches panel)           name the branch → wt-add creates ~/code/project/<branch>
                              → dirsesh at opens a session there
                              → code_config.sh builds nvim + ai + bg
```

One prompt, and the result is a directory, a branch and a workspace that are the same thing.

**Move around**

```
prefix w     worktrees of this repo      (the inner loop: branch-to-branch on one project)
prefix f     any worktree under ~/code   (project-to-project)
prefix '     c, d, g, r, ...             (the dailies)
prefix ;     back where you came from    (most switching is a bounce between two)
prefix s     everything running
```

**Park or finish**

```
prefix g, worktrees, p        wt-park: branch freed, directory and setup kept
prefix g, branches,   d       branch + worktree + session gone, merged-check first
prefix K                      just the session; the worktree stays
```

**Scratch work**

```
prefix T     a session in a fresh mktemp -d
```

Not under `~/code`, so no configuration claims it: a bare session, which is the point.

---

## Where the state lives

| Path | What |
| --- | --- |
| `~/code/<project>/.git` | bare repo (`git seed`) |
| `~/code/<project>/<wt>` | worktrees, `base` first and locked |
| `~/code/<project>/.wt-setup/setup` | per-project worktree prep hook (untracked, per-clone) |
| `~/.config/dirsesh/*.sh` | session configurations → symlinks into `~/code/repos/base` |
| `~/.local/state/dirsesh/bookmarks/<char>` | one file per bookmark, holding a directory |
| `~/.local/state/dirsesh/sessions/<pid>/<id>/` | per-session scratch; `.dirsesh_path` is the identity record |
| `~/.local/state/dirsesh/logs/<session>/` | a configuration's `start`/`kill` output (`prefix L`) |

Session state is keyed under the tmux server's pid because session ids restart with every
server; `dirsesh init` reaps directories whose server is gone.

---

## How it gets installed

The chain is top-down, and each step depends on the one above it:

```
bootstrap  →  repos/setup.sh
                ├── git seed config            → config/setup.sh (packages, stow)
                ├── git-wt/setup.sh            → git seed needs to exist before anything else uses it
                ├── dirsesh/setup.sh           → git seed dirsesh; symlink code_config.sh, the binary, completions
                ├── nvim-tmux-wm/setup.sh
                └── git seed <everything else>
```

`git-wt` is installed second, from a throwaway clone, because every `git seed` below it
needs its commands on `PATH`. `dirsesh/setup.sh` then seeds dirsesh itself and links three
things: the configuration into `~/.config/dirsesh`, the `dirsesh` script into
`~/.local/bin`, and the zsh completion into `~/.local/share/zsh/site-functions/_dirsesh`
(named `_dirsesh` so `compinit` finds it, in `site-functions` rather than zinit's
completions directory, which does not exist yet during a fresh bootstrap).

Dotfiles are stowed from `dotfiles/common`, `dotfiles/arch` and `dotfiles/macos`, so
`tmux.conf`, `.zshenv`, `lazygit/config.yml` and `~/.local/bin/*` are all symlinks back
into this repo. Editing them from a session opened at `~/code/config/base` edits the
repo — which is the point, and also the one trap: **writing to a `~/.config` path that
stow has folded lands the file inside this repo** rather than beside the symlink.

---

## Invariants worth keeping

- **Never name a session after a branch.** Nothing here derives names; `dirsesh get-path`
  plus the status line answer "where am I", and that cannot go stale.
- **`dirsesh at` before anything that closes the window it runs in.** The `lazygit-wt`
  ordering exists for this reason.
- **Append to tmux hooks, or claim an index.** A bare `set-hook -g` on `session-closed` or
  `session-created` wipes what `dirsesh init` installed; `tmux-settings` takes index 50
  instead.
- **Keep `exit-empty off`.** With it on, only the first `session-closed` entry runs.
- **Keep `~/.zshenv` as the home for `PATH` and `DIRSESH_*`.** Popups and `run-shell` read
  nothing else.
- **Park rather than remove** when a branch needs freeing — `wt-setup` work survives.
- **Session configurations stay cheap at the top level.** Every `dirsesh at` asks every
  configuration for its `glob`.
