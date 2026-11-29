# highwind-switch (highwind-switch.sh): builds and activates the calling user's standalone Home
# Manager configuration. nix and nix-env come from the user's PATH, as Home Manager's own
# driver takes them, so the machine's Nix does the building.
{
  writeShellApplication,
  coreutils,
  diffutils,
  findutils,
  gnused,
}:
writeShellApplication {
  name = "highwind-switch";
  runtimeInputs = [
    coreutils
    diffutils
    findutils
    gnused
  ];
  # Prefixed, not replaced: nix comes from the user's PATH.
  inheritPath = true;
  # --sandbox runs the sandbox program from the closure's own pinned highwind (or --base) with
  # nix run, so this package does not carry it: it holds the base's full tools (go, cargo...),
  # which every home installing highwind-switch would otherwise keep in its closure.
  text = builtins.readFile ./highwind-switch.sh;
  meta.description = "Build and activate this user's highwind Home Manager configuration";
}
