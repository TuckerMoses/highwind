# ── Host VM ───────────────────────────────────────────────────────────
# `host-vm`, beside `host-check`: build this host's own configuration as a VM, boot it headless,
# run host-check inside and report (./host-vm-package.nix; the guest's additions:
# ./host-vm-guest.nix). The step before safe-switch for a change worth trying first. It activates
# nothing and needs no root.
{ config, pkgs, ... }:
{
  config.environment.systemPackages = [
    (pkgs.callPackage ./host-vm-package.nix {
      inherit (config.lifeline) flakeDir flakeAttr;
    })
  ];
}
