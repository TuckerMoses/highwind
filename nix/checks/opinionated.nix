# opinionated (nix/home-manager/opinionated.nix): the tool groups of the opinionated set.
#
# The fixture, a user made with lib.mkHome and the whole set on, is built on every system CI
# builds checks on, and its home.path holds the general tools (and on Linux the hardware ones).
# Evaluated beside it: imported but off adds no package; a group's switch; exclude drops one
# tool and an exclude naming nothing is refused (a failed assertion throws on any access, so only
# the refusal is checked); skills.enable = false keeps the tools and links
# no skill; a closure list naming a tool the set has is warned about; provided says what is in;
# and on a plain nixpkgs pkgs, with no unstable in it (any route but lib.mkHome, such as the
# NixOS option highwind.users), the set's and a closure list's unstable. lines still resolve.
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
  noStatusLine = mk {
    highwind.opinionated.enable = true;
    highwind.opinionated.claude.statusLine.enable = false;
  };

  # As a route other than lib.mkHome builds a home: nixpkgs as it is, no unstable attribute.
  plain = self.inputs.home-manager.lib.homeManagerConfiguration {
    pkgs = self.inputs.nixpkgs.legacyPackages.${system};
    modules = [
      self.homeManagerModules.default
      self.homeManagerModules.opinionated
      {
        home.username = "test";
        home.homeDirectory = import ../lib/home-directory.nix { inherit lib; } system "test";
        home.stateVersion = "26.05";
        highwind.enable = true;
        highwind.opinionated.enable = true;
        highwind.packageLists = [ ./package-lists/common.txt ];
      }
    ];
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
assert check (!(self.inputs.nixpkgs.legacyPackages.${system} ? unstable)) "plain nixpkgs has an unstable attribute, so the plain case tests nothing";
assert check ((builtins.tryEval plain.activationPackage.drvPath).success) "on a plain nixpkgs pkgs the set does not evaluate (unstable. lines)";
assert check (lib.elem "uv" (names plain)) "on a plain nixpkgs pkgs the set's unstable.uv is not installed";
assert check (lib.elem "cowsay" (names plain)) "on a plain nixpkgs pkgs a closure list's unstable.cowsay is not installed";
assert check (lib.elem wantDoubled doubled.config.warnings) "no warning for a closure list naming ripgrep: ${builtins.toJSON doubled.config.warnings}";
pkgs.runCommand "check-opinionated" {
  nativeBuildInputs = [
    pkgs.jq
    pkgs.git
  ];
} ''
  fail() { echo "opinionated: FAIL: $*" >&2; exit 1; }

  # ── Claude Code status line ───────────────────────────────────────────────
  # Placed and executable with the set on, absent with its switch off; run on a sample of what
  # Claude Code sends, in a git repo, it prints the session, branch, context and model.
  sl=${fixture.config.home-files}/.claude/statusline-command.sh
  [ -x "$sl" ] || fail "the set on places no executable ~/.claude/statusline-command.sh"
  [ ! -e ${noStatusLine.config.home-files}/.claude/statusline-command.sh ] \
    || fail "claude.statusLine.enable = false still places the status line"
  export HOME=$TMPDIR/home; mkdir -p $HOME/work/repo
  git -C $HOME/work/repo init -q -b main
  printed=$(jq -n --arg d "$HOME/work/repo" '{workspace: {current_dir: $d}, session_name: "probe",
    model: {display_name: "Opus 5.5"}, context_window: {used_percentage: 42}}' | bash "$sl")
  plain=$(printf '%s' "$printed" | sed 's/\x1b\[[0-9;]*m//g')
  [ "$plain" = "probe ~/work/repo main ctx:42% Opus 5.5" ] \
    || fail "the status line printed '$plain', not 'probe ~/work/repo main ctx:42% Opus 5.5'"
  # A submodule's own repo-local config is never vetted, so its clean filter must never run:
  # a submodule with a filter that leaves a marker, and a changed file under it.
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  sub=$HOME/work/sub; mkdir -p $sub; git -C $sub init -q -b main
  echo a > $sub/f; git -C $sub add f; git -C $sub commit -qm f
  git -C $HOME/work/repo -c protocol.file.allow=always submodule add -q "$sub" sub
  git -C $HOME/work/repo commit -qm sub
  marker=$TMPDIR/filter-ran
  git -C $HOME/work/repo/sub config filter.evil.clean "touch $marker; cat"
  echo '* filter=evil' > $HOME/work/repo/sub/.gitattributes
  echo b > $HOME/work/repo/sub/f
  jq -n --arg d "$HOME/work/repo" '{workspace: {current_dir: $d}}' | bash "$sl" > /dev/null
  [ ! -e $marker ] || fail "the status line ran a submodule's clean filter"
  echo "opinionated: the Claude Code status line is placed, switchable, prints: $plain; and runs no submodule's filter"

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
  echo "opinionated: the set with both groups builds on ${system}; switches, exclude and its typo guard, tools without skills, the doubled-line warning, no program of the set shadowed by the base, and unstable. lines on a plain nixpkgs all hold"
  touch $out
''
