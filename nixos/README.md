# NixOS base

This directory is the base a NixOS machine is built on: modules, a disk layout, the installer and
the test harness. No real machine is defined here. A machine lives in its own flake (usually
private, for example `~/machinery`) that takes highwind as an input and calls
`highwind.lib.mkHost "<host>" "<system>" ./hosts/<host>` (docs/machine-closures.md). `lib.mkHost`
puts `nixosModules.default` (everything in `modules/`) and disko under the host, and sets
`lifeline.flakeAttr` to the host's name. The `vm-*` hosts in `flake.nix` are test fixtures.

| Path | What it is |
|---|---|
| `modules/lifeline.nix` | What keeps a machine reachable: SSH, Tailscale (`lifeline.tailscale.enable`, off by default), firewall, no sleep, watchdog, and a guard that fails the build if a change would cut SSH, the OpenSSH firewall hole, the login key, sudo or NetworkManager, turn off Tailscale on a host that uses it, or turn on sleep or auto-upgrades |
| `modules/safe-rebuild.nix` | `safe-switch`, `trial-boot`, `safe-confirm` |
| `modules/host-check.nix` | `host-check`, the on-machine test suite |
| `modules/base.nix` | Boot loader, Nix settings, tools |
| `modules/desktop.nix` | GNOME, NVIDIA and remote desktop; off by default |
| `modules/highwind-user.nix` | The `highwind.users` option: highwind's configs and tools for named users, through Home Manager |
| `disko/efi-btrfs.nix` | A disk layout (`nixosModules.disk-efi-btrfs`): EFI and Btrfs on one whole disk; the host names the disk |
| `hosts/vm/` | A QEMU guest running the base modules, for tests |
| `install.sh` | Installs a host from the NixOS installer |
| `wifi-profile.sh` | Gives a machine its Wi-Fi network without putting the password in any config |
| `test/` | VM harness (`vm.sh`), lockout drills (`drills.sh`) and the test guests' throwaway key pair (`keys/`) |

## A host

In the machine's flake, `flake.nix`:

```nix
nixosConfigurations.myhost = highwind.lib.mkHost "myhost" "x86_64-linux" {
  imports = [
    highwind.nixosModules.disk-efi-btrfs
    ./hosts/myhost
  ];
};
```

and `hosts/myhost/default.nix`:

```nix
{ config, ... }:
{
  imports = [ ./hardware-configuration.nix ];
  disko.devices.disk.main.device = "/dev/disk/by-id/nvme-<model>_<serial>";
  networking.hostName = "myhost";
  lifeline = {
    user = "alice";
    authorizedKeys = [ "ssh-ed25519 AAAA... alice@laptop" ];
    # The checkout of the machine's flake on the machine; safe-switch builds from it.
    flakeDir = "/home/${config.lifeline.user}/machinery";
    # The exact model lsblk prints for that disk; install.sh refuses any other.
    installDiskModel = "<model>";
    # Reached over a tailnet: Tailscale runs and the guard keeps it. ssh = true also turns on
    # Tailscale SSH (null leaves it as set on the machine).
    tailscale = {
      enable = true;
      ssh = true;
    };
  };
}
```

`lifeline.user`, `authorizedKeys` and `flakeDir` have no default; without them the host does not evaluate. Without `lifeline.tailscale.enable`, nothing of
Tailscale is configured: the watchdog, the rollback and `host-check` watch SSH and the network only.

## highwind for a user

A machine has two layers, changed by two commands:

| Layer | Defined in | Changed with | Needs root | Undone by |
|---|---|---|---|---|
| The system (boot, SSH, Tailscale, firewall, services) | `nixosConfigurations.<host>` in the machine's flake | `safe-switch` / `trial-boot` | yes | the timer, unless `safe-confirm` keeps it |
| One user's environment (configs, tools, font) | `homeConfigurations."<user>@<host>"` in the machine's flake (`highwind.lib.mkHome`) | `highwind-switch` | no | `highwind-switch --rollback` |

