# scripts (docs/design/nix-dotfiles.md, section 7): the packaged herdr scripts run, through the
# links in the throwaway HOME, in a build sandbox that has no /usr/bin at all; highwind-switch
# picks the flake it builds from in its documented order.
{ pkgs, checkLib }:
let
  d = pkgs.highwind;
in
checkLib.mkCheck "scripts" { path = [ pkgs.diffutils ]; } ''
  bin="$HOME/.local/bin"
  t="$TMPDIR/scripts"
  mkdir -p "$t/fake"

  # ── Interpreters ─────────────────────────────────────────────────────────
  # NixOS has no /usr/bin/python3: no interpreter line or python call may name it. A
  # `/usr/bin/env python3` call is rewritten to the store python; the runs below prove it, as the
  # build sandbox has neither /usr/bin/env nor /usr/bin/python3.
  ${
    if pkgs.stdenv.hostPlatform.isLinux then
      ''[ ! -e /usr/bin/python3 ] || fail "the check namespace has /usr/bin/python3, so it cannot tell"''
    else
      # macOS builds have no sandbox and macOS has /usr/bin/python3, so there the text checks
      # below are the proof, not the runs.
      ":"
  }
  for f in ${d.scripts}/bin/* ${d.scripts}/bin/.*-wrapped; do
    line=$(head -1 "$f")
    [[ "$line" =~ ^\#!\ *(/[^ ]+) ]] || fail "$f: no interpreter line (got '$line')"
    interp=''${BASH_REMATCH[1]}
    [[ "$interp" == ${builtins.storeDir}/* ]] || fail "$f: interpreter $interp is not a store path"
    [ -x "$interp" ] || fail "$f: interpreter $interp does not exist"
    # A python path not inside a store path: /usr/bin/python3, /bin/python, ...
    hits=$(grep -nE '(^|[^-[:alnum:]._/])(/usr)?/bin/python' "$f" || true)
    [ -z "$hits" ] || fail "$f calls python outside the store: $hits"
  done
  echo "interpreters: every packaged script's interpreter is a store path and no python call names /usr/bin"

  # ── herdr-summarize ──────────────────────────────────────────────────────
  python3 -I -c 'import sys; p=sys.argv[1]; compile(open(p).read(), p, "exec")' \
    ${d.scripts}/bin/.herdr-summarize-wrapped || fail "herdr-summarize does not compile"
  res=$("$bin/herdr-summarize" help 2>&1) || fail "herdr-summarize help exited non-zero: $res"
  grep -q '^RECENT SESSIONS' <<<"$res" || fail "herdr-summarize help: expected a guide starting 'RECENT SESSIONS', got: $(head -3 <<<"$res")"
  echo "herdr-summarize: compiles and prints help"

  # $jj_status, as validate.sh checks it: nothing for a plain directory, '<change id>*' for a
  # repo with a change, the bookmark from a subdirectory once one is set.
  jt="$t/jj"
  mkdir -p "$jt"
  plain=$("$bin/herdr-summarize" jj-status "$jt") || fail "jj-status on a plain directory exited non-zero"
  [ -z "$plain" ] || fail "jj-status: a plain directory gave '$plain', expected nothing"
  (cd "$jt" && jj git init . && echo x > f && jj status) > "$t/jj.log" 2>&1 || fail "jj git init failed: $(cat "$t/jj.log")"
  dirty=$("$bin/herdr-summarize" jj-status "$jt") || fail "jj-status on a jj repo exited non-zero"
  [[ "$dirty" =~ ^[a-z]{8}\*$ ]] || fail "jj-status: got '$dirty' from a repo with a change, expected '<8-letter change id>*'"
  (cd "$jt" && jj bookmark create t -r @) >> "$t/jj.log" 2>&1 || fail "jj bookmark create failed: $(cat "$t/jj.log")"
  mkdir -p "$jt/sub"
  named=$("$bin/herdr-summarize" jj-status "$jt/sub") || fail "jj-status in a subdirectory exited non-zero"
  [ "$named" = 't*' ] || fail "jj-status: got '$named' from a subdirectory with bookmark t, expected 't*'"
  echo "herdr-summarize jj-status: nothing for a plain directory, '$dirty', then '$named'"

  # ── herdr-login-warning ──────────────────────────────────────────────────
  # A fake claude on PATH answers `claude auth status` with a login ending at a given time.
  fake_claude() {
    printf '#!${pkgs.runtimeShell}\necho %s\n' "$(printf '%q' "$1")" > "$t/fake/claude"
    chmod +x "$t/fake/claude"
  }
  at() { date -u -d "@$(( $(date +%s) + $1 ))" +%Y-%m-%dT%H:%M:%SZ; }
  warn() { PATH="$PATH:$t/fake" "$bin/herdr-login-warning" 2>&1; }
  fake_claude "{\"loggedIn\": true, \"loginExpiresAt\": \"$(at 7200)\"}"
  res=$(warn) || fail "herdr-login-warning exited non-zero two hours from expiry: $res"
  [[ "$res" == *"claude login expires in 1h"* ]] || fail "two hours from expiry: expected 'claude login expires in 1h..', got '$res'"
  fake_claude "{\"loggedIn\": true, \"loginExpiresAt\": \"$(at 259200)\"}"
  res=$(warn) || fail "herdr-login-warning exited non-zero three days from expiry: $res"
  [ -z "$res" ] || fail "three days from expiry: expected no output, got '$res'"
  fake_claude "{\"loggedIn\": true, \"loginExpiresAt\": \"$(at -60)\"}"
  res=$(warn) || fail "herdr-login-warning exited non-zero after expiry: $res"
  [[ "$res" == *"claude login EXPIRED"* ]] || fail "after expiry: expected 'claude login EXPIRED', got '$res'"
  fake_claude '{"loggedIn": false}'
  res=$(warn) || fail "herdr-login-warning exited non-zero when signed out: $res"
  [[ "$res" == *"claude signed out"* ]] || fail "signed out: expected 'claude signed out', got '$res'"
  echo "herdr-login-warning: warns near expiry, after expiry and signed out; silent far from expiry"

  # ── herdr-recent ─────────────────────────────────────────────────────────
  # A fake herdr lists one agent and records what the picker focuses; fzf picks the only row
  # with --filter, so no tty is needed.
  cat > "$t/fake/herdr" <<EOF
  #!${pkgs.runtimeShell}
  echo "\$1 \$2" >> "$t/fake-calls"
  case "\$1 \$2" in
    "agent list") echo '{"result": {"agents": [{"pane_id": "p-test", "workspace_id": "w1", "agent_session": {"value": "s1"}}]}}' ;;
    "workspace list") echo '{"result": {"workspaces": [{"workspace_id": "w1", "label": "picked"}]}}' ;;
    "agent focus") echo "\$3" > "$t/focused" ;;
    *) echo "fake herdr: unexpected \$*" >&2; exit 2 ;;
  esac
  EOF
  chmod +x "$t/fake/herdr"
  res=$(PATH="$t/fake:$PATH" FZF_DEFAULT_OPTS="--filter=picked" "$bin/herdr-recent" < /dev/null 2>&1) \
    || fail "herdr-recent exited non-zero: $res"
  # The fake must be the herdr that ran, for the listing (herdr-summarize) and the focus
  # (herdr-recent); another herdr found first would make this test about the machine, not the
  # scripts (as Homebrew's /opt/homebrew/bin/herdr did on a Mac, where builds run unsandboxed).
  grep -qx "agent list" "$t/fake-calls" 2>/dev/null \
    || fail "herdr-recent: not isolated: herdr-summarize listed agents with a herdr other than the fake (fake saw: $(cat "$t/fake-calls" 2>/dev/null))"
  [ "$(cat "$t/focused" 2>/dev/null)" = p-test ] || fail "herdr-recent did not focus the listed agent p-test: $res"
  echo "herdr-recent: lists agents through herdr-summarize and focuses the picked one, both through the fake herdr"

  # ── herdr-move ───────────────────────────────────────────────────────────
  # A fake herdr lists two workspaces' tabs and panes and records each `pane move`; fzf picks with
  # --filter (no tty), and the name prompt reads stdin. The popup's pane is w1:p1 in tab w1:t1.
  cat > "$t/fake/herdr" <<EOF
  #!${pkgs.runtimeShell}
  case "\$1 \$2" in
    "workspace list") echo '{"result": {"workspaces": [{"workspace_id": "w1", "label": "alpha"}, {"workspace_id": "w2", "label": "beta"}]}}' ;;
    "tab list") echo '{"result": {"tabs": [{"tab_id": "w1:t1", "workspace_id": "w1", "number": 1, "label": "1", "pane_count": 1}, {"tab_id": "w2:t3", "workspace_id": "w2", "number": 3, "label": "docs", "pane_count": 2}]}}' ;;
    "pane list") echo '{"result": {"panes": [{"pane_id": "w1:p1", "tab_id": "w1:t1", "workspace_id": "w1", "cwd": "/src/myproj", "agent_status": "idle", "tokens": {}}, {"pane_id": "w2:p7", "tab_id": "w2:t3", "workspace_id": "w2", "cwd": "/src/other", "agent_status": "done", "tokens": {"summary": "reviewing the parser"}}]}}' ;;
    "pane move") shift 2; echo "\$*" >> "$t/moves" ;;
    *) echo "fake herdr: unexpected \$*" >&2; exit 2 ;;
  esac
  EOF
  chmod +x "$t/fake/herdr"
  move() {  # <fzf filter or ""> <stdin> <mode>; prints the one recorded move, or nothing
    rm -f "$t/moves"
    PATH="$t/fake:$PATH" HERDR_ACTIVE_PANE_ID=w1:p1 HERDR_ACTIVE_TAB_ID=w1:t1 HERDR_ACTIVE_WORKSPACE_ID=w1 \
      FZF_DEFAULT_OPTS="--filter='$1'" "$bin/herdr-move" "$3" <<<"$2" > "$t/move.log" 2>&1 \
      || fail "herdr-move $3 exited non-zero: $(cat "$t/move.log")"
    cat "$t/moves" 2>/dev/null || true
  }
  got=$(move "" "split-out" break)
  [ "$got" = "w1:p1 --new-tab --label split-out --focus" ] || fail "herdr-move break: expected a move to a new tab named split-out, got '$got'"
  got=$(move "" "" break)
  [ -z "$got" ] || fail "herdr-move break: an empty name must cancel, but it moved: '$got'"
  got=$(move "beta" "" send)
  [ "$got" = "w1:p1 --tab w2:t3 --split right --focus" ] || fail "herdr-move send: expected a move into tab w2:t3, got '$got'"
  got=$(move "new workspace" "scratch" send)
  [ "$got" = "w1:p1 --new-workspace --label scratch --focus" ] || fail "herdr-move send: expected a move to a new workspace named scratch, got '$got'"
  got=$(move "parser" "" bring)
  [ "$got" = "w2:p7 --tab w1:t1 --target-pane w1:p1 --split right --focus" ] || fail "herdr-move bring: expected w2:p7 pulled in beside w1:p1, got '$got'"
  got=$(move "nothing-matches" "" bring)
  [ -z "$got" ] || fail "herdr-move bring: a pick with no match must cancel, but it moved: '$got'"
  if PATH="$t/fake:$PATH" "$bin/herdr-move" send < /dev/null > /dev/null 2>&1; then
    fail "herdr-move: ran with no HERDR_ACTIVE_PANE_ID instead of refusing"
  fi
  echo "herdr-move: break names the new tab and an empty name cancels; send moves into a picked tab or a new workspace; bring pulls a picked pane beside this one; no match cancels"

  # ── herdr-summarize: which herdr ─────────────────────────────────────────
  # $PATH first, then the fixed list (SEARCH_PATH, the fallback for launchd's bare PATH); only
  # absolute $PATH entries. The source script, loaded without running main, with SEARCH_PATH
  # pointed at a directory standing in for the fixed list.
  w="$t/which"
  mkdir -p "$w/onpath" "$w/fixed" "$w/cwd" "$w/empty"
  for d in onpath fixed cwd; do printf '#!/bin/sh\n' > "$w/$d/herdr"; chmod +x "$w/$d/herdr"; done
  which_herdr() {  # PATH to use; prints what which("herdr") returns
    (cd "$w/cwd" && PATH="$1" ${pkgs.python3}/bin/python3 -c '
  import runpy, sys
  g = runpy.run_path(sys.argv[1], run_name="which_test")
  g["SEARCH_PATH"][:] = [sys.argv[2]]
  print(g["which"]("herdr"))' ${../../herdr/.local/bin/herdr-summarize} "$w/fixed")
  }
  got=$(which_herdr "$w/onpath:$w/empty") || fail "herdr-summarize could not be loaded: $got"
  [ "$got" = "$w/onpath/herdr" ] || fail "herdr-summarize: a herdr on PATH lost to the fixed list (got $got)"
  got=$(which_herdr "$w/empty")
  [ "$got" = "$w/fixed/herdr" ] || fail "herdr-summarize: with no herdr on PATH the fixed list was not used (got $got)"
  got=$(which_herdr ".:$w/empty")
  [ "$got" = "$w/fixed/herdr" ] || fail "herdr-summarize: a relative PATH entry was searched (got $got)"
  # The packaged wrappers append the build's own herdr, after the caller's PATH.
  for s in herdr-summarize herdr-recent; do
    grep -qF -- ${pkgs.lib.escapeShellArg "${pkgs.lib.getBin pkgs.highwind.herdr}/bin"} "$bin/$s" \
      || fail "the packaged $s does not fall back to the build's herdr"
  done
  echo "herdr-summarize: PATH's herdr wins over the fixed list, the fixed list is the fallback, relative entries are skipped; the packages fall back to the build's herdr"

  # ── herdr-summarize: when a name is reconsidered, and what it is shown ───
  # identity_due: token checkpoints, and owner messages (3, then half as many as the last check
  # counted). read_transcript's places: file tools' paths and cd targets, counted once a call,
  # collapsed to their jj or git repo, else to two directories under the home.
  id="$t/identity"
  mkdir -p "$id/repo-git/.git" "$id/repo-jj/.jj" "$id/repo-jj/src" "$HOME/proj/sub/deep"
  cat > "$id/transcript.jsonl" <<EOF
  {"type": "user", "message": {"content": "set up the nightly job"}}
  {"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Read", "input": {"file_path": "$id/repo-git/a.txt"}}]}}
  {"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Edit", "input": {"file_path": "$id/repo-git/b/c.txt"}}]}}
  {"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Bash", "input": {"command": "cd $id/repo-jj/src && jj st; cd ~/proj/sub/deep"}}]}}
  {"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Grep", "input": {"path": "relative/only", "pattern": "x"}}]}}
  {"type": "assistant", "message": {"content": [{"type": "text", "text": "done"}]}}
  EOF
  res=$(cd "$id" && ${pkgs.python3}/bin/python3 -c '
  import json, runpy, sys
  g = runpy.run_path(sys.argv[1], run_name="identity_test")
  due = g["identity_due"]
  named = {"purpose": "p", "identity_tokens": 2274, "identity_owner": 3}
  cases = [
      ("unnamed", {}, 10, 1),
      ("no new owner message", named, 50000, 3),
      ("2 new owner messages, under 10k tokens", named, 3734, 5),
      ("3 new owner messages", named, 3734, 6),
      ("10k tokens, 1 new owner message", named, 10000, 4),
      ("after 20, 9 new is under half", {"purpose": "p", "identity_tokens": 10, "identity_owner": 20}, 20, 29),
      ("after 20, 10 new is half", {"purpose": "p", "identity_tokens": 10, "identity_owner": 20}, 20, 30),
      ("retry window", dict(named, identity_tried=1000), 50000, 9),
  ]
  print(json.dumps({c[0]: due(c[1], c[2], c[3], 1000 + 60) for c in cases}))
  turns, links, pairs, drives, places = g["read_transcript"](sys.argv[2])
  print(json.dumps(places, sort_keys=True))
  print(len(turns))
  print(g["name_words"]("desk vault & alerts", 13))' ${../../herdr/.local/bin/herdr-summarize} "$id/transcript.jsonl" 2>&1) \
    || fail "herdr-summarize identity test could not run: $res"
  want_due='{"unnamed": true, "no new owner message": false, "2 new owner messages, under 10k tokens": false, "3 new owner messages": true, "10k tokens, 1 new owner message": true, "after 20, 9 new is under half": false, "after 20, 10 new is half": true, "retry window": false}'
  [ "$(sed -n 1p <<<"$res")" = "$want_due" ] || fail "identity_due: got $(sed -n 1p <<<"$res"), expected $want_due"
  case "$id" in "$HOME"/*) shown="~''${id#"$HOME"}" ;; *) shown="$id" ;; esac
  want_places=$(${pkgs.python3}/bin/python3 -c 'import json, sys; s = sys.argv[1]
  print(json.dumps({s + "/repo-git": 2, s + "/repo-jj": 1, "~/proj/sub": 1}, sort_keys=True))' "$shown")
  [ "$(sed -n 2p <<<"$res")" = "$want_places" ] || fail "places: got $(sed -n 2p <<<"$res"), expected $want_places"
  [ "$(sed -n 3p <<<"$res")" = 2 ] || fail "read_transcript: tool calls changed the prose turns (got $(sed -n 3p <<<"$res"), expected 2)"
  [ "$(sed -n 4p <<<"$res")" = "desk vault" ] || fail "name_words: a cut name kept its trailing symbol (got '$(sed -n 4p <<<"$res")')"
  echo "herdr-summarize identity: due on token checkpoints and owner-message steps, not without a new owner message or in the retry window; places collapse to repos and two levels under the home; a cut name drops a trailing symbol"

  # ── herdr-summarize: herdr agent names ───────────────────────────────────
  # name_agents gives every Claude agent a herdr name through `herdr agent rename` (a fake herdr
  # records the calls and refuses the name "taken"): a name it did not set is kept, an unnamed
  # agent gets its directory's name (numbered when taken), a cleared name is set again, a
  # placeholder becomes the identity's short name once, and the label leads with the name.
  an="$t/agent-names"
  mkdir -p "$an"
  cat > "$an/herdr" <<EOF
  #!${pkgs.runtimeShell}
  printf '%s\n' "\$*" >> "$an/calls"
  case "\$*" in *" taken") echo "name taken" >&2; exit 1 ;; esac
  echo '{}'
  EOF
  chmod +x "$an/herdr"
  res=$(HERDR_SUMMARIZER_HERDR="$an/herdr" HERDR_SUMMARIZER_STATE="$an/state" ${pkgs.python3}/bin/python3 -c '
  import json, runpy, sys
  g = runpy.run_path(sys.argv[1], run_name="names_test")
  c = lambda pane, sess, **kw: dict({"agent": "claude", "pane_id": pane, "agent_session": {"value": sess}}, **kw)
  agents = [
      c("w1:p1", "s1"),                              # unnamed, in /srv/work/highwind
      c("w1:p2", "s2", name="reviewer"),             # started as "reviewer"
      c("w1:p3", "s3"),                              # unnamed, also in a highwind directory
      c("w1:p4", "s4"),                              # named "backend" before; herdr cleared it
      c("w1:p5", "s5", name="notes"),                # placeholder, and now it has an identity
      c("w1:p6", "s6"),                              # its directory name is refused by herdr
      {"agent": "codex", "pane_id": "w1:p7", "agent_session": {"value": "s7"}},
      c("w1:p8", "s8", name="tidy"),                 # named by the summarizer, identity since: fixed
  ]
  state = {"sessions": {
      "s4": {"agent_name": "backend", "agent_named": "identity", "state": "fixing tests", "short": "api"},
      "s5": {"agent_name": "notes", "agent_named": "placeholder", "purpose": "p", "short": "Desk vault"},
      "s8": {"agent_name": "tidy", "agent_named": "identity", "purpose": "p", "short": "Something else"},
  }, "names": {}, "tabs": {}, "workspaces": {}}
  cwds = {"w1:p1": "/srv/work/highwind", "w1:p3": "/tmp/x/highwind/", "w1:p6": "/srv/taken"}
  renamed = g["name_agents"](state, agents, cwds)
  ss = state["sessions"]
  print(json.dumps({k: [ss[k].get("agent_name"), ss[k].get("agent_named")] for k in sorted(ss)}))
  print(" ".join(renamed))
  print(ss["s4"]["line"])
  print(g["agent_slug"]("9 Aios: Orch!!"), g["agent_slug"]("x" * 40), g["agent_slug"]("--"))' \
    ${../../herdr/.local/bin/herdr-summarize} 2>"$an/log") || fail "herdr-summarize agent-name test could not run: $res $(cat "$an/log")"
  want='{"s1": ["highwind", "placeholder"], "s2": ["reviewer", "herdr"], "s3": ["highwind-2", "placeholder"], "s4": ["backend", "identity"], "s5": ["desk-vault", "identity"], "s6": [null, null], "s8": ["tidy", "identity"]}'
  [ "$(sed -n 1p <<<"$res")" = "$want" ] || fail "name_agents: got $(sed -n 1p <<<"$res"), expected $want"
  [ "$(sed -n 2p <<<"$res")" = "w1:p1 w1:p3 w1:p4 w1:p5" ] || fail "name_agents: renamed $(sed -n 2p <<<"$res"), expected w1:p1 w1:p3 w1:p4 w1:p5"
  want_calls=$(printf '%s\n' "agent rename w1:p1 highwind" "agent rename w1:p3 highwind-2" "agent rename w1:p4 backend" "agent rename w1:p5 desk-vault" "agent rename w1:p6 taken")
  [ "$(cat "$an/calls")" = "$want_calls" ] || fail "name_agents: herdr was called with $(cat "$an/calls"), expected $want_calls"
  [ "$(sed -n 3p <<<"$res")" = "backend: fixing tests" ] || fail "compose_line: the label does not lead with the agent name (got '$(sed -n 3p <<<"$res")')"
  [ "$(sed -n 4p <<<"$res")" = "aios-orch $(printf 'x%.0s' $(seq 32)) " ] || fail "agent_slug: got '$(sed -n 4p <<<"$res")'"
  echo "herdr-summarize agent names: unnamed agents get their directory's name (numbered when taken), a given name is kept, a cleared one is set again, a placeholder becomes the identity's name once, a refused rename stores nothing, and the label leads with the name"

  # An unsummarized agent has a live state, not a model judgment about completion.
  res=$(HERDR_SUMMARIZER_STATE="$an/recent" ${pkgs.python3}/bin/python3 -c '
  import runpy, sys
  rows = runpy.run_path(sys.argv[1])["list_rows"]
  agents = [dict(pane_id=p, workspace_id="w", agent=k, agent_status=s, name=n)
            for p,k,s,n in [("1","pi","working","worker"), ("2","codex","blocked",None),
                            ("3","pi","done",None)]]
  rows.__globals__["snapshot"] = lambda: (agents, [])
  rows()' ${../../herdr/.local/bin/herdr-summarize}) || fail "recent fixture failed"
  want=$(printf '2\tyou\t?\t\tcodex\n1\tworking\t?\t\tworker\n3\tunseen\t?\t\tpi')
  [ "$res" = "$want" ] || fail "recent live rows: got $res, expected $want"

  # ── herdr-summarize: heat and stale from the last turn ───────────────────
  # A restore or a sync rewrites every transcript at once, so the file's mtime is not when the
  # session last moved. Two transcripts whose files were both just written: one last spoke 10
  # days ago, the other 2 minutes ago. Trailing entries that are not turns (a summary line, a
  # meta message, a broken line) do not count. step_pane returns at its diff (nothing new to
  # summarize), so no model is called.
  ht="$t/heat"
  mkdir -p "$ht/projects/p"
  iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%S.123Z; }
  now=$(date +%s)
  turns() {  # session, seconds ago of the last turn
    printf '{"type": "user", "timestamp": "%s", "message": {"content": "go"}}\n' "$(iso $((now - $2 - 60)))"
    printf '{"type": "assistant", "timestamp": "%s", "message": {"content": [{"type": "text", "text": "done"}]}}\n' "$(iso $((now - $2)))"
    printf '{"type": "user", "isMeta": true, "timestamp": "%s", "message": {"content": "meta"}}\n' "$(iso "$now")"
    printf '{"type": "summary", "summary": "x", "leafUuid": "u"}\n{"type": "system", "timestamp": "%s"}\nnot json\n' "$(iso "$now")"
  }
  turns old $((10 * 86400)) > "$ht/projects/p/old.jsonl"
  turns new 120 > "$ht/projects/p/new.jsonl"
  res=$(HERDR_SUMMARIZER_STATE="$ht/state" ${pkgs.python3}/bin/python3 -c '
  import json, os, runpy, sys, time
  g = runpy.run_path(sys.argv[1], run_name="heat_test")
  step = g["step_pane"]
  step.__globals__["TRANSCRIPTS"] = sys.argv[2]
  state = {"sessions": {}, "names": {}, "tabs": {}, "workspaces": {}}
  agents = [{"agent": "claude", "pane_id": "w1:p%d" % i, "agent_session": {"value": s}}
            for i, s in enumerate(("old", "new"))]
  for a in agents:
      s = a["agent_session"]["value"]
      path = os.path.join(sys.argv[2], "p", s + ".jsonl")
      state["sessions"][s] = {"line": s + ": waiting", "state": "waiting", "purpose": "p", "short": s,
                              "status": "you", "seen_turns": 2, "mtime": os.path.getmtime(path),
                              "identity_tokens": 1, "identity_owner": 1, "active": os.path.getmtime(path)}
  budget = {"identity": 0}
  for a in agents:
      step(state, a, time.time(), agents, budget)
  now, newest = time.time(), g["newest_active"](state)
  for s in ("old", "new"):
      e = state["sessions"][s]
      print(s, g["coarse_age"](now - e["active"]), g["display_status"](e, newest, now))' \
    ${../../herdr/.local/bin/herdr-summarize} "$ht/projects" 2>&1) || fail "herdr-summarize heat test could not run: $res"
  want=$(printf 'old 10d stale\nnew now you')
  [ "$res" = "$want" ] || fail "heat: got '$res', expected '$want' (heat and stale must come from the last turn, not the file's mtime)"
  echo "herdr-summarize heat: taken from the last user or assistant turn, so a just-rewritten transcript idle for 10 days shows 10d and is stale"

  # ── herdr-plugins ────────────────────────────────────────────────────────
  res=$("$bin/herdr-plugins" help 2>&1) || fail "herdr-plugins help exited non-zero: $res"
  grep -qF 'Pins are read from ${d.scripts.highwindDir}/bootstrap.sh' <<<"$res" \
    || fail "herdr-plugins help: expected 'Pins are read from ${d.scripts.highwindDir}/bootstrap.sh', got: $(tail -2 <<<"$res")"
  echo "herdr-plugins: help runs and reads the packaged bootstrap.sh"

  # ── highwind-switch ──────────────────────────────────────────────────────
  # Which flake it builds from: --flake, else $HIGHWIND_FLAKE, else the file highwind.flake
  # writes, else ~/highwind; --base overrides the highwind input. A fake nix records its
  # arguments and hands back an empty activation package; --dry-run activates nothing.
  sw=${d.highwind-switch}/bin/highwind-switch
  gen="$t/gen"
  mkdir -p "$gen/home-files" "$t/sw"
  printf '#!${pkgs.runtimeShell}\n' > "$gen/activate"
  chmod +x "$gen/activate"
  cat > "$t/sw/nix" <<EOF
  #!${pkgs.runtimeShell}
  printf '%s\n' "\$@" > "$t/nix-args"
  echo "$gen"
  EOF
  chmod +x "$t/sw/nix"
  for f in highwind machinery from-env from-flag base; do mkdir -p "$t/$f"; touch "$t/$f/flake.nix"; done
  mkdir -p "$HOME/highwind"
  touch "$HOME/highwind/flake.nix"
  built() {  # <expected flake dir> <highwind-switch args...>
    local want=$1
    shift
    rm -f "$t/nix-args"
    res=$(PATH="$t/sw:$PATH" "$sw" --config t@t --dry-run "$@" 2>&1) || fail "highwind-switch $*: $res"
    got=$(tail -1 "$t/nix-args")
    [ "$got" = "$want#homeConfigurations.\"t@t\".activationPackage" ] \
      || fail "highwind-switch $* (HIGHWIND_FLAKE=''${HIGHWIND_FLAKE:-}): built '$got', expected the flake $want"
  }
  export HIGHWIND_FLAKE=""
  unset XDG_CONFIG_HOME
  built "$HOME/highwind"
  mkdir -p "$HOME/.config/highwind"
  echo "$t/machinery" > "$HOME/.config/highwind/flake"
  built "$t/machinery"
  HIGHWIND_FLAKE="$t/from-env"
  built "$t/from-env"
  built "$t/from-flag" --flake "$t/from-flag"
  unset HIGHWIND_FLAKE
  built "$t/machinery" --base "$t/base"
  grep -qxF -- --override-input "$t/nix-args" && grep -qxF highwind "$t/nix-args" && grep -qxF "$t/base" "$t/nix-args" \
    || fail "highwind-switch --base: nix was not given --override-input highwind $t/base: $(cat "$t/nix-args")"
  built "$t/machinery"
  ! grep -qxF -- --override-input "$t/nix-args" || fail "highwind-switch without --base overrides an input"
  echo "highwind-switch: --flake, \$HIGHWIND_FLAKE, the highwind.flake file and ~/highwind in that order; --base overrides the highwind input"

  # --dry-run against a current generation: a folder placed as one link (a skill, the summarizer
  # plugin) is changed when its link points at another folder, the way a switch relinks it, and
  # unchanged when it points at the same one; files are compared by content; and no line of
  # cmp's ("Is a directory") gets into the output (issue #21).
  cur="$t/cur"
  mkdir -p "$cur/home-files/.claude/skills" "$gen/home-files/.claude/skills" "$t/dirA" "$t/dirB" "$t/dirS"
  echo a > "$t/dirA/SKILL.md"; echo b > "$t/dirB/SKILL.md"; echo s > "$t/dirS/SKILL.md"
  ln -s "$t/dirA" "$cur/home-files/.claude/skills/one"
  ln -s "$t/dirB" "$gen/home-files/.claude/skills/one"
  ln -s "$t/dirS" "$cur/home-files/.claude/skills/same"
  ln -s "$t/dirS" "$gen/home-files/.claude/skills/same"
  echo old > "$cur/home-files/.zshrc"; echo new > "$gen/home-files/.zshrc"
  mkdir -p "$HOME/.local/state/home-manager/gcroots"
  ln -sfn "$cur" "$HOME/.local/state/home-manager/gcroots/current-home"
  res=$(PATH="$t/sw:$PATH" "$sw" --config t@t --flake "$t/machinery" --dry-run 2>&1) || fail "highwind-switch --dry-run against a current generation: $res"
  ! grep -q 'cmp:' <<<"$res" || fail "the dry run printed cmp's errors: $(grep 'cmp:' <<<"$res")"
  grep -qx '~ .claude/skills/one' <<<"$res" || fail "a folder link pointing at another folder is not marked changed: $res"
  ! grep -qx '~ .claude/skills/same' <<<"$res" || fail "a folder link pointing at the same folder is marked changed: $res"
  grep -qx '~ .zshrc' <<<"$res" || fail "a changed file is not marked changed: $res"
  rm -rf "$HOME/.local/state/home-manager" "$cur" "$gen/home-files/.claude" "$gen/home-files/.zshrc"
  echo "highwind-switch: --dry-run marks a folder link changed only when its target moves, and prints no cmp error"

  # ── highwind-pkg ─────────────────────────────────────────────────────────
  # A throwaway closure (a git checkout with packages/common.txt tracked). A fake nix answers the
  # one evaluation with $pk/eval.json; a fake highwind-switch records its arguments and exits
  # with the code in $pk/switch.rc.
  pkg=${d.highwind-pkg}/bin/highwind-pkg
  pk="$t/pkg"
  c="$t/closure"
  mkdir -p "$pk/bin" "$c/packages"
  cat > "$pk/bin/nix" <<EOF
  #!${pkgs.runtimeShell}
  printf '%s\n' "\$@" > "$pk/nix-args"
  cat "$pk/eval.json"
  EOF
  cat > "$pk/bin/highwind-switch" <<EOF
  #!${pkgs.runtimeShell}
  printf '%s\n' "\$@" > "$pk/switch-args"
  exit "\$(cat "$pk/switch.rc")"
  EOF
  chmod +x "$pk/bin/nix" "$pk/bin/highwind-switch"
  touch "$c/flake.nix"
  printf '# everyday tools\nbat\nzoxide  # cd\n' > "$c/packages/common.txt"
  cp "$c/packages/common.txt" "$pk/original"
  git -C "$c" init -q
  git -C "$c" add flake.nix packages/common.txt
  answer() {  # <lists JSON array> <attrs JSON object> [<provided JSON object> <excluded JSON array>]
    printf '{"lists": %s, "attrs": %s, "provided": %s, "excluded": %s}\n' "$1" "$2" "''${3:-{\}}" "''${4:-[]}" > "$pk/eval.json"
  }
  reads='["${builtins.storeDir}/x-source/packages/common.txt"]'
  echo 0 > "$pk/switch.rc"
  hp() { PATH="$pk/bin:$PATH" "$pkg" "$@" --config t@t 2>&1; }
  unchanged() { cmp -s "$pk/original" "$c/packages/common.txt" || fail "$1: the list changed: $(cat "$c/packages/common.txt")"; }

  rm -f "$HOME/.config/highwind/flake"
  unset HIGHWIND_FLAKE
  ! res=$(hp add hello) || fail "add with no closure succeeded: $res"
  [[ "$res" == *"no machine closure"* ]] || fail "add with no closure: expected 'no machine closure', got: $res"
  export HIGHWIND_FLAKE="$c"

  ! res=$(hp add hello --list work) || fail "add to a missing list succeeded: $res"
  [[ "$res" == *"no list packages/work.txt"* ]] || fail "missing list: expected 'no list packages/work.txt', got: $res"
  touch "$c/packages/loose.txt"
  ! res=$(hp add hello --list loose) || fail "add to an untracked list succeeded: $res"
  [[ "$res" == *"not tracked"* ]] || fail "untracked list: expected 'not tracked', got: $res"
  answer '[]' '{"hello": "ok"}'
  ! res=$(hp add hello) || fail "add to a list the configuration does not read succeeded: $res"
  [[ "$res" == *"does not read packages/common.txt"* ]] || fail "unread list: expected 'does not read packages/common.txt', got: $res"
  unchanged "unread list"

  answer "$reads" '{"nosuch": "missing"}'
  ! res=$(hp add nosuch) || fail "add of an unknown attribute succeeded: $res"
  [[ "$res" == *"has no attribute nosuch"* ]] || fail "unknown attribute: expected 'has no attribute nosuch', got: $res"
  unchanged "unknown attribute"
  grep -qxF "$c#homeConfigurations.\"t@t\"" "$pk/nix-args" \
    || fail "add did not evaluate the closure's own configuration: $(cat "$pk/nix-args")"

  answer "$reads" '{"hello": "ok"}'
  rm -f "$pk/switch-args"
  res=$(hp add hello) || fail "add hello: $res"
  want=$(printf '# everyday tools\nbat\nhello\nzoxide  # cd\n')
  [ "$(cat "$c/packages/common.txt")" = "$want" ] || fail "add hello: expected it between bat and zoxide, got: $(cat "$c/packages/common.txt")"
  [ "$(cat "$pk/switch-args" 2>/dev/null)" = "$(printf -- '--flake\n%s\n--config\nt@t' "$c")" ] \
    || fail "add hello: highwind-switch was not run with --flake $c --config t@t: $(cat "$pk/switch-args" 2>/dev/null)"
  [[ "$res" == *"git -C $c commit"* ]] || fail "add hello: no commit line printed: $res"
  ! res=$(hp add hello) || fail "a duplicate add succeeded: $res"
  [[ "$res" == *"already in packages/common.txt"* ]] || fail "duplicate: expected 'already in packages/common.txt', got: $res"

  res=$(hp remove hello) || fail "remove hello: $res"
  unchanged "remove hello"
  ! res=$(hp remove hello) || fail "removing an absent attribute succeeded: $res"
  [[ "$res" == *"hello is not in packages/common.txt"* ]] || fail "remove absent: expected 'hello is not in', got: $res"

  echo 1 > "$pk/switch.rc"
  ! res=$(hp add hello) || fail "add with a failing switch succeeded: $res"
  [[ "$res" == *"put back as it was"* ]] || fail "failed switch: expected 'put back as it was', got: $res"
  unchanged "add with a failing switch"
  echo 0 > "$pk/switch.rc"

  # The opinionated tool set: ripgrep is installed by its group general, yazi is excluded.
  op='{"ripgrep": "general"}'
  answer "$reads" '{"ripgrep": "ok", "yazi": "ok", "hello": "ok"}' "$op" '["yazi"]'
  rm -f "$pk/switch-args"
  ! res=$(hp add ripgrep) || fail "add of a package the opinionated set installs succeeded: $res"
  [[ "$res" == *"already installed by the opinionated tool set (group general)"* ]] \
    || fail "add provided: expected 'already installed by the opinionated tool set (group general)', got: $res"
  unchanged "add provided"
  ! res=$(hp add yazi) || fail "add of a package the closure excludes from the set succeeded: $res"
  [[ "$res" == *"highwind.opinionated.packages.exclude"* ]] || fail "add excluded: expected a pointer to the exclude option, got: $res"
  unchanged "add excluded"
  [ ! -e "$pk/switch-args" ] || fail "a refused add ran highwind-switch"
  ! res=$(hp remove ripgrep) || fail "remove of a package only the opinionated set installs succeeded: $res"
  [[ "$res" == *'highwind.opinionated.packages.exclude = [ "ripgrep" ];'* ]] \
    || fail "remove provided: expected the exclude line for ripgrep, got: $res"
  unchanged "remove provided"
  # In the closure's list and in the set: the line goes, and the note says it stays installed.
  printf 'ripgrep\n' >> "$c/packages/common.txt"
  res=$(hp remove ripgrep) || fail "remove of a listed package the set also installs: $res"
  [[ "$res" == *"also in the opinionated group general, so it stays installed"* ]] || fail "remove doubled: no note, got: $res"
  unchanged "remove doubled"

  # Unfree: obsidian is unfree and not yet allowed; packages/unfree.txt is the list it goes in.
  uanswer() {  # <unfreeLists JSON array> <allowed true|false>
    printf '{"lists": %s, "attrs": {"obsidian": "ok"}, "unfree": {"obsidian": {"name": "obsidian", "allowed": %s}}, "unfreeLists": %s}\n' "$reads" "$2" "$1" > "$pk/eval.json"
  }
  ureads='["${builtins.storeDir}/x-source/packages/unfree.txt"]'
  uanswer '[]' false
  rm -f "$pk/switch-args"
  ! res=$(hp add obsidian) || fail "add of a refused unfree package succeeded: $res"
  [[ "$res" == *"highwind-pkg add --unfree obsidian"* ]] || fail "refused unfree: expected the --unfree command, got: $res"
  unchanged "refused unfree"
  ! res=$(hp add obsidian --unfree) || fail "add --unfree with no unfree list succeeded: $res"
  [[ "$res" == *"no list packages/unfree.txt"* && "$res" == *"highwind.unfreeLists"* ]] \
    || fail "no unfree list: expected 'no list packages/unfree.txt' and how to start it, got: $res"
  printf '# allowed by name\n' > "$c/packages/unfree.txt"
  cp "$c/packages/unfree.txt" "$pk/uoriginal"
  git -C "$c" add packages/unfree.txt
  ! res=$(hp add obsidian --unfree) || fail "add --unfree to an unread unfree list succeeded: $res"
  [[ "$res" == *"does not read packages/unfree.txt"* ]] || fail "unread unfree list: got: $res"
  unchanged "unread unfree list"
  [ ! -e "$pk/switch-args" ] || fail "a refused unfree add ran highwind-switch"

  uanswer "$ureads" false
  echo 1 > "$pk/switch.rc"
  ! res=$(hp add --unfree obsidian) || fail "add --unfree with a failing switch succeeded: $res"
  unchanged "add --unfree with a failing switch"
  cmp -s "$pk/uoriginal" "$c/packages/unfree.txt" || fail "a failed switch left packages/unfree.txt changed: $(cat "$c/packages/unfree.txt")"
  echo 0 > "$pk/switch.rc"
  res=$(hp add --unfree obsidian) || fail "add --unfree obsidian: $res"
  grep -qxF obsidian "$c/packages/common.txt" || fail "add --unfree: obsidian not in common.txt: $(cat "$c/packages/common.txt")"
  [ "$(cat "$c/packages/unfree.txt")" = "$(printf '# allowed by name\nobsidian')" ] \
    || fail "add --unfree: unfree.txt is not the comment and obsidian: $(cat "$c/packages/unfree.txt")"
  [[ "$res" == *"packages/common.txt packages/unfree.txt"* ]] || fail "add --unfree: the commit line does not name both lists: $res"

  uanswer "$ureads" true
  res=$(hp remove obsidian) || fail "remove obsidian: $res"
  unchanged "remove obsidian"
  [[ "$res" == *"obsidian stays allowed in packages/unfree.txt"* ]] || fail "remove of an allowed unfree package: no note, got: $res"
  ! res=$(hp remove obsidian --unfree) || fail "remove --unfree succeeded: $res"
  [[ "$res" == *"--unfree goes with add"* ]] || fail "remove --unfree: got: $res"
  echo "highwind-pkg: add (in order), duplicate, unknown attribute, remove, remove absent, undo on a failed switch, missing, untracked and unread lists, no closure; the opinionated set's packages refused on add, pointed at the exclude option on remove; an unfree package refused without --unfree, allowed by name in packages/unfree.txt with it (both lists undone on a failed switch)"
''
