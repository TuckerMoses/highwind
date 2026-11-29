---
name: build-proposals
description: Take one highwind change that can only be proven on a real machine (an open pull request, usually a draft labelled needs-real-machine) through the pre-live round and, with the owner's approval, the live one, and report the result on the pull request. Pre-live means highwind-switch --sandbox (the closure's real configuration in a throwaway home, --herdr for herdr changes), highwind-pkg try and host-vm; live means highwind-switch, or safe-switch on a NixOS host. Use when the user says "build the proposals", "try PR <n> on this machine", "build issue <n>", "/build-proposals", or asks what is waiting for a real machine.
user-invocable: true
argument-hint: "[<pull request number>] [--dry-run]"
---

# Build proposals (what still needs a real machine)

**The model.** A pull request is the proposal: merged accepts it, closed rejects it (`CLAUDE.md`,
"How changes arrive"). Most pull requests need nothing from this skill: CI builds every check on
three systems. This skill is for the rest, the changes that only live sessions on a real machine
can show: a herdr summarizer label, a key binding through Ghostty and herdr, a daemon that keeps
running, a host's system booting. It takes **one** at a time.

- With a number: that pull request.
- With none: list open pull requests labelled `needs-real-machine` (the scout leaves real-machine
  work as such drafts) and ask which one. An open `needs-real-machine` issue means no draft exists
  yet: write it as in step 1, or leave it to the scout's next run.
- `--dry-run`: stop after step 2 and change nothing.

Read `CLAUDE.md` first. Its rules bind every step, above all: worktrees by hand (never
`EnterWorktree` when the work spans this repo and a machine closure), never `nixos-rebuild`,
never `safe-confirm`, never against the owner's running herdr outside a sandbox, never a herdr
plugin pin.

## 1. What is being tried

- A **pull request**: fetch it and read its description and diff. Note what it claims and what it
  says a real machine has to show.
- An **issue** with no draft yet: skip it if a comment's first line starts `In progress:` (someone has
  started it), unless that mark has lapsed (older than two weeks, and no open pull request references
  the issue); otherwise mark it first with a comment `In progress: feat/<name>`. Read it; its first
  lines say what closes it. Write the change on a plain branch
  (`feat/<name>`) in a worktree made by hand (`git worktree add .claude/worktrees/<name> -b feat/<name>
  origin/master`), with a flake check that fails without it (shown failing on a broken input, as
  `CLAUDE.md` requires), push it and open a pull request that says `Closes #<n>`. Then continue with
  that pull request.

State, in three lines: what a real machine must show, on which machine, and the pre-live tools that
show it.

## 2. Pre-live

Nothing here touches the real home or the running system. Build against the pull request's branch
with `--base <worktree>` (the machine closure's own pin stays where it is):

| The change is to | Pre-live |
|---|---|
| a user's environment (configs, tools, skills, scripts) | `highwind-switch --sandbox --base <worktree> -- <command that shows it>` |
| herdr, its plugins or the summarizer | the same with `--herdr` (its own server; the real one is never touched) |
| a package | `highwind-pkg try <attr>` |
| a NixOS host's system | `host-vm --base <worktree>` |

Run the pull request's own checks too (`nix build .#checks.<system>.<name>` in the worktree).
Record each command and its result. A failure here is a finding: report it on the pull request
and stop. Do not fix someone else's pull request unless the owner asks.

## 3. Live, only with the owner's approval

Ask the owner in this session, naming what goes live and how to undo it. The approval covers that
one switch on that one machine.

- User layer: `highwind-switch --base <worktree> --dry-run` first (no collisions, nothing lost),
  then `highwind-switch --base <worktree>`. Undo: `highwind-switch --rollback`.
- A NixOS host: `safe-switch` (or `trial-boot` when it says so), built from the closure with the
  base overridden as the owner directs. Stop there: the owner runs `safe-confirm` from a new login.
- Then show, on the live machine, what step 1 said a real machine must show.

## 4. Report on the pull request

One comment: what was tried, where, each command and its result, what the live round showed (or
why it was not run), and what is still unproven. Remove the `needs-real-machine` label, and mark a draft ready, only
when the live round showed it. Never merge.
