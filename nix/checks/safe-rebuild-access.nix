# safe-rebuild-access: pure evaluation, no VM. safe-switch keeps a change by itself only when
# /etc/safe-rebuild/access (nixos/modules/safe-rebuild.nix, "The way in") is the same store path
# before and after. Each change below that could lock a remote login out must change that file;
# each harmless one must not. A case in the wrong column fails the check and names itself.
{
  pkgs,
  self,
  system,
}:
let
  lib = pkgs.lib;
  host = self.nixosConfigurations."vm-${lib.head (lib.splitString "-" system)}";
  manifest = cfg: toString cfg.config.environment.etc."safe-rebuild/access".source;
  base = manifest host;
  with' = change: manifest (host.extendModules { modules = [ change ]; });

  # Must leave the way in untouched: safe-switch confirms these itself.
  harmless = {
    "a package added" = {
      environment.systemPackages = [ pkgs.hello ];
    };
    "an unrelated /etc file" = {
      environment.etc."example.conf".text = "x = 1\n";
    };
    "an unrelated service" = {
      systemd.services.example = {
        wantedBy = [ "multi-user.target" ];
        script = "true";
      };
    };
    "a non-network sysctl" = {
      boot.kernel.sysctl."vm.swappiness" = 7;
    };
  };

  # Must change it: these wait for safe-confirm from a new login.
  risky = {
    "an sshd setting" = {
      services.openssh.settings.X11Forwarding = true;
    };
    "an SSH port" = {
      services.openssh.ports = lib.mkForce [
        22
        2022
      ];
    };
    "a firewall port opened" = {
      networking.firewall.allowedTCPPorts = [ 8080 ];
    };
    "a firewall interface trusted" = {
      networking.firewall.trustedInterfaces = [ "eth9" ];
    };
    "the reverse-path check" = {
      networking.firewall.checkReversePath = lib.mkForce "loose";
    };
    "an authorized key added" = {
      lifeline.authorizedKeys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleExampleExampleExampleExampleExample00 other" ];
    };
    "the user's shell" = {
      users.users.${host.config.lifeline.user}.shell = lib.mkForce pkgs.dash;
    };
    "the user's groups" = {
      users.users.${host.config.lifeline.user}.extraGroups = [ "audio" ];
    };
    "a Tailscale flag" = {
      services.tailscale.extraSetFlags = [ "--advertise-exit-node" ];
    };
    "a network sysctl" = {
      boot.kernel.sysctl."net.ipv4.ip_forward" = 1;
    };
    "a NetworkManager setting" = {
      networking.networkmanager.settings.main.no-auto-default = "*";
    };
    "sshd's PAM stack" = {
      security.pam.services.sshd.limits = [
        {
          domain = "*";
          type = "soft";
          item = "nofile";
          value = "4096";
        }
      ];
    };
  };

  wrong =
    lib.mapAttrsToList (n: _: "harmless change moved the manifest: ${n}") (
      lib.filterAttrs (_: c: with' c != base) harmless
    )
    ++ lib.mapAttrsToList (n: _: "risky change left the manifest alone: ${n}") (
      lib.filterAttrs (_: c: with' c == base) risky
    );
in
pkgs.runCommand "safe-rebuild-access" { } (
  if wrong == [ ] then
    ''
      echo "${toString (lib.length (lib.attrNames harmless))} harmless and ${toString (lib.length (lib.attrNames risky))} risky changes classified correctly" > $out
    ''
  else
    ''
      cat >&2 <<'EOF'
      ${lib.concatLines wrong}
      EOF
      exit 1
    ''
)
