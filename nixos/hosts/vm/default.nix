# ── vm ────────────────────────────────────────────────────────────────
# A QEMU guest that runs the base modules, for testing the install and the
# rollback tools away from a real machine. The EFI + Btrfs disk layout, on the
# guest's virtual NVMe drive.
{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}:
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ../../disko/efi-btrfs.nix
  ]
  # Test drills drop a module here, on the guest only, to change the config.
  ++ lib.optional (builtins.pathExists ./test-override.nix) ./test-override.nix;

  disko.devices.disk.main.device = "/dev/disk/by-id/nvme-QEMU_NVMe_Ctrl_TESTNVME0001";

  networking.hostName = "nixvm";

  lifeline = {
    user = "admin";
    # The test key pair in nixos/test/keys; its private half is public, so this guest is
    # never anything but a test machine.
    authorizedKeys = [ (lib.fileContents ../../test/keys/id_ed25519.pub) ];
    # Where install.sh copies this repo and the drills edit test-override.nix.
    flakeDir = "/home/${config.lifeline.user}/highwind";
    # The drills exercise the tailnet paths (TS_IP).
    tailscale.enable = true;
  };

  boot.initrd.availableKernelModules = [
    "nvme"
    "xhci_pci"
    "virtio_pci"
    "virtio_blk"
    "virtio_net"
    "usbhid"
  ];
  # QEMU's emulated watchdog card (x86 guests), loaded in the initrd so it exists before systemd
  # opens it.
  boot.initrd.kernelModules = lib.optional pkgs.stdenv.hostPlatform.isx86_64 "i6300esb";
  boot.kernelModules = lib.optional pkgs.stdenv.hostPlatform.isx86_64 "i6300esb";

  # Serial console, so the guest can be driven without a display.
  boot.kernelParams = [
    "console=tty0"
    "console=ttyS0,115200"
    "console=ttyAMA0,115200"
  ];

  # A VM has no firmware boot order worth asserting.
  hostCheck.requireFirmwareOrder = false;
  # Test guests join with a short-lived key, which always has an expiry.
  hostCheck.requireTailnet = false;
  # Relaxed on both guests: the aarch64 one has no watchdog device, so the x86_64
  # guest cannot show the FAIL a real machine would.
  hostCheck.requireWatchdog = false;

  # Drills should not wait ten minutes for a trial boot to time out.
  safeRebuild.trialMinutes = 2;
  safeRebuild.graceMinutes = 1;
}
