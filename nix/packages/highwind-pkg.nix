# highwind-pkg (highwind-pkg.sh): adds and removes packages in a machine closure's package lists,
# then switches. nix and git come from the user's PATH, as for highwind-switch; highwind-switch
# too, falling back to this one when none is installed (as when run with nix run).
{
  writeShellApplication,
  coreutils,
  gawk,
  gnused,
  gnugrep,
  jq,
  highwind-switch,
}:
writeShellApplication {
  name = "highwind-pkg";
  runtimeInputs = [
    coreutils
    gawk
    gnused
    gnugrep
    jq
  ];
  # Prefixed, not replaced: nix, git and highwind-switch come from the user's PATH.
  inheritPath = true;
  runtimeEnv.HIGHWIND_PKG_SWITCH = "${highwind-switch}/bin/highwind-switch";
  text = builtins.readFile ./highwind-pkg.sh;
  meta.description = "Add or remove packages in a machine closure's package lists, then switch";
}
