# skills (nix/home-manager/skills.nix): highwind.skills links every enabled entry as a skill or
# plugin folder, and a disabled one not at all. A source with neither a SKILL.md nor a
# .claude-plugin/plugin.json is refused at evaluation, unless the entry is disabled.
{
  pkgs,
  home-manager,
  nixpkgs,
  homeModule,
  opinionatedModule,
}:
let
  lib = pkgs.lib;
  system = pkgs.stdenv.hostPlatform.system;
  mkHome =
    extra:
    home-manager.lib.homeManagerConfiguration {
      pkgs = nixpkgs.legacyPackages.${system};
      modules = [
        homeModule
        {
          home.username = "test";
          home.homeDirectory = import ../lib/home-directory.nix { inherit lib; } system "test";
          home.stateVersion = "26.05";
          highwind.enable = true;
        }
        extra
      ];
    };

  # A skill folder, a plugin folder and one with neither, as a closure would supply them. Plain
  # files in the repo: the source check reads them at evaluation, which a build would defeat.
  fixture = ./skills-fixtures;

  base = [
    "herdr"
    "tuicr"
    "add-machine-closure"
    "install-nixos"
  ];
  homes = {
    default = mkHome { };
    # An added skill, an added plugin, one inherited entry switched off, one broken entry off.
    changed = mkHome {
      highwind.skills = {
        mine.source = fixture + "/one";
        plug.source = fixture + "/plug";
        herdr.enable = false;
        broken = {
          source = fixture + "/neither";
          enable = false;
        };
      };
    };
    checkout = mkHome {
      highwind.linkMode = "checkout";
      highwind.checkout = "/test/checkout";
    };
  };
  # Skills only: the opinionated tool groups (check opinionated) need lib.mkHome's pkgs, which
  # has unstable; the plain nixpkgs here does not.
  noTools = {
    highwind.opinionated.packages.general.enable = false;
  };
  # The opt-in set: absent or off, a closure links exactly what the base does.
  opinionated = [
    "claude-materia"
    "vault"
    "skill-creator"
    "frontend-design"
    "mattpocock-skills"
  ];
  opHomes = {
    imported = mkHome { imports = [ opinionatedModule ]; };
    on = mkHome {
      imports = [
        opinionatedModule
        noTools
      ];
      highwind.opinionated.enable = true;
    };
    some = mkHome {
      imports = [
        opinionatedModule
        noTools
      ];
      highwind.opinionated.enable = true;
      highwind.skills.vault.enable = false;
      highwind.skills.mattpocock-skills.enable = false;
    };
  };
  refused = !(builtins.tryEval (mkHome {
    highwind.skills.broken.source = fixture + "/neither";
  }).activationPackage.drvPath).success;
  noSource = !(builtins.tryEval (mkHome {
    highwind.skills.empty = { };
  }).activationPackage.drvPath).success;
in
pkgs.runCommand "check-skills" { } ''
  fail() { echo "skills: FAIL: $*" >&2; exit 1; }
  # A linked entry resolves to a folder holding a skill or a plugin.
  has() {
    local f=$1 n=$2
    [ -L "$f/.claude/skills/$n" ] || fail "$f: $n is not linked"
    [ -e "$f/.claude/skills/$n/SKILL.md" ] || [ -e "$f/.claude/skills/$n/.claude-plugin/plugin.json" ] \
      || fail "$f: $n has neither SKILL.md nor .claude-plugin/plugin.json"
  }
  hasnt() { [ ! -e "$1/.claude/skills/$2" ] && [ ! -L "$1/.claude/skills/$2" ] || fail "$1: $2 is linked but disabled"; }

  d=${homes.default.config.home-files}
  for n in ${lib.escapeShellArgs base}; do has $d $n; done
  [ "$(ls $d/.claude/skills | wc -l)" = ${toString (lib.length base)} ] \
    || fail "default: the base links other skills than ${lib.concatStringsSep ", " base}"
  echo "default: ${toString (lib.length base)} base skills linked, each a skill folder"

  c=${homes.changed.config.home-files}
  has $c mine; has $c plug; has $c tuicr
  hasnt $c herdr; hasnt $c broken
  echo "changed: added skill and plugin linked, disabled ones absent"

  k=${homes.checkout.config.home-files}
  for n in add-machine-closure install-nixos; do
    [ "$(readlink "$(readlink "$k/.claude/skills/$n")")" = /test/checkout/.claude/skills/$n ] \
      || fail "checkout: $n does not link into the checkout"
  done
  has $k herdr; has $k tuicr
  case "$(readlink -f "$k/.claude/skills/herdr")" in ${builtins.storeDir}/*) ;; *) fail "checkout: herdr is not a store link" ;; esac
  echo "checkout: the base's own skills link into the checkout, the tools' skills stay in the store"

  all=$(ls ${homes.default.config.home-files}/.claude/skills)
  for h in ${opHomes.imported.config.home-files}; do
    [ "$(ls $h/.claude/skills)" = "$all" ] || fail "imported, not enabled: links differ from the base's"
  done
  echo "opinionated module imported but off: the same links as the base"
  o=${opHomes.on.config.home-files}
  for n in ${lib.escapeShellArgs (base ++ opinionated)}; do has $o $n; done
  [ "$(ls $o/.claude/skills | wc -l)" = ${toString (lib.length (base ++ opinionated))} ] || fail "opinionated on: unexpected extra links"
  # claude-materia and the repos' plugin.json name the plugin the way its link does.
  for n in ${lib.escapeShellArgs opinionated}; do
    [ -e $o/.claude/skills/$n/.claude-plugin/plugin.json ] || fail "opinionated: $n is not a plugin folder"
    grep -q "\"name\": *\"$n\"" $o/.claude/skills/$n/.claude-plugin/plugin.json || fail "opinionated: $n's plugin.json names another plugin"
  done
  # mattpocock-skills exposes only what its plugin.json lists, never in-progress or deprecated.
  grep -q 'in-progress\|deprecated' $o/.claude/skills/mattpocock-skills/.claude-plugin/plugin.json && fail "mattpocock-skills lists a skill from in-progress or deprecated"
  s=${opHomes.some.config.home-files}
  hasnt $s vault; hasnt $s mattpocock-skills; has $s claude-materia; has $s skill-creator
  echo "opinionated on: ${toString (lib.length opinionated)} plugin folders linked, each switch works"

  ${if refused then "echo 'a source with no SKILL.md or plugin.json is refused'" else "fail 'an enabled entry with a broken source was accepted'"}
  ${if noSource then "echo 'an entry with no source is refused'" else "fail 'an entry with no source was accepted'"}
  touch $out
''
