# ── Desktop (all off by default) ──────────────────────────────────────
# Three switches, meant to be turned on one at a time, in this order:
#
#   desktop.nvidia         the NVIDIA driver. A kernel change: use `trial-boot`.
#   desktop.enable         the GNOME desktop and its login screen, with Ghostty, Chrome
#                          and Firefox Developer Edition (desktop.apps.* turns each off).
#   desktop.remoteDesktop  RDP into the desktop, reachable over Tailscale only.
#
# Kept out of the baseline because drivers and desktops are the likeliest way
# to lose a remote machine.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.desktop;
in
{
  options.desktop = {
    nvidia = lib.mkEnableOption "the proprietary NVIDIA driver";
    enable = lib.mkEnableOption "the GNOME desktop";
    remoteDesktop = lib.mkEnableOption "RDP access to the GNOME desktop over Tailscale";
    # The two applications a desktop gets unless the host says otherwise.
    apps = {
      ghostty = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Install Ghostty, the terminal highwind's configs are written for, with the desktop.";
      };
      chrome = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Install Google Chrome (unfree) with the desktop.";
      };
      firefoxDeveloperEdition = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Install Firefox Developer Edition with the desktop.";
      };
    };
  };

  config = lib.mkMerge [
    # ── NVIDIA ──────────────────────────────────────────────────────────
    (lib.mkIf cfg.nvidia {
      nixpkgs.config.allowUnfree = true;
      hardware.graphics.enable = true;
      # This is what loads the driver, with or without a desktop.
      services.xserver.videoDrivers = [ "nvidia" ];
      hardware.nvidia = {
        # The open kernel modules support every card from Turing on.
        open = true;
        modesetting.enable = true;
        # Power management hooks into suspend, which this machine never does.
        powerManagement.enable = false;
      };
    })

    # ── GNOME ───────────────────────────────────────────────────────────
    (lib.mkIf cfg.enable {
      services.xserver.enable = true;
      services.displayManager.gdm = {
        enable = true;
        # The login screen suspends an idle machine unless told not to.
        autoSuspend = false;
      };
      services.desktopManager.gnome.enable = true;
      hardware.graphics.enable = true;
    })

    # ── Applications ────────────────────────────────────────────────────
    (lib.mkIf (cfg.enable && cfg.apps.ghostty) {
      environment.systemPackages = [ pkgs.ghostty ];
    })
    (lib.mkIf (cfg.enable && cfg.apps.chrome) {
      # Chrome is unfree; this allows it alone, whatever else the host allows.
      nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "google-chrome";
      environment.systemPackages = [ pkgs.google-chrome ];
    })
    (lib.mkIf (cfg.enable && cfg.apps.firefoxDeveloperEdition) {
      environment.systemPackages = [ pkgs.firefox-devedition ];
    })

    # ── Remote desktop ──────────────────────────────────────────────────
    # RDP on 3389. tailscale0 is a trusted interface, so it is reachable over
    # Tailscale; the port is not opened on the LAN.
    (lib.mkIf cfg.remoteDesktop {
      services.gnome.gnome-remote-desktop.enable = true;
      systemd.services.gnome-remote-desktop.wantedBy = [ "graphical.target" ];
      environment.systemPackages = [ pkgs.gnome-remote-desktop ];

      # The RDP credentials (set with `grdctl --system rdp set-credentials`)
      # stay in the service's root-only file on purpose. Giving the service the
      # TPM makes it seal them there, and they then fail to load after a reboot
      # ("Esys_ContextLoad failed: integrity check failed"), which locks remote
      # desktop out of an unattended machine. Use a password that is used
      # nowhere else.
    })

    {
      assertions = [
        {
          assertion = cfg.remoteDesktop -> cfg.enable;
          message = "desktop: remoteDesktop needs desktop.enable (there is no desktop to share without it).";
        }
        {
          assertion = cfg.remoteDesktop -> config.lifeline.tailscale.enable;
          message = "desktop: remoteDesktop needs lifeline.tailscale.enable (RDP is reachable over Tailscale only).";
        }
      ];
    }
  ];
}
