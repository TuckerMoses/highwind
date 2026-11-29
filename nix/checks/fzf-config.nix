# fzf-config (issue #10): .zshrc sources zsh/.config/highwind/fzf.zsh, which makes fzf find with
# fd (hidden files in, .git out), preview files with bat and directories with eza where those are
# installed, and use the Catppuccin Mocha colours on its own widgets (Ctrl-T, Alt-C) only, so
# pickers that set colours of their own (herdr-recent) are unchanged. Without fd, bat or eza,
# nothing refers to them.
{ pkgs }:
let
  fzfZsh = ../../zsh/.config/highwind/fzf.zsh;
  zshrc = ../../zsh/.zshrc;
  zsh = "${pkgs.zsh}/bin/zsh";
  base = "${pkgs.coreutils}/bin:${pkgs.fzf}/bin";
  full = "${pkgs.fd}/bin:${pkgs.bat}/bin:${pkgs.eza}/bin:${base}";
  show = ''source ${fzfZsh}; print -r -- "D=$FZF_DEFAULT_COMMAND"; print -r -- "T=$FZF_CTRL_T_COMMAND"; print -r -- "C=$FZF_ALT_C_COMMAND"; print -r -- "TO=$FZF_CTRL_T_OPTS"; print -r -- "CO=$FZF_ALT_C_OPTS"; print -r -- "DO=''${FZF_DEFAULT_OPTS-unset}"'';
in
pkgs.runCommand "check-fzf-config" { } ''
  fail() { echo "fzf-config: FAIL: $*" >&2; exit 1; }
  [ -e ${fzfZsh} ] || fail "zsh/.config/highwind/fzf.zsh does not exist"
  grep -q 'highwind/fzf.zsh' ${zshrc} || fail ".zshrc does not source ~/.config/highwind/fzf.zsh"
  export HOME=$TMPDIR/h; mkdir -p $HOME

  with=$(PATH=${full} ${zsh} -f -c '${show}' 2>&1) || fail "sourcing fzf.zsh failed: $with"
  get() { sed -n "s/^$1=//p" <<<"$with"; }
  [[ "$(get D)" == fd\ --type\ f*--hidden*--exclude\ .git* ]] || fail "FZF_DEFAULT_COMMAND is not fd for files with hidden ones and no .git: $(get D)"
  [ "$(get T)" = "$(get D)" ] || fail "Ctrl-T does not use the same finder: $(get T)"
  [[ "$(get C)" == fd\ --type\ d* ]] || fail "Alt-C does not find directories with fd: $(get C)"
  [[ "$(get TO)" == *"--preview 'bat "* ]] || fail "Ctrl-T has no bat preview: $(get TO)"
  [[ "$(get CO)" == *"--preview 'eza --tree"* ]] || fail "Alt-C has no eza preview: $(get CO)"
  for o in TO CO; do [[ "$(get $o)" == *"--color=bg+:#313244"* ]] || fail "$o lacks the Catppuccin Mocha colours: $(get $o)"; done
  [ "$(get DO)" = unset ] || fail "FZF_DEFAULT_OPTS is set ($(get DO)): it would reach pickers with colours of their own"

  # The finder itself: a hidden file is found, nothing under .git is.
  d=$TMPDIR/tree; mkdir -p $d/.git/objects $d/sub; touch $d/.hidden $d/sub/file $d/.git/objects/blob
  found=$(cd $d && PATH=${full} ${zsh} -f -c "source ${fzfZsh}; eval \$FZF_DEFAULT_COMMAND | fzf --filter \"\"")
  grep -qx .hidden <<<"$found" || fail "the finder misses a hidden file: $found"
  grep -qx sub/file <<<"$found" || fail "the finder misses sub/file: $found"
  ! grep -q '^.git/' <<<"$found" || fail "the finder lists .git: $found"

  # Without fd, bat and eza: fzf's defaults, and no setting names them.
  without=$(PATH=${base} ${zsh} -f -c '${show}' 2>&1) || fail "sourcing fzf.zsh without fd, bat and eza failed: $without"
  ! grep -qE "fd |bat |eza " <<<"$without" || fail "without fd, bat and eza a setting still names one: $without"
  echo "fzf-config: fd finds (hidden in, .git out), bat and eza preview, the theme is on fzf's own widgets only; all guarded"
  touch $out
''
