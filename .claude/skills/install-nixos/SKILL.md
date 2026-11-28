---
name: install-nixos
description: Put NixOS on a machine using highwind's base modules, with the host defined in a machine closure, and take it from bare hardware to a machine that can be left unattended and changed remotely without lockout. Covers preparing the host definition, rehearsing in a VM, the install itself, joining a tailnet where the host uses one, host-check, and the lockout drills. Use when the user says "install NixOS", "put NixOS on <machine>", "add NixOS to this machine", "set up a new NixOS host", "reinstall <host>", "/install-nixos", or asks what it takes to make a machine a highwind NixOS host. Not for a user's environment alone (that is /add-machine-closure) and not for changing a host that already runs (nixos/README.md, "Changing a machine over SSH").
user-invocable: true
argument-hint: "<host> [--rehearse-only]"
---

# Install NixOS on a machine

`nixos/README.md` is the manual: its sections "A host", "Installing a host" and "Before leaving
it unattended" hold every command. Read it fully first. This skill is the protocol around those
commands: the gates, who performs each step, and what must be true before the next one.

**The outcome:** the host is in the closure repo (`hosts/<host>/`, one `mkHost` line), NixOS runs
on the machine from it, `host-check` ends with "all passed", every drill in "Before leaving it
unattended" has been run and recorded, and the closure on the machine is a real clone.

## Who does what

Installing erases a disk and happens at a keyboard. The agent prepares, checks and records; the
owner does everything physical and everything that needs a secret.

| Agent | Owner |
|-------|-------|
| Writes the host definition; evaluates and builds it | Flashes the stick, changes firmware settings, boots the installer |
| Rehearses the install and the drills in a VM | Types every password (installer, root, Wi-Fi) |
| Reads the disk list with the owner and states which disk will be erased | Types the disk's model at `install.sh`'s prompt |
| Runs `host-check`, starts each drill, records results | Cuts power, powers the router, logs in from another network |
| Never runs `safe-confirm` unless the owner said so for that change | Runs `safe-confirm` from a new login |

## Rules that hold throughout

- **The host lives in the closure**, never in highwind (`/add-machine-closure` and
  `docs/machine-closures.md` say what a closure is). No secret in either repo.
- **Never activate a config directly** on a running host: no `nixos-rebuild switch|boot|test`.
  After the install, every change is `safe-switch` or `trial-boot`.
- **`nix flake update` only on purpose:** it moves the kernel and, where used, Tailscale together.
- **Do not stop or restart** sshd, tailscaled, NetworkManager or the firewall, and do not reboot,
  outside a drill the owner has agreed to.
- **`lifeline.nix`'s guard is not negotiable.** A change it rejects is not worked around by
  overriding the guard.
- A machine with another operating system on a second disk: that disk is never the target, and
  the README's check that the other system boots from its own disk alone comes first.

## Gate 0: decide the shape

Settle with the owner, and write the answers into the host file's comments:

1. Which closure repo, the host's name, the admin account, the SSH keys that may log in.
2. **How it is reached.** Tailscale is off unless the host sets `lifeline.tailscale.enable`. A
   machine that will be administered from outside its own network needs it (or another way in the
   owner names); `lifeline.tailscale.ssh` is `false` where SSH keys are the identity layer.
3. Wired or Wi-Fi (Wi-Fi needs `wifi-profile.sh` before the first reboot).
4. Desktop or headless (`desktop.*`, each off by default; remote desktop needs Tailscale).
5. Which disk, and what else is in the machine that must survive.

## Gate 1: the host definition evaluates

Write `hosts/<host>/default.nix` and the `mkHost` line from the README's "A host". The disk
device and `hardware-configuration.nix` are placeholders until the installer session; everything
else is final. Then, on a machine with Nix:

```bash
nix eval --raw <closure>#nixosConfigurations.<host>.config.system.build.toplevel.drvPath
```

It must evaluate. An assertion from `lifeline.nix` here is the guard doing its job: fix the host.

## Gate 2: rehearse in a VM

Before the real disk: the README's "Testing in a VM", on the machine's architecture. Install the
`vm-<arch>` fixture and run `nixos/test/drills.sh <arch>`. All drills must pass. With
`--rehearse-only`, stop here and report.

This proves the base modules and the installer; it does not prove this machine's firmware,
watchdog or boot order. Those are Gate 5.

## Gate 3: the install (owner at the keyboard)

Follow "Installing a host" step by step. The agent's part:

- Before step 7, state in one sentence **which disk will be erased** (model, size, by-id name)
  and which disks will not, from the installer session's own `lsblk` output, and get the owner's
  yes. `install.sh` refuses a model that does not match `lifeline.installDiskModel`; set it
  whenever two disks share a brand.
- After the install and before the reboot: copy the edited host files back into the closure
  (README step 7) and, on Wi-Fi, run `wifi-profile.sh`.
- Do not reboot the installer yourself. The owner removes the stick and reboots.

## Gate 4: first boot

1. SSH in as the admin account (port 22, and 2222 as the second way in).
2. Where the host uses Tailscale: the owner runs `sudo tailscale up` (with `--ssh` only when
   `lifeline.tailscale.ssh = true`), opens the link, and disables key expiry for the machine in
   the admin console.
3. `host-check` must end with "all passed". Read every WARN: each is either fixed now or written
   down with its reason.
4. Commit the host files in the closure and push.

## Gate 5: the drills (before it is left unattended)

Every numbered item in "Before leaving it unattended", in order, each ending with the machine
reachable and `host-check` passing. They are the only proof that a bad change or a hang cannot
lock the owner out of **this** hardware. Record each drill's result as it finishes (date, what
was done, what happened) in the closure, beside the host. A drill that fails stops the sequence:
the machine is not ready, whatever else works.

Two drills replace the copied checkout with a real clone of the closure (`lifeline.flakeDir`).
A private closure needs a read-only deploy key on the host for that one repository; the owner
adds its public half to the repository.

## Gate 6: the user's environment

The system is done. The admin account's own environment (shell, tools, configs, the machine's
global agent config) is the user layer: run `/add-machine-closure` for `<user>@<host>`.

## Final report

The shape decided at Gate 0; each gate with what was run and its result; every drill with its
result; every remaining WARN from `host-check` with its reason; what the owner still has to do.
State plainly any gate that was not completed.
