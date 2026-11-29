# What host-vm (nixos/modules/host-vm.nix) adds to a host to boot it as a VM. All of it is under
# virtualisation.vmVariant, so it changes only the VM and never the host's own system.
#
# The guest is the host's own configuration on QEMU (build-vm: the kernel booted directly, the
# host's store shared read-only, a fresh disk). At boot it runs host-check, writes the result to
# the directory host-vm shares in (/tmp/shared) and powers off. host-check is relaxed only where
# a VM cannot do what the machine does:
#   requireTailnet = false        the VM must never join the tailnet as the machine (a fresh disk
#                                 has no Tailscale identity, so it stays at NeedsLogin)
#   requireUefiBoot = false       build-vm boots the kernel directly: no UEFI, no systemd-boot,
#   requireFirmwareOrder = false  no trial state, no firmware boot order to check
#   requireWatchdog = false       only where QEMU has no watchdog card for this architecture; on
#                                 x86-64 an i6300esb is attached and the check stays strict
{ lib, pkgs, ... }:
let
  x86 = pkgs.stdenv.hostPlatform.isx86_64;
in
{
  virtualisation.vmVariant = {
    virtualisation = {
      graphics = false;
      memorySize = lib.mkDefault 4096;
      cores = lib.mkDefault 4;
      diskSize = lib.mkDefault 8192;
      qemu.options = lib.optional x86 "-device i6300esb";
    };
    boot.kernelModules = lib.optional x86 "i6300esb";

    hostCheck = {
      requireTailnet = false;
      requireUefiBoot = false;
      requireFirmwareOrder = false;
      requireWatchdog = lib.mkIf (!x86) false;
    };

    systemd.services.host-vm-check = {
      description = "host-vm: run host-check, hand the result to the host, power off";
      wantedBy = [ "multi-user.target" ];
      after = [
        "multi-user.target"
        "network-online.target"
        "sshd.service"
        "NetworkManager.service"
      ];
      wants = [ "network-online.target" ];
      # As a login shell has it: the setuid wrappers (sudo) before the system's own commands.
      path = [
        "/run/wrappers"
        "/run/current-system/sw"
      ];
      serviceConfig.Type = "oneshot";
      script = ''
        # Let what starts at boot settle (tailscaled, the firewall, NetworkManager's address).
        sleep 20
        rc=0
        host-check > /tmp/shared/host-check.out 2>&1 || rc=$?
        echo "$rc" > /tmp/shared/host-check.rc
        sync
        systemctl poweroff --no-block
      '';
    };
  };
}
