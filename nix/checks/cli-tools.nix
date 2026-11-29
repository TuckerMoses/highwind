# cli-tools (issue #9): eza and bat come with the opinionated set's general group, and the shared
# aliases file adds ll, la and lt for eza only where eza is installed. ls and cat are never
# shadowed: agents type commands into interactive shells too, and eza's flags differ from ls's.
{ pkgs, self, system }:
let
  lib = pkgs.lib;
  home = self.lib.mkHome "test" system {
    imports = [ self.homeManagerModules.opinionated ];
    highwind.opinionated.enable = true;
  };
  provided = home.config.highwind.opinionated.packages.provided;
  aliases = ../../zsh/.config/highwind/aliases.sh;
  hp = home.config.home.path;
in
assert lib.assertMsg ((provided.eza or null) == "general") "cli-tools: the general group does not install eza";
assert lib.assertMsg ((provided.bat or null) == "general") "cli-tools: the general group does not install bat";
pkgs.runCommand "check-cli-tools" { } ''
  fail() { echo "cli-tools: FAIL: $*" >&2; exit 1; }
  for b in eza bat; do [ -x ${hp}/bin/$b ] || fail "the set's home.path has no bin/$b"; done
  # With eza on PATH: the three aliases, and nothing over ls or cat.
  with=$(PATH=${hp}/bin:${pkgs.coreutils}/bin ${pkgs.bash}/bin/bash -c '. ${aliases}; alias' 2>&1)
  for a in "ll='eza -l --git --group-directories-first'" "la='eza -la --git --group-directories-first'" "lt='eza --tree --level=2'"; do
    grep -qxF "alias $a" <<<"$with" || fail "with eza installed, the aliases lack: $a (got: $with)"
  done
  ! grep -qE "^alias (ls|cat)=" <<<"$with" || fail "the aliases shadow ls or cat: $with"
  # Without eza: no eza alias at all.
  without=$(PATH=${pkgs.coreutils}/bin ${pkgs.bash}/bin/bash -c '. ${aliases}; alias' 2>&1)
  ! grep -q eza <<<"$without" || fail "without eza installed, an alias still calls it: $without"
  echo "cli-tools: eza and bat in the general group; ll, la and lt only where eza is; ls and cat untouched"
  touch $out
''
