#!/usr/bin/env bash
# flake-bump-report: the description of the weekly flake.lock pull request
# (.github/workflows/flake-bump.yml), produced from files alone, with no model and no network:
#
#   flake-bump-report.sh OLD.lock NEW.lock DIFFS RESULT [RUN_URL]
#
#   OLD.lock, NEW.lock  flake.lock before and after `nix flake update`.
#   DIFFS               a directory: <fixture>.diff (nix store diff-closures output), and
#                       versions-before.json / versions-after.json ({"kernel": "6.18.64", ...});
#                       an empty or missing directory says the diff could not be made.
#   RESULT              "pass", or the names of the failed jobs, one per line.
#   RUN_URL             the workflow run, linked from the status line.
#
# Prints Markdown on stdout, at most MAX_BYTES (default 60000; GitHub refuses a body over 65536).
# Checked by nix/checks/flake-bump.nix.
set -euo pipefail

old=${1:?old flake.lock}
new=${2:?new flake.lock}
diffs=${3:?diff directory}
result=${4:?pass, or the failed jobs}
run_url=${5:-}
max=${MAX_BYTES:-60000}

# ── Status ───────────────────────────────────────────────────────────────────
run_link=${run_url:+ ([run]($run_url))}
if [[ $result == pass ]]; then
  echo "**Checks: pass.** Every job of \`nix.yml\` ran on this lock in the same run$run_link."
else
  echo "> [!CAUTION]"
  echo "> **Checks: FAILING.** Do not merge as it is$run_link. Failed:"
  while IFS= read -r job; do
    [[ -n $job ]] && echo "> - \`$job\`"
  done <<< "$result"
fi
echo
echo "Made by \`.github/workflows/flake-bump.yml\`: \`nix flake update\` on \`${BASE:-master}\`, no model involved."
echo "This pull request is updated in place each week until it is merged or closed."
echo

# ── Inputs ───────────────────────────────────────────────────────────────────
# Every lock node with a revision, old and new. A github node links to the comparison.
echo "## Inputs that moved"
echo
moved=$(jq -rn --slurpfile o "$old" --slurpfile n "$new" '
  def nodes($l): $l.nodes | with_entries(select(.value.locked.rev != null));
  def day($t): if $t then ($t | strftime("%Y-%m-%d")) else "?" end;
  nodes($o[0]) as $a | nodes($n[0]) as $b
  | ($a + $b | keys[]) as $k
  | ($a[$k].locked // null) as $x | ($b[$k].locked // null) as $y
  | select(($x.rev // "") != ($y.rev // ""))
  | ($y // $x) as $l
  | "| `\($k)` | "
    + (if $x then "`\($x.rev[:10])` \(day($x.lastModified))" else "(new)" end) + " | "
    + (if $y then "`\($y.rev[:10])` \(day($y.lastModified))" else "(removed)" end) + " | "
    + (if $x and $y and $l.type == "github"
       then "[compare](https://github.com/\($l.owner)/\($l.repo)/compare/\($x.rev)...\($y.rev))"
       else "" end) + " |"')
if [[ -z $moved ]]; then
  echo "None: flake.lock changed without a revision moving (a hash or a date only)."
else
  echo "| Input | Was | Now | |"
  echo "|---|---|---|---|"
  echo "$moved"
fi
echo

# ── What it means for a machine ──────────────────────────────────────────────
vb=$diffs/versions-before.json
va=$diffs/versions-after.json
echo "## On a machine"
echo
if [[ -s $vb && -s $va ]]; then
  echo "| | Before | After |"
  echo "|---|---|---|"
  jq -rn --slurpfile b "$vb" --slurpfile a "$va" '
    ($b[0] + $a[0] | keys_unsorted[]) as $k
    | "| \($k) | \($b[0][$k] // "-") | \($a[0][$k] // "-")"
      + (if ($b[0][$k] // "") != ($a[0][$k] // "") then " **(moved)**" else "" end) + " |"'
  echo
  reboot=$(jq -rn --slurpfile b "$vb" --slurpfile a "$va" '
    [ "kernel", "nvidia" ][] | select(($b[0][.] // "") != ($a[0][.] // ""))')
else
  echo "Versions could not be read (see the run)."
  echo
  reboot=unknown
fi
echo "After merging, in each machine closure:"
echo
echo "1. Move the closure's pin: \`nix flake update highwind\` (or the closure's own bump script), and commit the lock."
echo "2. \`highwind-switch\` for each user."
if [[ $reboot == unknown ]]; then
  echo "3. On a NixOS host: \`safe-switch\`; it refuses and says \`trial-boot\` when the kernel or a driver moved."
elif [[ -n $reboot ]]; then
  echo "3. On a NixOS host: **\`trial-boot\`**, because $(paste -sd, - <<< "$reboot" | sed 's/,/ and /') moved (a reboot is needed); then \`safe-confirm\` from a new login."
else
  echo "3. On a NixOS host: \`safe-switch\` (kernel and NVIDIA driver unchanged), then \`safe-confirm\` from a new login."
fi
echo

# ── Closure diffs ────────────────────────────────────────────────────────────
# Only the lines where a version moved, appeared or went (diff-closures marks them with →); the
# size-only lines are dropped. The full output is in the run's artifact.
echo "## Versions, fixture by fixture"
echo
shopt -s nullglob
files=("$diffs"/*.diff)
if ((${#files[@]} == 0)); then
  echo "The closure diff could not be made (see the run)."
  exit 0
fi
body=""
for f in "${files[@]}"; do
  name=$(basename "$f" .diff)
  # diff-closures colours its output on a terminal; strip any escape that got through.
  lines=$(sed 's/\x1b\[[0-9;]*m//g' "$f" | grep '→' || true)
  count=$(grep -c . <<< "$lines" || true)
  body+="<details><summary><code>$name</code>: $count packages changed version</summary>"$'\n\n'
  if ((count)); then
    body+='```'$'\n'"$lines"$'\n''```'$'\n'
  else
    body+="No version moved."$'\n'
  fi
  body+=$'\n'"</details>"$'\n\n'
done
# The part above is small; the diffs are what can be long. Cut at a line, in bytes, then close
# whatever code block and details element the cut left open.
limit=$((max - 4000))
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
printf '%s' "$body" > "$tmp"
if (($(wc -c < "$tmp") > limit)); then
  body=$(head -c "$limit" "$tmp" | sed '$d')
  fences=$(grep -c '^```' <<< "$body" || true)
  ((fences % 2 == 0)) || body+=$'\n```'
  opened=$(grep -c '^<details>' <<< "$body" || true)
  closed=$(grep -c '^</details>' <<< "$body" || true)
  ((opened == closed)) || body+=$'\n\n</details>'
  body+=$'\n\n'"**Cut short:** the full diffs are in the run's \`closure-diffs\` artifact."$'\n'
fi
printf '%s' "$body"
