# atuin-daemon (issue #13): the placed atuin config searches through atuin's daemon
# (search_mode = "daemon-fuzzy") and lets atuin start that daemon itself when a search needs it
# ([daemon] enabled and autostart; atuin 18.24 manages its own lifetime, so no launchd or systemd
# service). In a throwaway home: a recorded command is found through the autostarted daemon, which
# listens on its socket under TMPDIR, and is stopped again. Sync stays off as before. What only a
# real machine can show (the daemon across many herdr panes and restarts) is in the pull request.
{ pkgs }:
let
  d = pkgs.highwind;
  atuin = "${d.tools}/bin/atuin";
in
pkgs.runCommand "check-atuin-daemon" { } ''
  fail() { echo "atuin-daemon: FAIL: $*" >&2; exit 1; }
  export HOME=$TMPDIR/h XDG_CONFIG_HOME=$TMPDIR/h/.config XDG_DATA_HOME=$TMPDIR/h/.local/share
  mkdir -p $XDG_CONFIG_HOME/atuin $HOME/t
  cp ${d.home-tree}/.config/atuin/config.toml $XDG_CONFIG_HOME/atuin/config.toml
  export TMPDIR=$HOME/t
  get() { ${atuin} config get --resolved "$1" 2>&1 | tail -1; }
  [ "$(get search_mode)" = daemon-fuzzy ] || fail "search_mode resolves to '$(get search_mode)', not daemon-fuzzy"
  [ "$(get daemon.enabled)" = true ] || fail "daemon.enabled resolves to '$(get daemon.enabled)'"
  [ "$(get daemon.autostart)" = true ] || fail "daemon.autostart resolves to '$(get daemon.autostart)'"
  [ "$(get auto_sync)" = false ] || fail "auto_sync is no longer false: $(get auto_sync)"

  # What `atuin init` gives every shell.
  export ATUIN_SESSION=$(${atuin} uuid)
  stop() { p=$HOME/.atuin/data/atuin-daemon.pid; [ -s $p ] && kill "$(cat $p)" 2>/dev/null || true; }
  trap stop EXIT
  id=$(${atuin} history start -- "echo hello-daemon-world") || fail "atuin history start failed: $id"
  ${atuin} history end --exit 0 "$id" >/dev/null 2>&1 || fail "atuin history end failed"
  found=$(${pkgs.coreutils}/bin/timeout 60 ${atuin} search --search-mode daemon-fuzzy hellodmn 2>&1) || fail "the daemon search failed: $found"
  grep -q 'echo hello-daemon-world' <<<"$found" || fail "the daemon did not find the recorded command: $found"
  [ -S $TMPDIR/atuin-$(id -u)/atuin.sock ] || fail "no daemon socket at \$TMPDIR/atuin-<uid>/atuin.sock"
  stop
  echo "atuin-daemon: daemon-fuzzy through an autostarted daemon found the recorded command; sync still off"
  touch $out
''
