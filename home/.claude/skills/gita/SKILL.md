---
name: gita
description: Check and operate on many git repositories at once with gita. Use when the user asks for the state of all (or several) of their repositories, which repos have uncommitted or unpushed work, or to fetch, pull or run a git command across several repos.
---

# gita

gita keeps a list of repositories and runs git across them from any directory.
It comes from mise (`home/.config/mise/config.toml`); if the command is not
found, call it as `~/.local/share/mise/shims/gita`.

## Registering repositories

The list lives in `~/.config/gita/repos.csv`. Run `gita ls` first. If it is
empty, ask the user which directories to add before running any of these,
since they write that file:

```bash
gita add -n <path>...     # dry run: show what would be added
gita add <path>...        # add the given repositories
gita add -a <dir>         # add every repository under <dir>, grouped by folder
gita group add -n <group> <repo>...   # name a set of repos
```

The user's repositories are under `~/repos/` (`hakkadaikon/`, `oss/`, `study/`).

## Reading state

```bash
gita ll [<group>]         # one line per repo: branch, status marks, last commit
gita ll -C                # the same without colors
gita ls <repo>            # path of one repo
gita super <repo> status -sb   # exact ahead/behind for one repo
```

In `gita ll`, the marks in brackets are `+` staged, `*` unstaged, `?` untracked
and `$` stashed. Ahead or behind the remote is shown **only by the branch name's
color** (purple ahead, yellow behind, red diverged, white no remote), and it
goes by the last fetch. To report unpushed work, run `gita fetch` first, then
check each repo with `gita super <repo> status -sb` instead of reading colors.

## Running commands

```bash
gita fetch [<repo>...]                 # safe: updates remote refs only
gita super <repo>... <git args>        # any git command in those repos
gita shell <repo>... <command>         # any shell command in those repos
```

With no repo names, `super`, `shell`, `pull`, `push` and the rest act on
**every** registered repo. Before running `pull`, `push`, `merge`, `rebase`,
`reset`, `clean`, `stash` or anything that changes a working tree across repos,
show the user the list of repos it will touch and get approval.

The permission deny rules and the git-guard hook match the command text, and
the text here starts with `gita`, so they do not stop `gita super <repo> push
--force` or `gita super <repo> reset --hard`. Never run those.
