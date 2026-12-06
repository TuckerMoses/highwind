# The build-sandbox checks: no network, no real HOME. One file each.
# CI builds every name here by attribute, so adding a file and a line is all a new check needs.
{
  self,
  inputs,
  system,
  pkgs,
}:
let
  checkLib = import ./lib.nix { inherit pkgs; };
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
in
{
  link-modes = import ./link-modes.nix {
    inherit pkgs;
    inherit (inputs) home-manager nixpkgs;
    homeModule = self.homeManagerModules.default;
  };
  skills = import ./skills.nix {
    inherit pkgs;
    inherit (inputs) home-manager nixpkgs;
    homeModule = self.homeManagerModules.default;
    opinionatedModule = self.homeManagerModules.opinionated;
  };
  configs = import ./configs.nix { inherit pkgs checkLib; };
  cli-tools = import ./cli-tools.nix { inherit pkgs self system; };
  zsh-interactive = import ./zsh-interactive.nix { inherit pkgs checkLib; };
  fzf-config = import ./fzf-config.nix { inherit pkgs; };
  scripts = import ./scripts.nix { inherit pkgs checkLib; };
  herdr-headless = import ./herdr-headless.nix { inherit pkgs checkLib; };
  atuin-daemon = import ./atuin-daemon.nix { inherit pkgs; };
  starship-config = import ./starship-config.nix { inherit pkgs; };
  tool-versions = import ./tool-versions.nix {
    inherit pkgs;
    inherit (inputs) nixpkgs;
  };
  home-closure = import ./home-closure.nix { inherit pkgs self system; };
  git-config = import ./git-config.nix { inherit pkgs self system; };
  flake-bump = import ./flake-bump.nix { inherit pkgs self; };
  closure-testing = import ./closure-testing.nix { inherit pkgs self; };
  opinionated = import ./opinionated.nix { inherit pkgs self system; };
}
# Left out on Darwin: lifeline-guard evaluates a NixOS host's lockout guard, safe-rebuild-access
# what safe-switch counts as touching the way in, and machine-closure
# a NixOS host made with lib.mkHost; macOS has neither.
// pkgs.lib.optionalAttrs isLinux {
  lifeline-guard = import ./lifeline-guard.nix { inherit pkgs self system; };
  safe-rebuild-access = import ./safe-rebuild-access.nix { inherit pkgs self system; };
  machine-closure = import ./machine-closure.nix { inherit pkgs self system; };
}