The user layer is a standalone Home Manager configuration (Home Manager is a Nix tool that places files
and packages in a user's home) built from highwind's module (`nix/home-manager/`). `highwind-switch`
builds the caller's `"<user>@<host>"` from the flake it is given (`--flake DIR`, else
`$HIGHWIND_FLAKE`, else the path in `~/.config/highwind/flake`, else `~/highwind`) and activates it
as that user, so a config change never goes near sshd, Tailscale or the firewall, and nothing
re-activates it at boot. `--dry-run` builds and lists the files that would change, and any path in the
way; `--rollback` goes back one Home Manager generation. `nix run github:TuckerMoses/highwind#highwind-switch -- --flake ~/machinery`
works before it is on `PATH`.

A login shell of bash, with zsh in herdr panes and Ghostty windows (`highwind.interactiveShell`), keeps
an SSH login from depending on `.zshrc`.

`modules/highwind-user.nix` is the other way in, for a machine whose system and users should switch
together: `highwind.users.<name> = { linkMode; checkout; }` runs the same module inside the system's
Home Manager. A user who changed only their part would be put back to the system's copy at the next boot,
so the two are not mixed for one user. Every host imports it, empty by default; only the VM test
`vm-home` names users. `vm-safe-switch` tests safe-switch keeping a change by itself and waiting for one that touches the way in. `vm-switch` tests the standalone route (switch, reload, reboot, rollback, logins in
bash). How the module works: the "Nix" section of the top-level `README.md`, and `test/README.md`.

## Changing a machine over SSH

Edit the checkout on the machine (`lifeline.flakeDir`, for example `~/machinery`), then:

| Command | Use it for | If you do nothing |
|---|---|---|
| `safe-switch` | Ordinary changes (packages, services, settings). A change that leaves the way in untouched is kept by itself (below); `--manual` makes it wait for `safe-confirm` anyway | Undone after 5 minutes; if nobody can log in after that, it reboots into the last confirmed system |
| `trial-boot` | Changes that need a reboot (kernel, drivers, boot settings). `safe-switch` refuses and tells you when | Reboots back into the old system after 10 minutes |
| `safe-confirm` | Keeping either kind of change. Run it from a **new** SSH session: that login is the proof you can still get in. A Tailscale SSH login proves only the Tailscale path; when the change touched sshd or the firewall, confirm from `ssh -p 2222 myhost` | |
| `host-check` | Checking the machine is healthy and reachable. Run it after every change | |
| `host-vm` | Trying a change before `safe-switch`: this host's own system, booted as a VM, with `host-check` run inside. Changes nothing on the running system | |

**Which changes keep themselves.** Each system writes `/etc/safe-rebuild/access`: one line for each
thing a new SSH login from another machine goes through (the units of sshd, the firewall, NetworkManager,
networkd and Tailscale; `sshd_config`, the user's authorized keys, sshd's PAM stack, `nsswitch.conf` and
NetworkManager's config; systemd and Tailscale themselves; the lifeline user's account; every `net.*`
sysctl), each as the store path or value it resolves to. When the running system and the new one have
the same file, nothing on that path moved, so a lockout cannot come from this change: `safe-switch`
activates it, checks that sshd, NetworkManager and Tailscale run, that `sshd -t` passes and sshd
completes a key exchange on each port, and that Tailscale is connected, then keeps it with no new login.
When the file differs, it lists the lines that moved and waits for `safe-confirm` as before. The kernel is
not on the list because `safe-switch` refuses a kernel change; `trial-boot` always waits.
`safeRebuild.autoConfirm = false` turns this off for a host. The check `safe-rebuild-access` holds the
list to account (each risky change must move the file, each harmless one must not), and the VM test
`vm-safe-switch` runs both outcomes and `--manual`.

Rules while away from the machine:

- Never use `nixos-rebuild switch` directly. It has no rollback.
- Do not run `nix flake update`. It changes the kernel and Tailscale together.
- On a host with Tailscale SSH on, there are two ways in over Tailscale: `ssh myhost` (port 22,
  answered by Tailscale SSH) and `ssh -p 2222 myhost` (OpenSSH). If one is broken, use the other.
  Where Tailscale SSH is off, both ports reach OpenSSH.
