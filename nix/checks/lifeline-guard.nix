# lifeline-guard (docs/design/nix-dotfiles.md, section 7): pure evaluation, no VM. Each config
# change the `guard` drill in nixos/test/drills.sh expects the lockout guard to refuse fails one
# of nixos/modules/lifeline.nix's assertions; the unmodified test host fails none. A host that
# leaves lifeline.tailscale at its default (off) has no Tailscale at all and passes the guard.
{
  pkgs,
  self,
  system,
}:
let
  lib = pkgs.lib;
  # The test guest of this system. It sets lifeline.tailscale.enable, so the "Tailscale disabled"
  # case below is the guard refusing to drop a tailnet the host relies on.
  host = self.nixosConfigurations."vm-${lib.head (lib.splitString "-" system)}";

  # A host that says nothing about Tailscale.
  noTailnet = self.lib.mkHost "guard-default" system (
    { config, ... }:
    {
      imports = [ self.nixosModules.disk-efi-btrfs ];
      disko.devices.disk.main.device = "/dev/disk/by-id/nvme-EXAMPLE";
      lifeline = {
        user = "alice";
        authorizedKeys = [ (lib.fileContents ../../nixos/test/keys/id_ed25519.pub) ];
        flakeDir = "/home/${config.lifeline.user}/machinery";
      };
    }
  );

  # The drill's nine cases, as written there.
  cases = {
    "SSH disabled" = {
      services.openssh.enable = lib.mkForce false;
    };
    "SSH port closed in the firewall" = {
      services.openssh.openFirewall = lib.mkForce false;
    };
    "SSH port moved" = {
      services.openssh.ports = lib.mkForce [ 2022 ];
    };
    "Tailscale disabled" = {
      services.tailscale.enable = lib.mkForce false;
    };
    "no authorized keys" = {
      lifeline.authorizedKeys = lib.mkForce [ ];
    };
    "sudo asks for a password" = {
      security.sudo.wheelNeedsPassword = lib.mkForce true;
    };
    "suspend re-enabled" = {
      systemd.targets.suspend.enable = lib.mkForce true;
    };
    "automatic upgrades on" = {
      system.autoUpgrade.enable = lib.mkForce true;
    };
    "NetworkManager disabled" = {
      networking.networkmanager.enable = lib.mkForce false;
    };
  };

  failing = cfg: map (a: a.message) (lib.filter (a: !a.assertion) cfg.config.assertions);
  guardFailures = cfg: lib.filter (lib.hasPrefix "lifeline:") (failing cfg);

  rows = lib.mapAttrsToList (name: change: {
    inherit name;
    refused = guardFailures (host.extendModules { modules = [ change ]; });
  }) cases;
  baseline = failing host;

  # The scripts that would call tailscale on a host that uses it.
  scripts = h: {
    watchdog = h.config.systemd.services.lifeline-watchdog.serviceConfig.ExecStart;
    host-check = "${lib.findFirst (p: (p.pname or p.name) == "host-check") (throw "no host-check")
      h.config.environment.systemPackages
    }/bin/host-check";
  };
  plain = noTailnet.config;
  plainScripts = scripts noTailnet;
  tailnetScripts = scripts host;
in
assert lib.assertMsg (plain.lifeline.tailscale.enable == false) "lifeline.tailscale.enable is not off by default";
pkgs.runCommand "check-lifeline-guard" { } ''
  fail() { echo "lifeline-guard: FAIL: $*" >&2; exit 1; }
  ${lib.optionalString (baseline != [ ]) ''
    fail ${lib.escapeShellArg "the unmodified ${host.config.networking.hostName} fails assertions: ${lib.concatStringsSep "; " baseline}"}
  ''}
  echo "unmodified host: no failing assertion"
  ${lib.concatMapStrings (r: ''
    ${
      if r.refused == [ ] then
        "fail ${lib.escapeShellArg "${r.name}: no lifeline assertion fails, so the guard would let this build through"}"
      else
        "echo ${lib.escapeShellArg "refused: ${r.name} (${lib.concatStringsSep "; " r.refused})"}"
    }
  '') rows}
  echo "lifeline-guard: all ${toString (lib.length rows)} drill cases refused"

  # ── A host without a tailnet ───────────────────────────────────────────
  ${lib.optionalString (failing noTailnet != [ ]) ''
    fail ${lib.escapeShellArg "a host with Tailscale off fails assertions: ${lib.concatStringsSep "; " (failing noTailnet)}"}
  ''}
  ${lib.optionalString (plain.services.tailscale.enable || plain.systemd.services ? tailscaled) ''
    fail "a host with Tailscale off still has Tailscale or a tailscaled unit"
  ''}
  ${lib.optionalString (lib.elem "tailscale0" plain.networking.firewall.trustedInterfaces) ''
    fail "a host with Tailscale off still trusts tailscale0"
  ''}
  echo "Tailscale off: no assertion fails, no tailscaled unit, tailscale0 not trusted"
  # The same grep finds the calls on the test guest, so an empty result means something.
  for s in ${tailnetScripts.watchdog} ${tailnetScripts.host-check}; do
    grep -q tailscale "$s" || fail "$s has no tailscale call, so the grep below proves nothing"
  done
  for s in ${plainScripts.watchdog} ${plainScripts.host-check}; do
    if grep -n tailscale "$s"; then fail "$s calls tailscale on a host with Tailscale off"; fi
  done
  echo "Tailscale off: the watchdog and host-check never call tailscale"
  touch $out
''
