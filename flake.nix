{
  description = "highwind: a base for machines: configs and tools as a Nix package set, a Home Manager module, NixOS modules";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    # Only for herdr and jujutsu (nix/overlay.nix), so one fast-moving tool never moves the
    # kernel or Tailscale.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The agent skills of the tools the base installs, as plain source (nix/home-manager/skills.nix).
    # Each is pinned to the tag of the release the base ships, so skill and tool agree.
    herdr-skills = {
      url = "github:herdrdev/herdr/v0.9.5";
      flake = false;
    };
    tuicr-skills = {
      url = "github:agavra/tuicr/v0.30.0";
      flake = false;
    };
    # The sources of the opt-in skill set (nix/home-manager/opinionated.nix). A closure may pin
    # one itself and point this at it with `inputs.highwind.inputs.<name>.follows`.
    claude-materia = {
      url = "github:TuckerMoses/claude-materia";
      flake = false;
    };
    claude-plugins-official = {
      url = "github:anthropics/claude-plugins-official";
      flake = false;
    };
    # The commit the official marketplace pins for mattpocock-skills.
    mattpocock-skills = {
      url = "github:mattpocock/skills/49dd158d1076134a641b33efb035946536778336";
      flake = false;
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      disko,
      ...
    }:
    let
      lib = nixpkgs.lib;

      # All three are built in CI: the Linux pair on Linux runners, aarch64-darwin on the macOS
      # runner (.github/workflows/nix.yml, job darwin).
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f system);

      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          overlays = [ self.overlays.default ];
        };

      mkHost =
        name: system: host:
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = { inherit inputs; };
          modules = [
            disko.nixosModules.disko
            ./nixos/modules
            host
            # The rebuild tools need to know which entry below this machine is.
            { lifeline.flakeAttr = name; }
          ];
        };

      mkHome = import ./nix/lib/home-configuration.nix { inherit self inputs; };
    in
    {
      # ── For machine closures ─────────────────────────────────────────────────
      # This repo is the base only. A machine (its NixOS host, its users) is defined in another
      # flake, usually private, that takes this one as an input and calls these two:
      #   highwind.lib.mkHost "<name>" "<system>" ./hosts/<name>
      #   highwind.lib.mkHome "<user>" "<system>" ./home/<user>-<host>.nix
      # (docs/machine-closures.md). The configurations further down are test fixtures.
      lib = { inherit mkHost mkHome; };

      # ── Package set ──────────────────────────────────────────────────────────
      overlays.default = import ./nix/overlay.nix inputs;

      packages = forAllSystems (
        system:
        let
          d = (pkgsFor system).highwind;
        in
        {
          inherit (d)
            home-tree
            scripts
            summarizer-plugin
            oh-my-zsh-bundle
            tools
            sandbox
            herdr-sandbox
            highwind-switch
            highwind-pkg
            herdr-plugin-vim-herdr-navigation
            herdr-plugin-herdr-plus
            herdr-plugin-herdr-fingers
            herdr-plugins
            herdr-plugin-hashes
            ;
        }
      );

      # ── Home Manager module ──────────────────────────────────────────────────
      # Closed over self, so it takes its packages from self.packages (see the module).
      homeManagerModules.default = import ./nix/home-manager self;
      # Opt-in, never imported by the default module or lib.mkHome: a closure imports it and sets
      # highwind.opinionated.enable (nix/home-manager/opinionated.nix).
      homeManagerModules.opinionated = import ./nix/home-manager/opinionated.nix self;

      # ── Standalone Home Manager configurations ──────────────────────────────
      # Test fixtures only: a real user's configuration lives in that machine's own flake
      # (lib.mkHome above) and is activated by the user with highwind-switch (no root, no
      # safe-switch). The NixOS option highwind.users is the other way in, for a machine that
      # switches system and user together.
      homeConfigurations = {
        # The vm-switch test's user.
        "test@vm" = mkHome "test" "x86_64-linux" (
          { pkgs, ... }:
          {
            highwind.interactiveShell = pkgs.zsh;
          }
        );
        # CI's macOS runner activates this one (its user is runner), asked for by name.
        "runner@mac-ci" = mkHome "runner" "aarch64-darwin" { };
      };

      # ── Apps ─────────────────────────────────────────────────────────────────
      apps = forAllSystems (
        system:
        let
          app = pkg: {
            type = "app";
            program = lib.getExe pkg;
            meta.description = pkg.meta.description;
          };
        in
        {
          sandbox = app self.packages.${system}.sandbox;
          herdr-sandbox = app self.packages.${system}.herdr-sandbox;
          # The first switch on a machine, before highwind-switch is on PATH.
          highwind-switch = app self.packages.${system}.highwind-switch;
          highwind-pkg = app self.packages.${system}.highwind-pkg;
          # After a herdr plugin pin moved in bootstrap.sh: the hashes its build needs.
          herdr-plugin-hashes = app self.packages.${system}.herdr-plugin-hashes;
        }
      );

      # ── Checks ───────────────────────────────────────────────────────────────
      # Build-sandbox checks on every system (nix/checks/default.nix says which are left out on
      # Darwin, and why).
      checks = forAllSystems (
        system:
        let
          args = {
            inherit self inputs system;
            pkgs = pkgsFor system;
          };
        in
        import ./nix/checks args
        # The NixOS VM tests (names start with vm-) need KVM; CI has it on x86-64 only.
        // lib.optionalAttrs (system == "x86_64-linux") (import ./nix/tests args)
      );

      # ── NixOS modules ────────────────────────────────────────────────────────
      # default is what lib.mkHost puts under a host; disk-efi-btrfs is a disk layout a host
      # may import.
      nixosModules = {
        default = ./nixos/modules;
        disk-efi-btrfs = ./nixos/disko/efi-btrfs.nix;
      };

      # ── NixOS hosts ──────────────────────────────────────────────────────────
      # Test fixtures only: a real host lives in its own flake (lib.mkHost above).
      nixosConfigurations = {
        # QEMU guests that run the base modules, for testing off a real machine.
        vm-aarch64 = mkHost "vm-aarch64" "aarch64-linux" ./nixos/hosts/vm;
        vm-x86_64 = mkHost "vm-x86_64" "x86_64-linux" ./nixos/hosts/vm;
        # The same guest with the desktop on (GNOME, Ghostty, Chrome, Firefox Developer Edition),
        # so the weekly bump's closure diff shows the browsers move (.github/workflows/flake-bump.yml).
        # Built only by that workflow; evaluated with the other hosts.
        desktop-x86_64 = mkHost "desktop-x86_64" "x86_64-linux" {
          imports = [ ./nixos/hosts/vm ];
          desktop.enable = true;
        };
      };
    };
}
