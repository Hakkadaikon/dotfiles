---
name: workmux
description: Run tasks in parallel git worktrees, each in its own tmux window, with workmux. Use when the user asks to start work in a new worktree, run several tasks side by side, start an agent in another worktree, check on running worktree agents, or clean up worktrees made by workmux.
---

# workmux

workmux pairs a git worktree with a tmux window. Its instructions ship with the
installed binary, so they always match the version mise installed:

```bash
workmux skill show workmux    # commands, configuration, workflows
workmux skill show worktree   # how to hand tasks to worktree agents
```

Run the first one and follow what it prints. Then apply the rules below, which
take precedence over it.

## In this environment

- workmux comes from mise (`home/.config/mise/config.toml`). If the command is
  not found, call it as `~/.local/share/mise/shims/workmux`.
- It needs tmux. Check `$TMUX` is set; outside tmux, use `--headless` or tell
  the user.
- Pass `-b` to `workmux add`, so the user's tmux view does not switch.
- `-p`, `-P` and `--fork` start another Claude session in the new window, which
  draws on the same account's usage. Ask the user before starting one, and say
  how many agents will run.
- Worktrees go to `<repo>__worktrees/` next to the repository.
- Finishing work: upstream points at its `/merge` and `/open-pr` skills, which
  are not installed here. Commit with the micro-commit skill and open pull
  requests with the pr-create skill (hymme). `workmux merge` and
  `workmux rebase` change the base branch or rewrite history: ask the user
  first.
- `workmux remove <name>` deletes the worktree, its tmux window and its branch.
  Check `git -C <worktree> status` and unpushed commits before removing.