- A change the `lifeline.nix` guard rejects (see the file table) will not build. That is not a bug.

What these do not cover: a trial system that hangs before systemd starts (kernel or initrd) and does not
panic, or any hang that does not panic while the hardware watchdog is off. The watchdog cannot reset that;
cut the power (a smart plug, for example; the machine then boots the old system).

### Trying a change in a VM

`host-vm` builds `<lifeline.flakeDir>#nixosConfigurations.<this host>` as a VM (NixOS's build-vm:
the kernel booted directly, the host's store shared read-only, a fresh disk), boots it headless
under QEMU, runs `host-check` inside, prints the report and exits with its code (2: the VM gave no
answer within `--timeout`, default 20 minutes; the console's end is shown). It activates nothing
and needs no root: the build goes to the store, QEMU runs as the caller (with KVM when `/dev/kvm`
is usable, as it is for every user on a NixOS host by default), and the disk image and console log
live in one temporary directory that is removed (`--keep` leaves it). `--base DIR` tries an
unmerged highwind change, `--flake` and `--host` another checkout or host.

A VM cannot do everything the machine does, so the guest (`modules/host-vm-guest.nix`, all under
`virtualisation.vmVariant`) relaxes host-check only there:

- **the tailnet** (`requireTailnet`): the VM must never join as the machine, and with a fresh disk
  Tailscale stays at NeedsLogin;
- **UEFI boot and the boot checks under it** (`requireUefiBoot`, `requireFirmwareOrder`): no
  firmware, no systemd-boot, no trial state;
- **the hardware watchdog** (`requireWatchdog`) only where QEMU has no watchdog card for the
  architecture: an x86-64 guest gets an emulated i6300esb, and the check stays strict.

Everything else, sshd on both ports, the firewall, sudo, NetworkManager, the default route, the
watchdog timers, sleep, runs as on the machine. "No config checkout" is a warning in a VM, as
anywhere without one. What it does not show: the real disk and firmware, the GPU, the network the
machine sits on, anything a reboot of real hardware does (`trial-boot` covers that).

## Installing a host

Needs a wired keyboard and a USB stick (4 GB or more). `myhost` is defined in `~/machinery`.

1. **Flash the stick** with the NixOS minimal installer image (`nixos-minimal-26.05-x86_64.iso`).
   On a Mac, find the stick with `diskutil list`, then (replace `N`; this erases the stick):
   ```
   diskutil unmountDisk /dev/diskN
   sudo dd if=nixos-minimal-26.05-x86_64.iso of=/dev/rdiskN bs=4m
   ```
2. **Before wiping anything:** if another operating system on another disk must survive, check it
   boots from that disk alone (for Windows: `C:` is on that disk, `reagentc /info` points there, and
   it survives a reboot).
3. **Firmware settings:**
   - Secure Boot off (on many boards: Boot → Secure Boot → OS Type: **Other OS**).
   - Restore on AC power loss: **Power On**.
   - Save, then pick the USB stick from the boot menu.
4. **At the installer console**, set a temporary password and note the address:
   ```
   passwd
   ip -4 addr
   ```
5. **From another machine**, copy the machine's flake and a copy of highwind (for `install.sh`) over,
   and log in (`<ip>` from the last step):
   ```
   COPYFILE_DISABLE=1 tar -C ~/machinery --no-xattrs -cf - . | ssh nixos@<ip> 'mkdir machinery && tar -xf - -C machinery'
   COPYFILE_DISABLE=1 tar -C ~/highwind --no-xattrs --exclude nixos/test/.vm -cf - flake.nix flake.lock nix nixos | ssh nixos@<ip> 'mkdir highwind && tar -xf - -C highwind'
   ssh nixos@<ip>
   ```
6. **In that session**, fill in the two machine-specific settings in the machine's flake:
   ```
   ls -l /dev/disk/by-id/ | grep -v part          # find the target disk, by model AND size
   nano machinery/hosts/myhost/default.nix        # put its /dev/disk/by-id/ name in disko.devices.disk.main.device
   lsblk -dno NAME,MODEL,SIZE                     # the model and size must be the target disk's
   nixos-generate-config --no-filesystems --show-hardware-config > machinery/hosts/myhost/hardware-configuration.nix
   ```
   If another disk is the same brand, set `lifeline.installDiskModel` to the target's exact model.
7. **Install.** It first refuses unless the disk's model matches `lifeline.installDiskModel` (when
   set) and the disk is not the one the installer booted from, then shows the disk, asks you to
   type its model, then asks for a root password (the way in from the keyboard if SSH is ever
   broken):
   ```
   ./highwind/nixos/install.sh machinery myhost
   ```
   It copies `machinery` to `lifeline.flakeDir` on the new system. Copy the edited files back
   before rebooting, so they get committed:
   ```
   scp nixos@<ip>:machinery/hosts/myhost/{default,hardware-configuration}.nix ~/machinery/hosts/myhost/
   ```
   On Wi-Fi only: `./highwind/nixos/wifi-profile.sh /mnt` before rebooting.
8. **Reboot** without the stick. Then: `ssh alice@<ip>`.
9. **Join the tailnet** (a host with `lifeline.tailscale.enable`) and open the link it prints:
   ```
   sudo tailscale up --ssh
   ```
   Then in the Tailscale admin console, open the machine's menu and choose **Disable key expiry**.
10. **Check:** `host-check` must end with "all passed".

## Before leaving it unattended

Each of these must end with the machine reachable (over Tailscale, where it uses it) and `host-check`
passing:

1. `sudo systemctl reboot`, twice. It must come back into NixOS, not another system on another disk,
   with nobody touching it.
2. Cut the power (smart plug off, then on). It must power on by itself and come back.
3. From another network (a phone hotspot, not the machine's own): `ssh alice@myhost` and
   `ssh -p 2222 alice@myhost`.
4. Make a harmless change, run `safe-switch 2`, and do **not** confirm. After 2 minutes
   `host-check` must show nothing pending and the change gone.
5. Push the machine's flake, and on the machine replace the copied checkout at `lifeline.flakeDir`
   with a real `git clone`.
6. Trial-boot a harmless change that needs a reboot (add `boot.kernelParams = [ "drill=1" ];`),
   run `trial-boot`, and do **not** confirm. It must be back on the old system by itself within
   about 10 minutes (this is the firmware check the VM could not do). Undo the edit afterwards.
7. Crash it on purpose: `sudo sh -c 'echo 1 > /proc/sys/kernel/sysrq; echo c > /proc/sysrq-trigger'`.
   It must come back by itself within a few minutes. `host-check` must show the hardware
   watchdog as armed. A FAIL on the watchdog line means the board's watchdog driver (for
   example `sp5100_tco` on AMD, `iTCO_wdt` on Intel; load it with `boot.kernelModules`) did not
   bind: look for a watchdog or TCO setting in the firmware; only if there is none, set
   `hostCheck.requireWatchdog = false` in the host. Then a hang that does not panic is no
   longer reset (see "What these do not cover").
8. Power off the router and the machine together, power the machine on first and the router
   about 3 minutes later. The machine must be reachable within 25 minutes.
9. Run `nixos/test/drills.sh x86_64` once in the x86_64 VM, so the drills have run on the same
   architecture as an x86-64 machine.

## Testing in a VM

Needs QEMU and the installer images (`nixos-<arch>.iso`) in `test/.vm/`, or `VM_DIR` pointing
at them. Nix is not needed on the Mac. The guests log in as `admin` with the throwaway key pair in
`test/keys/` (`vm.sh` hands ssh a mode-600 copy); it guards nothing and is never authorized on a
real machine.

```
nixos/test/vm.sh start aarch64 --iso      # boot the installer; authorize test/keys/id_ed25519.pub through the serial console
nixos/test/push.sh aarch64 nixos          # copy the repo in
nixos/test/vm.sh ssh aarch64 nixos 'cd cfg && ./nixos/install.sh . vm-aarch64 --yes'
nixos/test/vm.sh stop aarch64 && nixos/test/vm.sh start aarch64
nixos/test/drills.sh aarch64              # every drill; TS_IP=<tailnet address> adds the Tailscale ones
```
