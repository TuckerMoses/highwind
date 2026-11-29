# flake-bump (.github/workflows/flake-bump.yml): the weekly flake.lock pull request.
#
# - Every workflow passes actionlint, with shellcheck on each run: block.
# - nix.yml can be called as a reusable workflow with the lock under test, and the bump calls
#   it in its own run (a pull request opened with a workflow's token gets no pull_request run).
# - The desktop fixture the bump diffs has the desktop and both browsers on, so a bump shows
#   them move.
# - The description script, on fixture locks and diffs: the moved inputs with old and new
#   revision and a comparison link, the versions that decide safe-switch or trial-boot, only
#   the closure-diff lines where a version moved, a failing run marked and its jobs named, and
#   a body cut to the size GitHub accepts.
{
  pkgs,
  self,
}:
let
  lib = pkgs.lib;
  desktop = self.nixosConfigurations.desktop-x86_64.config;
  names = map lib.getName desktop.environment.systemPackages;
in
assert lib.assertMsg desktop.desktop.enable "flake-bump: the desktop-x86_64 fixture has desktop.enable off";
assert lib.assertMsg (lib.all (p: lib.elem p names) [
  "google-chrome"
  "firefox-devedition"
  "ghostty"
]) "flake-bump: the desktop-x86_64 fixture lacks a browser or Ghostty, so the bump's diff would not show it";
pkgs.runCommand "check-flake-bump"
  {
    nativeBuildInputs = [
      pkgs.actionlint
      pkgs.shellcheck
      pkgs.yq-go
      pkgs.jq
    ];
  }
  ''
    set -euo pipefail
    fail() { echo "flake-bump: FAIL: $*" >&2; exit 1; }
    gh=${self + "/.github"}
    report=$gh/scripts/flake-bump-report.sh
    fx=${./flake-bump}

    # ── Workflows ──────────────────────────────────────────────────────────
    actionlint -shellcheck "$(command -v shellcheck)" $gh/workflows/*.yml || fail "actionlint found the problems above"
    shellcheck $gh/scripts/*.sh || fail "shellcheck found the problems above"
    nix=$(yq -o=json $gh/workflows/nix.yml)
    bump=$(yq -o=json $gh/workflows/flake-bump.yml)
    jq -e '.on.workflow_call.inputs | has("ref") and has("lock-artifact")' <<<"$nix" >/dev/null \
      || fail "nix.yml cannot be called with ref and lock-artifact"
    jq -e '.jobs.checks.uses == "./.github/workflows/nix.yml" and .jobs.checks.with["lock-artifact"] == "flake-lock"' <<<"$bump" >/dev/null \
      || fail "flake-bump.yml does not run nix.yml on its lock in the same run"
    jq -e '(.on.schedule | length) > 0 and (.on | has("workflow_dispatch"))' <<<"$bump" >/dev/null \
      || fail "flake-bump.yml is not both scheduled and dispatchable"
    jq -e '.jobs["pull-request"].if | test("!cancelled\\(\\)")' <<<"$bump" >/dev/null \
      || fail "flake-bump.yml would not open the pull request when a check failed"
    jq -e '(.jobs | to_entries | map(.value.steps[]?.run // "") | join("\n")) as $r
      | ($r | test("gh pr list")) and ($r | test("gh pr edit")) and ($r | test("--force"))' <<<"$bump" >/dev/null \
      || fail "flake-bump.yml does not look for the open pull request before creating one"
    echo "flake-bump: workflows lint clean; nix.yml is reusable and the bump calls it"

    # ── The description ────────────────────────────────────────────────────
    body=$(bash $report $fx/old.lock $fx/new.lock $fx/diffs pass https://example.invalid/run/1)
    has() { grep -qF -- "$1" <<<"$body" || fail "$2 (no '$1' in:)"$'\n'"$body"; }
    hasnt() { ! grep -qF -- "$1" <<<"$body" || fail "$2 ('$1' in:)"$'\n'"$body"; }
    has '**Checks: pass.**' "a passing run is not said to pass"
    hasnt 'FAILING' "a passing run is marked failing"
    has '| `nixpkgs` | `0dc498b0dc` 2026-11-22 | `abcdef1234` 2026-11-29 | [compare](https://github.com/NixOS/nixpkgs/compare/0dc498b0dc498b0dc498b0dc498b0dc498b0dc49...abcdef1234abcdef1234abcdef1234abcdef1234) |' "nixpkgs' move is not listed with both revisions, dates and a link"
    hasnt '`home-manager`' "an input that did not move is listed"
    has '| `fresh` | (new) |' "an added input is not listed"
    has '| `gone` |' "a removed input is not listed"
    has '| kernel | 6.18.64 | 6.18.70 **(moved)** |' "the kernel's move is not shown"
    has '| nvidia | 580.95.05 | 580.95.05 |' "the NVIDIA driver is not shown"
    has '**`trial-boot`**, because kernel moved' "a kernel move does not send a NixOS host to trial-boot"
    has 'google-chrome: 158.0.8127.36 → 158.0.8127.70' "Chrome's move is missing from the diff"
    has 'firefox-devedition: 161.0b2 → 162.0b1' "Firefox's move is missing, or its colour codes were left in"
    has 'herdr: 0.9.5 → 0.9.6' "the home fixture's diff is missing"
    has '<code>desktop-x86_64</code>: 4 packages changed version' "the desktop count is wrong"
    hasnt 'glibc: +12.0 KiB' "a size-only line was kept"
    hasnt $'\033' "a terminal escape got into the description"

    # The NVIDIA driver alone also needs a reboot.
    d=$TMPDIR/nv; cp -r $fx/diffs $d; chmod -R u+w $d
    echo '{"kernel":"6.18.64","nvidia":"580.99.00","tailscale":"1.104.5"}' > $d/versions-after.json
    body=$(bash $report $fx/old.lock $fx/new.lock $d pass)
    has '**`trial-boot`**, because nvidia moved' "a driver-only move does not send a NixOS host to trial-boot"
    echo '{"kernel":"6.18.64","nvidia":"580.95.05","tailscale":"1.104.6"}' > $d/versions-after.json
    body=$(bash $report $fx/old.lock $fx/new.lock $d pass)
    has '`safe-switch` (kernel and NVIDIA driver unchanged)' "a move with no reboot is not sent to safe-switch"

    # A failed run, and no diff at all.
    body=$(bash $report $fx/old.lock $fx/new.lock $TMPDIR/none $'checks / vm (x86_64-linux)\nclosure diff')
    has '**Checks: FAILING.**' "a failed run is not marked failing"
    has '> - `checks / vm (x86_64-linux)`' "the failed job is not named"
    has '> - `closure diff`' "the second failed job is not named"
    hasnt '**Checks: pass.**' "a failed run is said to pass"
    has 'The closure diff could not be made' "a missing diff is not said to be missing"
    has 'it refuses and says `trial-boot`' "without versions the owner is not told what safe-switch does"

    # Long diffs are cut to fit, with the blocks closed.
    d=$TMPDIR/long; mkdir -p $d
    for i in $(seq 1 3000); do echo "pkg$i: 1.$i → 2.$i, +1.0 KiB"; done > $d/big.diff
    body=$(MAX_BYTES=20000 bash $report $fx/old.lock $fx/new.lock $d pass)
    n=$(printf '%s' "$body" | wc -c)
    [ "$n" -le 20000 ] || fail "a long diff gave $n bytes, over MAX_BYTES=20000"
    has '**Cut short:**' "a cut description does not say so"
    [ $(( $(grep -c '^```' <<<"$body") % 2 )) -eq 0 ] || fail "a cut description leaves a code block open"
    [ "$(grep -c '^<details>' <<<"$body")" -eq "$(grep -c '^</details>' <<<"$body")" ] || fail "a cut description leaves a details element open"

    echo "flake-bump: the description lists moved inputs, versions, the reboot decision, version-only diff lines, failures by name, and fits"
    touch $out
  ''
