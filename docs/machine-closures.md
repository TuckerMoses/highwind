# Machine closures

highwind is a base. It contains nothing about any real machine: no host, no account, no disk, no
key. A real machine is described in a **machine closure**: a second flake, normally in a private
repository, that takes highwind as its input and adds what is specific to the machines it covers.

```
highwind (public)                    a closure repo (private), e.g. ~/machinery
├── packages, overlay                ├── flake.nix          one input: highwind
├── Home Manager module              ├── hosts/<host>/      a NixOS host: hardware, disk, the way in
├── NixOS modules (lifeline,         ├── home/<user>-<host>.nix   a user on one machine
│   safe-rebuild, host-check, ...)   ├── agents/<host>/     that machine's global agent config
├── checks, VM tests, fixtures       ├── packages/<name>.txt   package lists (see Packages)
└── lib.mkHost, lib.mkHome           └── flake.lock         pins highwind (and through it nixpkgs)
```

One closure repo per context that must not mix: personal machines in one, an employer's machines
in another. Closure repos never depend on each other; each depends only on highwind.

## What goes where

| It is... | It lives in |
|----------|-------------|
| Usable unchanged on someone else's machine (a tool, a config, a module, an option) | highwind |
| The name of a real host, account, disk, key, directory, project or tailnet | the closure |
| A machine's global agent config (`~/.claude/CLAUDE.md` and the like) | the closure, under `agents/<host>/` |
| A secret | neither, in clear text: the Nix store is world-readable. Encrypted (sops-nix or agenix) in the closure, or outside Nix |

When a closure needs behaviour the base lacks, add an option to highwind and set it in the
closure. A module or package written inside a closure is a sign it should have been an option.

**Agent global configs are per machine, and a private closure is where they belong.** A global
`CLAUDE.md` describes the machine it runs on (its paths, its rules, what the agent may touch
there), so one copy shared by every machine is wrong on all but one of them. Keep it short, keep
one per machine in `agents/<host>/`, and let the user's Home Manager file place it:

```nix
home.file.".claude/CLAUDE.md".source = ../agents/myhost/CLAUDE.md;
```

Project-level instructions stay in each project's own `CLAUDE.md`.

## A closure's flake

```nix
{
  description = "the machines themselves, built on highwind";

  # The only input. Its lock entry also pins the nixpkgs, Home Manager and disko highwind was
  # tested with, so nothing on a machine moves until this input is bumped.
  inputs.highwind.url = "github:TuckerMoses/highwind";

  outputs =
    { highwind, ... }:
    let
      inherit (highwind.lib) mkHost mkHome;
    in
    {
      nixosConfigurations.myhost = mkHost "myhost" "x86_64-linux" {
        imports = [
          highwind.nixosModules.disk-efi-btrfs   # a disk layout; the host names the disk
          ./hosts/myhost
        ];
      };

      homeConfigurations = {
        "alice@myhost" = mkHome "alice" "x86_64-linux" ./home/alice-myhost.nix;
        "alice@mac" = mkHome "alice" "aarch64-darwin" ./home/alice-mac.nix;
      };
    };
}
```

