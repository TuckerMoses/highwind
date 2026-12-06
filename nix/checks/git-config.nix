# git-config (issue #11): with the opinionated set on, ~/.config/git/config makes delta the pager
# of git diff, log and show and the interactive diff filter, sets histogram diffs and a few aliases (lg, recent, undo), and names no one: the
# identity stays in the user's own ~/.gitconfig, which git reads after it and which therefore wins.
# No second git is installed (programs.git.package = null), so a Mac's own git stays first.
# highwind.opinionated.git.enable = false places nothing.
{ pkgs, self, system }:
let
  lib = pkgs.lib;
  mk = extra: self.lib.mkHome "test" system {
    imports = [ self.homeManagerModules.opinionated extra ];
    highwind.opinionated.enable = true;
  };
  on = mk { };
  off = mk { highwind.opinionated.git.enable = false; };
  files = hm: hm.activationPackage + "/home-files";
  git = "${pkgs.git}/bin/git";
in
assert lib.assertMsg (on.config.programs.git.enable) "git-config: the opinionated set does not configure git (programs.git)";
assert lib.assertMsg (on.config.programs.git.package == null) "git-config: the set installs a git package of its own";
# At evaluation, not by reading a built path: nix flake check --no-build must not build.
assert lib.assertMsg (!off.config.programs.git.enable) "git-config: git.enable = false still configures git";
pkgs.runCommand "check-git-config" { } ''
  fail() { echo "git-config: FAIL: $*" >&2; exit 1; }
  cfg=${files on}/.config/git/config
  [ -e $cfg ] || fail "the set places no ~/.config/git/config"
  [ -x ${on.config.home.path}/bin/delta ] || fail "delta is not installed with the set"
  export HOME=$TMPDIR/h XDG_CONFIG_HOME=$TMPDIR/h/.config GIT_CONFIG_NOSYSTEM=1
  mkdir -p $XDG_CONFIG_HOME/git; cp $cfg $XDG_CONFIG_HOME/git/config
  get() { ${git} config --get "$1" || true; }
  # Home Manager sets delta per command (diff, log, show, blame), not as core.pager.
  for c in diff log show; do [[ "$(get pager.$c)" == */bin/delta ]] || fail "pager.$c is not delta: $(get pager.$c)"; done
  [[ "$(get interactive.diffFilter)" == *delta* ]] || fail "interactive.diffFilter is not delta: $(get interactive.diffFilter)"
  [ "$(get diff.algorithm)" = histogram ] || fail "diff.algorithm is not histogram: $(get diff.algorithm)"
  for a in lg recent undo; do [ -n "$(get alias.$a)" ] || fail "no alias $a"; done
  [ -z "$(get user.name)$(get user.email)" ] || fail "the placed config names someone: $(get user.name) $(get user.email)"
  # The user's own ~/.gitconfig, read after the XDG file, keeps the identity and wins on any key.
  printf '[user]\n\tname = Alice Example\n[diff]\n\talgorithm = myers\n' > $HOME/.gitconfig
  [ "$(get user.name)" = "Alice Example" ] || fail "~/.gitconfig's user.name is not what git uses: $(get user.name)"
  [ "$(get diff.algorithm)" = myers ] || fail "~/.gitconfig does not win over the placed config: $(get diff.algorithm)"
  # The aliases work in a repository.
  r=$TMPDIR/repo; ${git} init -q $r && cd $r
  ${git} -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
  ${git} -c user.name=t -c user.email=t@t commit -q --allow-empty -m two
  # Captured first: `git lg | grep -q` fails under pipefail whenever grep exits before git's last write.
  lg="$(${git} lg)" || fail "git lg failed"
  [[ $lg == *two* ]] || fail "git lg does not show the log: $lg"
  ${git} undo && [ "$(${git} log --format=%s -1)" = one ] || fail "git undo did not move back one commit"
  echo "git-config: delta pages, histogram diffs, lg/recent/undo work, no identity placed, ~/.gitconfig wins, no extra git"
  touch $out
''
