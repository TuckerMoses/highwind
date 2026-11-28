---
name: add-machine-closure
description: Put a machine or a user on highwind by adding it to a machine closure (a private flake built on highwind), or start a new closure repo for a new context such as a work machine. Covers choosing the closure repo, the per-user Home Manager file, the machine's global agent config, the first highwind-switch with its dry run and collision handling, verification, and rollback. Use when the user says "set up this machine", "add this machine to highwind", "add a user", "new machine", "new closure", "set this up for work", "extend highwind to <machine>", "/add-machine-closure", or asks how a machine gets highwind. Not for putting NixOS on a machine (that is /install-nixos, which hands back here for the user's environment).
user-invocable: true
argument-hint: "[<user>@<host>] [--new-repo]"
---

# Add a machine closure

Bring one user on one machine onto highwind. The reference for everything named here is
`docs/machine-closures.md`: read it first. This skill is the order of work, who does each step,
and where to stop.

**The outcome:** the closure repo has `home/<user>-<host>.nix`, one `mkHome` line, and
`agents/<host>/` for the machine's global agent config; the user's environment is a Home Manager
generation built from it; a fresh login shell is clean; the way back has been stated.

## Rules that hold throughout

- **Nothing real goes into highwind.** Host names, account names, keys, disks, the owner's
  directories and the agent's global config go in the closure. If the closure needs behaviour the
  base lacks, stop and propose an option in highwind first.
- **One closure repo per context.** Personal and work machines never share one, and closures
  never import each other. Ask which context the machine belongs to if it is not obvious.
- **No secret in clear text** in either repo: the Nix store is world-readable.
- **Never `nix profile install` or `nix-env -i`.** Home Manager owns the profile; either breaks
  `highwind-switch`.
- **Never activate for someone else.** `highwind-switch` is run as the user whose environment it
  is. On a machine reached over SSH, never touch its system here (no `safe-switch`): this skill is
  the user layer only.
- **Never delete what is in the way.** A file that collides is moved aside with a dated name, and
  the move is reported.
- The owner types passwords and runs anything that asks for one (the Nix installer's `sudo`).

## 1. Establish the facts

Collect, by running commands on the machine, not by assuming:

| Fact | How |
|------|-----|
| User | `id -un` |
| System | `uname -sm` → `x86_64-linux`, `aarch64-linux`, `aarch64-darwin` |
| Host name in the flake | `uname -n` up to the first dot; **`mac` on any Mac** |
| Login shell | `echo $SHELL` (on Linux reached by SSH, keep bash and set `highwind.interactiveShell`) |
| Nix present | `command -v nix` or `/nix/var/nix/profiles/default/bin/nix` |
| What already manages the home | Stow links, another Home Manager, a dotfile manager, Homebrew |
| The closure repo | which one, whether it is cloned on this machine, and where |

Report these and the plan before changing anything.

## 2. The closure repo

- **It exists:** make sure this machine has a clone at the path the users will keep (the same
  path on every machine helps, for example `~/machinery`).
- **It does not exist** (`--new-repo`, a first machine in a new context): follow "Starting a new
  closure repo" in `docs/machine-closures.md`. The repository must be **private**. Creating a
  repository on the owner's account is outward-facing: confirm the name and the account first.

## 3. Nix on the machine

If Nix is missing, the owner installs it (the official multi-user installer; it asks for his
password). On macOS, add the block from `docs/mac-cutover.md` step 6 to the end of `~/.zprofile`
so a system update cannot disconnect Nix. Do not continue until `nix --version` works in a new
shell.

## 4. Write the user

1. `home/<user>-<host>.nix` in the closure: `highwind.linkMode = "store"`, `highwind.flake` (the
   closure's path, built from `config.home.homeDirectory`), `highwind.interactiveShell` where the
   login shell stays bash, and anything specific to this machine.
2. One line in the closure's `flake.nix`: `"<user>@<host>" = mkHome "<user>" "<system>" ./home/<user>-<host>.nix;`
3. `agents/<host>/CLAUDE.md`: this machine's global agent config, short, about this machine
   (its paths, what an agent may and may not touch there). Link it from the user's file with
   `home.file`. If a global config is already placed by something else, that owner must release
   the path first: say so and leave the link out until it has.
4. `git add` the new files (a flake sees only tracked files). Do not commit yet.

## 5. Dry run, then stop

```bash
nix run github:TuckerMoses/highwind#highwind-switch -- --flake <closure> --dry-run   # first time
highwind-switch --dry-run                                                            # afterwards
```

Read all three parts of the output: files, packages, **collisions**. For each collision say what
owns the existing path and how it will be moved aside (`<path>.pre-highwind-<date>`), or which
tool must release it (Stow: unstow that package; another manager: its own removal).

**Stop here and show the owner** the file list, the collisions and their handling, and the way
back (step 8). Continue only on his go-ahead.

## 6. Switch

Move the collisions aside, then run `highwind-switch` (the `nix run` form the first time) as the
user. If it fails part-way, Home Manager has changed nothing it cannot undo: read the error, fix
the cause, run it again. Do not work around a failure by deleting files.

## 7. Verify

- A **new login shell** starts with no errors (`zsh -lic exit`, or a new SSH login).
- `command -v` of three tools highwind provides resolves into `~/.nix-profile/bin`.
- `cat ~/.config/highwind/flake` prints the closure's path; `highwind-switch --dry-run` now
  reports no change.
- herdr, if it runs here: its server reloaded the config by itself; never restart the owner's
  server, never run `herdr plugin ...` by hand.
- On a machine reached over SSH: a **second** SSH login still works before the first is closed.

Then commit the closure (the user file, the flake line, `agents/<host>/`, `flake.lock` if new).

## 8. The way back

Say it before the switch and again in the final report: `highwind-switch --rollback` returns to
the previous generation; before a first generation exists, removing the links Home Manager made
and restoring the `.pre-highwind-<date>` files returns the machine to where it was. Leave the
moved-aside files in place; the owner deletes them when he is satisfied.

## Final report

The facts from step 1, the files added to the closure, what was moved aside and where, each
check from step 7 with its result, the way back, and anything left for the owner (for example a
global agent config still owned by another tool).
