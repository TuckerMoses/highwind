# opinionated (nix/home-manager/opinionated.nix): the tool groups of the opinionated set.
#
# The fixture, a user made with lib.mkHome and the whole set on, is built on every system CI
# builds checks on, and its home.path holds the general tools (and on Linux the hardware ones).
# Evaluated beside it: imported but off adds no package; a group's switch; exclude drops one
# tool and an exclude naming nothing is refused (a failed assertion throws on any access, so only
# the refusal is checked); skills.enable = false keeps the tools and links
# no skill; a closure list naming a tool the set has is warned about; provided says what is in.
{
  pkgs,
  self,
  system,
}:
let
  lib = pkgs.lib;
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
  mk =
    extra:
    self.lib.mkHome "test" system {
      imports = [
        self.homeManagerModules.opinionated
        extra
      ];
    };
  names = hm: map lib.getName hm.config.home.packages;
  base = self.lib.mkHome "test" system { };

  fixture = mk {
    highwind.opinionated.enable = true;
    highwind.opinionated.packages.hardware.enable = true;
  };
  off = mk { };
  general = mk { highwind.opinionated.enable = true; };
  noHardware = mk {
    highwind.opinionated.enable = true;
    highwind.opinionated.packages.general.enable = false;
  };
  minusYazi = mk {
    highwind.opinionated.enable = true;
    highwind.opinionated.packages.exclude = [ "yazi" ];
  };
  typo = mk {
    highwind.opinionated.enable = true;
    highwind.opinionated.packages.exclude = [ "yazzi" ];
  };
  toolsOnly = mk {
    highwind.opinionated.enable = true;
    highwind.opinionated.skills.enable = false;
  };
  doubled = mk {
    highwind.opinionated.enable = true;
    highwind.packageLists = [ ./opinionated/own.txt ];
  };

  provided = general.config.highwind.opinionated.packages.provided;
  wantDoubled = "highwind.packageLists: ripgrep is also in the opinionated group general; its line in the closure's list can go.";
  linked = hm: lib.attrNames hm.config.highwind.skills;
  # The set's packages are low priority (a clash of shared files such as GCC's licence man
  # pages must not break the build), so a program of the set that the base also ships, built
  # differently, would be shadowed silently. None may.
  setPackages = lib.filter (p: !lib.elem p base.config.home.packages) fixture.config.home.packages;
  check = cond: msg: lib.assertMsg cond "opinionated: ${msg}";
in
assert check (names off == names base) "imported but off, the module changes home.packages";
assert check (off.config.highwind.opinionated.packages.provided == { }) "off, provided is not empty";
assert check (provided.ripgrep or null == "general") "provided does not say ripgrep comes from general: ${builtins.toJSON provided}";
assert check (provided ? "unstable.uv") "an unstable. line is not provided under its own name";
assert check (!(provided ? openocd)) "hardware is on although only the set was turned on";
assert check (lib.elem "openocd" (names fixture)) "hardware.enable did not add openocd";
assert check (!(lib.elem "ripgrep" (names noHardware))) "general.enable = false kept ripgrep";
assert check (lib.elem "yazi" (names general)) "the general group has no yazi to exclude";
assert check (!(lib.elem "yazi" (names minusYazi))) "exclude = [ \"yazi\" ] kept yazi";
assert check (lib.elem "ripgrep" (names minusYazi)) "exclude = [ \"yazi\" ] dropped more than yazi";
assert check (!(minusYazi.config.highwind.opinionated.packages.provided ? yazi)) "an excluded tool is still in provided";
assert check (!(builtins.tryEval typo.activationPackage.drvPath).success) "an exclude naming nothing evaluates";
assert check (lib.elem "ripgrep" (names toolsOnly)) "skills.enable = false dropped the tools";
assert check (!(lib.elem "claude-materia" (linked toolsOnly))) "skills.enable = false still links claude-materia";
assert check (lib.elem "claude-materia" (linked general)) "the set on does not link claude-materia";
assert check (lib.elem wantDoubled doubled.config.warnings) "no warning for a closure list naming ripgrep: ${builtins.toJSON doubled.config.warnings}";
pkgs.runCommand "check-opinionated" { } ''
  fail() { echo "opinionated: FAIL: $*" >&2; exit 1; }
  hp=${fixture.config.home.path}
  for b in rg fd yazi uv btop pandoc grip; do
    [ -x $hp/bin/$b ] || fail "the fixture's home.path has no bin/$b"
  done
  ${lib.optionalString isLinux ''
    for b in openocd arm-none-eabi-gcc st-flash lsusb; do
      [ -x $hp/bin/$b ] || fail "the fixture's home.path has no bin/$b (hardware group)"
    done
  ''}
  [ -e ${fixture.activationPackage}/activate ] || fail "the fixture has no activation script"
  for p in ${lib.escapeShellArgs setPackages}; do
    [ -d "$p/bin" ] || continue
    for b in "$p"/bin/*; do
      n=''${b##*/}
      o=${base.config.home.path}/bin/"$n"
      # The same file twice shadows nothing (on Linux the base's procps has the same watch).
      [ ! -e "$o" ] || cmp -s "$b" "$o" \
        || fail "bin/$n of $p differs from the base's $(readlink -f "$o"); the base's copy would shadow it"
    done
  done
  echo "opinionated: the set with both groups builds on ${system}; switches, exclude and its typo guard, tools without skills, the doubled-line warning, and no program of the set shadowed by the base all hold"
  touch $out
''
