# machine-closure (docs/machine-closures.md): the way another flake defines a machine on top of
# this one. A host made with self.lib.mkHost from nothing but the exported modules evaluates to a
# system, and the rebuild tools know it by the name it was given. Evaluation only: the system is
# never built (its derivation path is forced, then its context dropped).
{
  pkgs,
  self,
  system,
}:
let
  lib = pkgs.lib;

  # What a machine's own flake would write in hosts/myhost.
  myhost = self.lib.mkHost "myhost" system (
    { config, ... }:
    {
      imports = [ self.nixosModules.disk-efi-btrfs ];
      disko.devices.disk.main.device = "/dev/disk/by-id/nvme-EXAMPLE";
      networking.hostName = "myhost";
      lifeline = {
        user = "alice";
        authorizedKeys = [ (lib.fileContents ../../nixos/test/keys/id_ed25519.pub) ];
        flakeDir = "/home/${config.lifeline.user}/machinery";
      };
    }
  );

  drvPath = builtins.unsafeDiscardStringContext myhost.config.system.build.toplevel.drvPath;
  flakeAttr = myhost.config.lifeline.flakeAttr;
in
assert lib.assertMsg (flakeAttr == "myhost") "lib.mkHost set lifeline.flakeAttr to ${flakeAttr}, not myhost";
pkgs.runCommand "check-machine-closure" { } ''
  echo "myhost evaluates to ${drvPath}"
  echo "lifeline.flakeAttr = ${flakeAttr}"
  touch $out
''