- `mkHost name system module` builds a NixOS system from highwind's modules plus `module`.
- `mkHome user system module` builds a standalone Home Manager configuration with the highwind
  module on. The name is `<user>@<host>`: `<host>` is the short host name, and **every Mac is
  called `mac`** (a Mac's network name changes with the network it is on).

### A user

```nix
# home/alice-myhost.nix
{ config, pkgs, ... }:
{
  highwind.linkMode = "store";                                # configs come from the build
  highwind.flake = "${config.home.homeDirectory}/machinery";  # where highwind-switch finds this repo
  highwind.interactiveShell = pkgs.zsh;                       # optional: keep bash as the login shell
  highwind.packageLists = [ ../packages/common.txt ../packages/hardware.txt ];   # see Packages

  home.file.".claude/CLAUDE.md".source = ../agents/myhost/CLAUDE.md;
}
```

Anything Home Manager can do may be added here (`home.file`, `home.packages`, `programs.*`).

## Skill sets

`highwind.skills.<name> = { source = <folder>; enable = true; }` links a folder at
`~/.claude/skills/<name>` (the only place the module knows a harness's directory, so another
harness is one line there). A source is a folder with a `SKILL.md` (one skill) or a
`.claude-plugin/plugin.json` (a plugin of skills; Claude Code loads it as `<name>@skills-dir`).
A linked plugin loads whole: tested on Claude Code 2.1.332 with a throwaway plugin, its skill,
command, agent, SessionStart hook and stdio MCP server all took effect. So a plugin you link brings
its hooks and servers with it; read them first. An entry with
neither file is refused when the closure is evaluated. In store mode every link is a read-only
store link; in checkout mode highwind's own skills link into `highwind.checkout`. A path that
exists and is not a Home Manager link stops the switch: move it away first (on a machine where
the `skills` CLI placed `herdr` or `tuicr`, that is those two).

```nix
highwind.skills.mine.source = ../skills/mine;   # a skill of this closure
highwind.skills.tuicr.enable = false;           # one the base would link
```

**The base** links the skills of the tools it installs, each with its own switch: `herdr` and
`tuicr` (from the tools' own repositories, at the tags of the releases the base ships: Apache-2.0
and MIT) and highwind's two project skills `add-machine-closure` and `install-nixos`.

**The opinionated set** is a second module, `highwind.homeManagerModules.opinionated`, that
`mkHome` does not import. A closure opts in, and any entry has its own switch:

```nix
mkHome "alice" "x86_64-linux" {
  imports = [ highwind.homeManagerModules.opinionated ];
  highwind.opinionated.enable = true;
  highwind.skills.frontend-design.enable = false;
}
```

It links `claude-materia` and `vault` (`TuckerMoses/claude-materia`, MIT), `skill-creator` and
`frontend-design` (`anthropics/claude-plugins-official`, `plugins/<name>`, Apache-2.0) and
`mattpocock-skills` (`mattpocock/skills` at the commit the official marketplace pins, MIT; the
repository root is the plugin and its `plugin.json` lists what it exposes, so `in-progress`,
`deprecated` and `misc` do not load). All three sources are highwind inputs (`flake = false`),
pinned in highwind's `flake.lock`, so they move when the closure bumps highwind. To move one
without that, pin it in the closure and make highwind follow:

```nix
inputs.claude-materia = { url = "github:TuckerMoses/claude-materia"; flake = false; };
inputs.highwind.inputs.claude-materia.follows = "claude-materia";
```

then `nix flake update claude-materia` moves only that input. The same works for
`claude-plugins-official` and `mattpocock-skills`. If the closure also has the plugins installed
from a marketplace, uninstall them in the same step, or they load twice.

The same module also carries a **tool set**: package lists in highwind
(`nix/home-manager/opinionated/<group>.txt`, read like a closure's own lists), in groups, each with
a switch. A closure takes a group, minus any single tool, and adds its own through its own lists:

```nix
highwind.opinionated.enable = true;
highwind.opinionated.skills.enable = false;           # tools only: skills installed some other way
highwind.opinionated.packages.general.enable = true;  # on by default: everyday command-line tools
highwind.opinionated.packages.hardware.enable = true; # off by default: embedded and hardware work
highwind.opinionated.packages.exclude = [ "yazi" ];   # one tool of a group, left out
```

- An exclusion that names nothing in an enabled group fails the evaluation, so a typo shows.
  Exclusion exists only here: a closure's own lists need none, since deleting the line is the
  exclusion.
- A closure list that names a tool the set already installs gets a warning at each switch; the
  line can go.
- Where a tool of the set and the base ship the same file, the base's copy wins (the set is low
  priority). For licence man pages that is harmless; the `opinionated` check fails if a *program*
  of the set would be shadowed by a different one of the base.
- `highwind-pkg add` refuses a tool the set installs (naming the group) or excludes (pointing at
  the exclude line). `highwind-pkg remove` of a tool only the set installs prints the
  `exclude` line to set instead. `highwind.opinionated.packages.provided` (read-only) is what the
  groups install on this machine.
- To promote a tool to every machine that takes the set: a highwind pull request adding its line
  to a group. `highwind-pkg add` stays the quick local route.

Two more pieces come with the set, each with its own switch: git's configuration
(`highwind.opinionated.git.enable`: delta, histogram diffs, three aliases; the identity stays in
`~/.gitconfig`) and a Claude Code status line (`highwind.opinionated.claude.statusLine.enable`:
herdr agent name, folder, git state, context use, model). The status line is only the script, at
`~/.claude/statusline-command.sh`. Claude Code runs it once `~/.claude/settings.json` has this
entry, which the machine adds itself, since Claude Code rewrites that file and highwind leaves it
alone:

```json
"statusLine": { "type": "command", "command": "bash \"$HOME/.claude/statusline-command.sh\"" }
```

Switch it off on a machine where something else already places that file.

## Packages

The command-line tools a person wants are personal, so their list lives in the closure; the
mechanism lives in highwind. A list is a plain-text file, one nixpkgs attribute path per line:

```
# packages/common.txt
ripgrep
fd
python312Packages.grip   # a trailing comment is fine
```

A line may start with `unstable.` (`unstable.uv`) to take that one tool from nixpkgs-unstable.
Use it when the stable release is older than the version a machine already ran and the tool
keeps state on disk: a tool that has upgraded its database or cache may refuse an older binary.

- `packages/common.txt` holds what every machine of the closure gets; other files are per machine
  or per purpose (`hardware.txt` for the tools of a machine with that hardware, say). Each user's
  file names the lists it wants in `highwind.packageLists`.
- Packages come from the nixpkgs the closure pins (through highwind's lock). An attribute nixpkgs
  lacks stops the evaluation with the file and line; a package not built for this system
  (its `meta.platforms`) is skipped with a warning, so one list can serve a Mac and a Linux
  machine. Unfree packages stay refused unless allowed by name (below).
- Compilers and language runtimes do not belong here: they go in each project's own dev shell
  (a `flake.nix` with a `devShell`, entered by direnv's `use flake`).

`highwind-pkg` edits the lists and switches, the way `brew install` would. Never use
`nix profile install` or `nix-env -i`: Home Manager owns the user's profile.

```bash
highwind-pkg add ripgrep fd            # check each in the pinned nixpkgs, add, highwind-switch
highwind-pkg add nvtop --list hardware # packages/hardware.txt instead of common.txt
highwind-pkg remove fd                 # delete the line, highwind-switch
highwind-pkg list                      # what common.txt names
highwind-pkg search ripgrep            # nix search in the pinned nixpkgs
```

An unfree package (nixpkgs' `meta.unfree`: Obsidian, Google Chrome) is allowed by name in
`packages/unfree.txt`, one name per line, read through `highwind.unfreeLists`. The name is
the package's without its version (`lib.getName`: `obsidian`), which is usually its attribute.
Every unfree package not named stays refused, so the file is also the record of which
proprietary software the closure chose.

```nix
highwind.unfreeLists = [ ../packages/unfree.txt ];   # in the user's file; create and git add the file
```

```bash
highwind-pkg add obsidian            # refused: says to use --unfree
highwind-pkg add --unfree obsidian   # obsidian into unfree.txt and common.txt, then switch
```

`highwind.unfreeLists` sets the configuration's `nixpkgs.config.allowUnfreePredicate`; do not
also set that option, as one would replace the other. `remove` leaves a name in `unfree.txt`
(another list may still want it) and says so.

It finds the closure as `highwind-switch` does, but with no `~/highwind` fallback (the base has
no list). The list must already exist, be tracked by git and be read by the configuration;
otherwise it says how to start one. An attribute is checked through the configuration itself
(`homeConfigurations."<user>@<host>".pkgs`), so the answer matches what the switch builds. A
sorted list stays sorted. If the switch fails, the list is put back as it was. It never commits:
it ends with the `git -C <closure> commit` line to run after reviewing the change.
`--no-switch` edits the list only; `--config` and `--flake` are as for `highwind-switch`.

## Shells

The Home Manager module also turns on, each with an option to turn it off:

- `highwind.direnv.enable`: direnv with nix-direnv. The repo's `.zshrc` runs its hook.
- `highwind.nixFlakes.enable`: `nix-command` and `flakes` in `~/.config/nix/nix.conf` (a NixOS
  host enables both for the whole system already). Home Manager stops at an existing
  `~/.config/nix/nix.conf` it did not place: move that file aside, or turn the option off.
- `highwind.nixpkgsRegistry.enable`: `nixpkgs` in the user's flake registry
  (`~/.config/nix/registry.json`) is the nixpkgs highwind is locked to, so
  `nix shell nixpkgs#foo` uses the release the machine was built from. For a newer package, name the
  branch: `nix shell nixpkgs/nixpkgs-unstable#foo`. An entry added with `nix registry add` is in
  the same file: run `nix registry remove nixpkgs` and move the file aside before the first switch.

Home Manager never takes over `~/.bashrc` or `~/.bash_profile` (SSH logins depend on them). A
user who logs in with bash adds these two lines to `~/.bashrc` for the shared aliases
(`~/.config/highwind/aliases.sh`, also sourced by `.zshrc`) and direnv:

```bash
[ -r ~/.config/highwind/aliases.sh ] && . ~/.config/highwind/aliases.sh
command -v direnv >/dev/null && eval "$(direnv hook bash)"
```

### A host

```nix
# hosts/myhost/default.nix
{ config, ... }:
{
  imports = [ ./hardware-configuration.nix ];   # from nixos-generate-config on the machine

  networking.hostName = "myhost";
  disko.devices.disk.main.device = "/dev/disk/by-id/<the disk>";

  lifeline = {
    user = "alice";
    authorizedKeys = [ "ssh-ed25519 ..." ];
    installDiskModel = "<model string lsblk prints>";
    flakeDir = "/home/${config.lifeline.user}/machinery";   # safe-switch builds from this checkout
    # Off unless set: a machine reached over a tailnet turns it on.
    # tailscale.enable = true;
    # tailscale.ssh = false;              # null leaves Tailscale SSH as set on the machine
  };
}
```

What the base modules do, the install, the rebuild tools and the lockout drills:
`nixos/README.md`.

## Using it

```bash
highwind-switch              # build and activate this user's environment (no root)
highwind-switch --dry-run    # list what would change
highwind-switch --rollback   # back one generation
highwind-pkg add ripgrep     # add a package to packages/common.txt and switch (see Packages)
safe-switch                  # on a NixOS host: the system; then safe-confirm from a NEW login
```

`highwind-switch` finds the closure through `--flake DIR`, then `$HIGHWIND_FLAKE`, then the path
`highwind.flake` recorded in `~/.config/highwind/flake`, then `~/highwind`. The first switch on a
machine, before anything is installed:

```bash
nix run github:TuckerMoses/highwind#highwind-switch -- --flake ~/machinery --dry-run
nix run github:TuckerMoses/highwind#highwind-switch -- --flake ~/machinery
```

Commit before switching: a flake sees only files git tracks.

### Trying a change first

Three tools, each working for any closure and naming no machine, let a change be tried before
it reaches a machine:

```bash
highwind-switch --sandbox                 # this user's real configuration, in a throwaway home
highwind-switch --sandbox --herdr         # ... with a herdr server of its own, attached
highwind-switch --sandbox --base ~/highwind -- zsh -ic 'v --version'   # an unmerged base change
highwind-pkg try yazi unstable.uv         # a shell with packages from the pinned set
host-vm                                   # on a NixOS host: its own system, booted as a VM
```

- **`highwind-switch --sandbox`** builds the closure's `"<user>@<host>"` with only
  `home.homeDirectory` changed to a new directory under `/tmp`, activates it there and opens its
  shell there (or runs the command after `--`). Left out, because they would reach the real
  session: launchd agents and macOS `defaults` (written through cfprefsd to the real user's
  preferences whatever `HOME` says) and the starting of systemd user services. It refuses to run
  against the real home, checks after the activation that the real home's Nix profiles did not
  move, and removes the directory on exit (`--keep` leaves it). Paths the closure derives from
  `home.homeDirectory` follow the throwaway home (`highwind.flake` among them). `--herdr` starts
  a herdr server whose socket must be inside that home, with the plugins the activation linked.
  It isolates files and sockets; it is not a security boundary. The sandbox program comes from the
  highwind the closure pins (`nix run --inputs-from <closure> highwind#sandbox`; the closure's input
  must be called `highwind`), or from `--base`, and is fetched the first time it is used, so
  `highwind-switch` itself stays small.
- **`highwind-pkg try <attr>...`** checks each name as `add` does, then opens `nix shell` on
  the configuration's own `pkgs` (`-- COMMAND` runs one command instead). Nothing is installed,
  no list changes, nothing switches.
- **`host-vm`** is on every host made with `lib.mkHost` (`nixos/README.md`, "Trying a change in
  a VM").

### Taking a change from the base

A closure pins a commit of highwind. A change merged to highwind reaches a machine when the
closure bumps that pin:

```bash
nix flake update highwind    # in the closure; read the diff of flake.lock, commit it
highwind-switch              # and safe-switch on a NixOS host
```

That bump is the only thing that moves a kernel, Tailscale or any tool version, and it moves them
together when highwind's own lock moved. On a remote host treat it like any system change:
`safe-switch`, then confirm from a new login.

highwind's own lock moves once a week, by a pull request: the workflow
`.github/workflows/flake-bump.yml` runs `nix flake update`, runs every check on the result, and keeps
one rolling pull request titled "flake.lock: weekly update" whose description lists each input and
each package version that moved, and says whether a NixOS host needs a reboot. Nothing reaches a
machine until the owner merges it and a closure bumps its pin. After merging:

1. In the closure: `nix flake update highwind` (or the closure's own bump script), commit the lock.
2. `highwind-switch` for each user.
3. On a NixOS host: `trial-boot` when the description says the kernel or the NVIDIA driver moved,
   else `safe-switch`; then `safe-confirm` from a new login.

To try a base change before it is published, build the closure against a local checkout of the
base: `highwind-switch --base ~/highwind` (for a system:
`nix build --override-input highwind ~/highwind <closure>#nixosConfigurations.<host>.config.system.build.toplevel`).

### A private repository on a remote host

`safe-switch` builds from the closure's checkout on the host, so the host needs to pull a
private repository. Give the host a read-only deploy key for the closure repo (a key that opens
that one repository and nothing else), not a personal token. highwind itself is public and is
fetched without credentials.

## Starting a new closure repo

For a new context (a first machine at a new employer, say). The project skill
`/add-machine-closure` walks through this and the per-machine steps; `/install-nixos` covers
putting NixOS on a machine.

1. Create a **private** repository and clone it where the machine's users will keep it (for
   example `~/machinery`).
2. Add `flake.nix` as above with no hosts or users yet, and run `nix flake lock`.
3. Add the first user (`home/<user>-<host>.nix`, one `mkHome` line), commit, dry-run, switch.
4. Add `agents/<host>/CLAUDE.md` for that machine and link it from the user's file.
5. Only if the machine runs NixOS: add `hosts/<host>/` and follow `nixos/README.md`.
