# home-closure: the path a machine's own flake takes. A user built with lib.mkHome and
# highwind.flake set gets that path in ~/.config/highwind/flake, the file highwind-switch reads
# when it is given no --flake and no $HIGHWIND_FLAKE.
{
  pkgs,
  self,
  system,
}:
let
  lib = pkgs.lib;
  # Built from the user name, as lib.mkHome builds the home itself, so no literal home is written.
  home = import ../lib/home-directory.nix { inherit lib; } system "alice";
  flake = "${home}/machinery";
  hm = self.lib.mkHome "alice" system { highwind.flake = flake; };
  act = hm.activationPackage;
in
assert lib.assertMsg (hm.config.home.homeDirectory == home)
  "home-closure: lib.mkHome put alice's home at ${hm.config.home.homeDirectory}, not ${home}";
pkgs.runCommand "check-home-closure" { } ''
  fail() { echo "home-closure: FAIL: $*" >&2; exit 1; }
  f=${act}/home-files/.config/highwind/flake
  [ -e "$f" ] || fail "the activation package places no .config/highwind/flake"
  got=$(cat "$f")
  [ "$got" = ${lib.escapeShellArg flake} ] || fail ".config/highwind/flake holds '$got', not ${flake}"
  [ "$(wc -l < "$f")" -eq 1 ] || fail ".config/highwind/flake is not one line: $(cat "$f")"
  echo "home-closure: lib.mkHome places .config/highwind/flake = ${flake}"
  touch $out
''
