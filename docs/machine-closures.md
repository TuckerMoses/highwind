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
├── checks, VM tests, fixtures       └── flake.lock         pins highwind (and through it nixpkgs)
└── lib.mkHost, lib.mkHome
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

  home.file.".claude/CLAUDE.md".source = ../agents/myhost/CLAUDE.md;
}
```

Anything Home Manager can do may be added here (`home.file`, `home.packages`, `programs.*`).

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
