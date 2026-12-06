# vm-safe-switch: safe-switch's root half (safe-activate) on a machine booted through systemd-boot,
# with specialisations as the systems switched to. A change that leaves the way in untouched is
# kept by itself (no pending marker, no rollback timer, the new system the boot default); the
# same change with --manual waits for safe-confirm; a change to sshd waits and names what moved.
{ pkgs }:
pkgs.testers.runNixOSTest {
  name = "vm-safe-switch";

  nodes.server =
    { lib, ... }:
    {
      imports = [
        ../../nixos/modules/lifeline.nix
        ../../nixos/modules/safe-rebuild.nix
      ];

      lifeline = {
        user = "admin";
        authorizedKeys = [ (lib.fileContents ../../nixos/test/keys/id_ed25519.pub) ];
        flakeAttr = "vm-safe-switch";
        flakeDir = "/etc/machine";
      };
      # As in vm-lifeline: no default route here, so the connectivity watchdog would act.
      systemd.timers.lifeline-watchdog.enable = lib.mkForce false;

      virtualisation = {
        useBootLoader = true;
        useEFIBoot = true;
      };
      boot.loader.systemd-boot.enable = true;
      boot.loader.efi.canTouchEfiVariables = true;

      specialisation = {
        harmless.configuration.environment.etc."example-a".text = "a\n";
        harmless2.configuration.environment.etc."example-b".text = "b\n";
        risky.configuration.services.openssh.settings.X11Forwarding = true;
      };
    };

  testScript = ''
    start_all()
    server.wait_for_unit("multi-user.target")
    server.wait_for_unit("sshd.service")

    activate = server.succeed(
      "grep -o '/nix/store/[a-z0-9]*-safe-activate' \"$(readlink -f \"$(command -v safe-switch)\")\" | head -1"
    ).strip() + "/bin/safe-activate"
    spec = "/run/booted-system/specialisation"

    def system(name):
        return server.succeed(f"readlink -f {spec}/{name}").strip()

    def pending():
        return server.execute("test -e /run/safe-rebuild/pending")[0] == 0

    def kept(path):
        assert not pending(), "a pending marker is left"
        server.fail("systemctl is-active safe-rollback.timer")
        assert server.succeed("readlink -f /run/current-system").strip() == path
        assert server.succeed("readlink -f /nix/var/nix/profiles/system").strip() == path

    harmless, harmless2, risky = system("harmless"), system("harmless2"), system("risky")
    server.succeed(f"cmp {harmless}/etc/safe-rebuild/access /run/booted-system/etc/safe-rebuild/access")

    with subtest("--manual waits for safe-confirm even when the way in is unchanged"):
        out = server.succeed(f"{activate} {harmless} 5 1 2>&1")
        assert "--manual" in out, out
        assert pending(), "no pending marker"
        server.succeed("systemctl is-active safe-rollback.timer")
        server.succeed("safe-confirm --force")
        kept(harmless)

    with subtest("a change that leaves the way in untouched is kept by itself"):
        out = server.succeed(f"{activate} {harmless2} 5 0 2>&1")
        assert "confirming" in out, out
        kept(harmless2)

    with subtest("a change to sshd waits for a new login and names what moved"):
        out = server.succeed(f"{activate} {risky} 5 0 2>&1")
        assert "needs a new login" in out, out
        assert "etc:ssh/sshd_config" in out, out
        assert pending(), "no pending marker"
        server.succeed("systemctl is-active safe-rollback.timer")
        server.succeed("safe-confirm --force")
        kept(risky)
  '';
}
