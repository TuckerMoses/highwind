# ── Disk layout: EFI + Btrfs ──────────────────────────────────────────
# One whole disk: a 1 GB EFI partition and Btrfs for the rest (subvolumes for /,
# /home and /nix). A host imports this and names the disk:
#
#   disko.devices.disk.main.device = "/dev/disk/by-id/<the disk>";
#
# Formatting erases the disk it names. Use the /dev/disk/by-id/ name, and check
# the model and serial before running disko (see also lifeline.installDiskModel).
{
  disko.devices.disk.main = {
    type = "disk";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        root = {
          size = "100%";
          content = {
            type = "btrfs";
            extraArgs = [ "-f" ];
            subvolumes = {
              "@" = {
                mountpoint = "/";
                mountOptions = [
                  "compress=zstd"
                  "noatime"
                ];
              };
              "@home" = {
                mountpoint = "/home";
                mountOptions = [
                  "compress=zstd"
                  "noatime"
                ];
              };
              "@nix" = {
                mountpoint = "/nix";
                mountOptions = [
                  "compress=zstd"
                  "noatime"
                ];
              };
            };
          };
        };
      };
    };
  };
}
