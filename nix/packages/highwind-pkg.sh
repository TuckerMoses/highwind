# highwind-pkg: add or remove a package in one of the machine closure's package lists
# (packages/<name>.txt, read through highwind.packageLists), then switch with highwind-switch.
# It never installs into a Nix profile itself and never commits. Packaged by highwind-pkg.nix
# (writeShellApplication adds the strict mode and PATH; HIGHWIND_PKG_SWITCH is the packaged
# highwind-switch, used when none is on PATH).

usage() {
  cat <<'EOF'
Usage: highwind-pkg add <attr>... [--list NAME] [--no-switch]
       highwind-pkg remove <attr>... [--list NAME] [--no-switch]
       highwind-pkg list [--list NAME]
       highwind-pkg search <term>...
       highwind-pkg try <attr>... [-- COMMAND...]

Edits <closure>/packages/NAME.txt (NAME default: common), one nixpkgs attribute path per line,
then runs highwind-switch. If the switch fails, the list is put back as it was. Nothing is
committed: it ends by printing the git commit line to run.

  add       Checks each attribute in the nixpkgs the closure pins (through
            homeConfigurations."USER@HOST".pkgs), refuses one already listed, appends it
            (in order, if the list is sorted), then switches. One the opinionated tool set
            installs here (highwind.opinionated.packages) is refused, as is one it excludes.
  remove    Deletes each attribute's line (an attribute not listed is an error), then switches.
            For one the opinionated tool set installs, it prints the exclude line instead.
  list      Prints the attributes in the list.
  search    nix search in the nixpkgs the closure pins.
  try       A shell with those packages, from the nixpkgs the closure pins (checked as for
            add), or COMMAND run with them. Nothing is installed, no list changes, no switch.

  --flake DIR    The closure's checkout. Default: $HIGHWIND_FLAKE, else the path in
                 $XDG_CONFIG_HOME/highwind/flake (the highwind.flake option writes it).
  --config NAME  The configuration (default: <user>@<short hostname>, or <user>@mac on macOS).
  --list NAME    The list: packages/NAME.txt in the closure. Default: common.
  --no-switch    Edit the list only.
EOF
}

die() {
  echo "highwind-pkg: $*" >&2
  exit 1
}

# ── Arguments ────────────────────────────────────────────────────────────────
cmd=${1:-}
case $cmd in
  add | remove | list | search | try) shift ;;
  -h | --help | help) usage; exit 0 ;;
  '') usage >&2; exit 1 ;;
  *) usage >&2; die "unknown command: $cmd" ;;
esac
flake=""
config=""
name=common
switch=1
args=()
cmdline=()
while (($#)); do
  case $1 in
    --) [[ $cmd == try ]] || { usage >&2; die "-- goes with try"; }; shift; cmdline=("$@"); break ;;
    --flake) flake=${2:?--flake needs a directory}; shift 2 ;;
    --config) config=${2:?--config needs a name}; shift 2 ;;
    --list) name=${2:?--list needs a name}; shift 2 ;;
    --no-switch) switch=0; shift ;;
    -h | --help) usage; exit 0 ;;
    -*) usage >&2; die "unknown option: $1" ;;
    *) args+=("$1"); shift ;;
  esac
done
case $cmd in
  add | remove | search | try) ((${#args[@]})) || die "$cmd needs at least one argument" ;;
  list) ((${#args[@]} == 0)) || die "list takes no arguments" ;;
esac
[[ $name =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "--list wants a plain name like common, not '$name'"
if [[ $cmd == add || $cmd == remove || $cmd == try ]]; then
  attr_re="^[A-Za-z_][A-Za-z0-9_'-]*(\.[A-Za-z_][A-Za-z0-9_'-]*)*$"
  for a in "${args[@]}"; do
    [[ $a =~ $attr_re ]] || die "'$a' is not a nixpkgs attribute path (like ripgrep or python312Packages.grip)"
  done
  dup=$(printf '%s\n' "${args[@]}" | sort | uniq -d | head -1)
  [[ -z $dup ]] || die "$dup is given twice"
fi

# ── Closure ──────────────────────────────────────────────────────────────────
# As highwind-switch finds it, without its last fallback: the base has no package list.
flake_file=${XDG_CONFIG_HOME:-$HOME/.config}/highwind/flake
if [[ -z $flake && -n ${HIGHWIND_FLAKE:-} ]]; then
  flake=$HIGHWIND_FLAKE
elif [[ -z $flake && -s $flake_file ]]; then
  IFS= read -r flake < "$flake_file" || true
fi
[[ -n $flake ]] || die "no machine closure: give --flake DIR, set \$HIGHWIND_FLAKE, or set highwind.flake in the closure (docs/machine-closures.md)"
[[ -e $flake/flake.nix ]] || die "no flake.nix in $flake"
flake=$(cd "$flake" && pwd)

if ! command -v nix > /dev/null 2>&1; then
  PATH="$PATH:/nix/var/nix/profiles/default/bin:$HOME/.nix-profile/bin"
fi
command -v nix > /dev/null 2>&1 || die "nix is not on PATH and not in /nix/var/nix/profiles/default/bin"
nixFlags=(--extra-experimental-features "nix-command flakes")
if [[ $(uname -s) == Darwin ]]; then host=mac; else host=$(uname -n); fi
config=${config:-$(id -un)@${host%%.*}}
hc="$flake#homeConfigurations.\"$config\""

# ── Search ───────────────────────────────────────────────────────────────────
# The closure's pinned nixpkgs is the source of its configuration's pkgs; nix search reads it
# as a flake (its legacyPackages), which a configuration's pkgs set cannot be searched as.
if [[ $cmd == search ]]; then
  err=$(mktemp)
  trap 'rm -f "$err"' EXIT
  src=$(nix "${nixFlags[@]}" eval --raw "$hc.pkgs.path" 2> "$err") \
    || die "could not evaluate homeConfigurations.\"$config\" in $flake: $(tail -5 "$err")"
  nix "${nixFlags[@]}" search --json "path:$src" "${args[@]}" 2> "$err" \
    | jq -r 'to_entries[]
        | (.key | sub("^legacyPackages\\.[^.]+\\."; "")) as $a
        | (.value.description // "") as $d
        | "\($a)  \(.value.version)  \(if ($d | length) > 70 then $d[:69] + "…" else $d end)"' \
    || die "nix search failed: $(tail -5 "$err")"
  exit 0
fi

# ── Try ──────────────────────────────────────────────────────────────────────
# Each attribute as add checks it, then nix shell on the configuration's own pkgs: the same
# packages a switch would build, and nothing installed or written.
if [[ $cmd == try ]]; then
  want=$(printf '"%s" ' "${args[@]}")
  err=$(mktemp)
  trap 'rm -f "$err"' EXIT
  info=$(nix "${nixFlags[@]}" eval --json "$hc" --apply "hc: let p = hc.pkgs; l = p.lib; in
    l.genAttrs [ $want ] (a: let path = l.splitString \".\" a; in
      if !l.hasAttrByPath path p then \"missing\"
      else let d = l.getAttrFromPath path p; in
        if !l.isDerivation d then \"set\"
        else if l.meta.availableOn p.stdenv.hostPlatform d then \"ok\" else \"unavailable\")" 2> "$err") \
    || die "could not evaluate homeConfigurations.\"$config\" in $flake: $(tail -5 "$err")"
  inst=()
  for a in "${args[@]}"; do
    case $(jq -r --arg a "$a" '.[$a]' <<< "$info") in
      ok) inst+=("$hc.pkgs.$a") ;;
      unavailable) die "$a is not available on this system" ;;
      set) die "$a is a set of packages, not a package; name one inside it" ;;
      *) die "nixpkgs (as pinned by $flake) has no attribute $a; try: highwind-pkg search $a" ;;
    esac
  done
  ((${#cmdline[@]})) || {
    echo "highwind-pkg: a shell with ${args[*]} from $flake's pinned nixpkgs; nothing is installed (exit to leave)" >&2
    cmdline=("${SHELL:-bash}")
  }
  exec nix "${nixFlags[@]}" shell "${inst[@]}" --command "${cmdline[@]}"
fi

# ── List file ────────────────────────────────────────────────────────────────
rel="packages/$name.txt"
file="$flake/$rel"
[[ -f $file ]] || die "no list $rel in $flake. To start one: create it, add it to highwind.packageLists in the user's file, git -C $flake add $rel, and switch"
if git -C "$flake" rev-parse --is-inside-work-tree > /dev/null 2>&1; then
  git -C "$flake" ls-files --error-unmatch -- "$rel" > /dev/null 2>&1 \
    || die "$rel is not tracked by git, so the flake cannot see it: git -C $flake add $rel"
fi

# The attribute on each line, comments and blanks dropped.
attrs() { sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$file"; }

if [[ $cmd == list ]]; then
  attrs
  exit 0
fi

# ── Check ────────────────────────────────────────────────────────────────────
# One evaluation: the lists the configuration reads, and for `add` what each attribute is in
# the pinned nixpkgs (the same pkgs the switch builds with). The attributes were checked
# against the pattern above, so they are safe inside the Nix string.
want=""
if [[ $cmd == add ]]; then want=$(printf '"%s" ' "${args[@]}"); fi
expr="hc: let p = hc.pkgs; l = p.lib; in {
  lists = map toString (hc.config.highwind.packageLists or [ ]);
  provided = hc.config.highwind.opinionated.packages.provided or { };
  excluded = hc.config.highwind.opinionated.packages.exclude or [ ];
  attrs = l.genAttrs [ $want ] (a: let path = l.splitString \".\" a; in
    if !l.hasAttrByPath path p then \"missing\"
    else let d = l.getAttrFromPath path p; in
      if !l.isDerivation d then \"set\"
      else if l.meta.availableOn p.stdenv.hostPlatform d then \"ok\" else \"unavailable\");
}"
err=$(mktemp)
backup=$(mktemp)
trap 'rm -f "$err" "$backup"' EXIT
info=$(nix "${nixFlags[@]}" eval --json "$hc" --apply "$expr" 2> "$err") \
  || die "could not evaluate homeConfigurations.\"$config\" in $flake: $(tail -5 "$err")"
jq -e --arg f "/$rel" 'any(.lists[]; endswith($f))' <<< "$info" > /dev/null \
  || die "homeConfigurations.\"$config\" does not read $rel (add it to highwind.packageLists), so changing it would change nothing"

listed() { attrs | grep -qxF -- "$1"; }
# The opinionated tool group that installs $1 here, if any (highwind.opinionated.packages).
group() { jq -r --arg a "$1" '.provided[$a] // empty' <<< "$info"; }
excluded() { jq -e --arg a "$1" '.excluded | index($a) != null' <<< "$info" > /dev/null; }
cp "$file" "$backup"
if [[ $cmd == add ]]; then
  for a in "${args[@]}"; do
    status=$(jq -r --arg a "$a" '.attrs[$a]' <<< "$info")
    case $status in
      ok) ;;
      unavailable) echo "highwind-pkg: $a is not available on this system; it is listed, and skipped here" >&2 ;;
      set) die "$a is a set of packages, not a package; name one inside it" ;;
      *) die "nixpkgs (as pinned by $flake) has no attribute $a; try: highwind-pkg search $a" ;;
    esac
    if listed "$a"; then die "$a is already in $rel"; fi
    g=$(group "$a")
    [[ -z $g ]] || die "$a is already installed by the opinionated tool set (group $g); nothing to add"
    if excluded "$a"; then
      die "$a is in highwind.opinionated.packages.exclude for $config; to have it back, delete it from that list in the closure's file for $config (not a list line)"
    fi
  done
  # In order if the attributes already are (C collation), else at the end.
  sorted=0
  if attrs | LC_ALL=C sort -c 2> /dev/null; then sorted=1; fi
  [[ ! -s $file || $(tail -c1 "$file") == "" ]] || echo >> "$file"
  for a in "${args[@]}"; do
    if ((sorted)); then
      LC_ALL=C awk -v a="$a" '
        { k = $0; sub(/#.*/, "", k); gsub(/[[:space:]]/, "", k) }
        !done && k != "" && k > a { print a; done = 1 }
        { print }
        END { if (!done) print a }' "$file" > "$file.new"
      cat "$file.new" > "$file"
      rm -f "$file.new"
    else
      echo "$a" >> "$file"
    fi
  done
  verb=add
else
  for a in "${args[@]}"; do
    if ! listed "$a"; then
      g=$(group "$a")
      [[ -z $g ]] || die "$a is not in $rel: the opinionated tool set installs it (group $g). To leave it out on this machine, set in the closure's file for $config: highwind.opinionated.packages.exclude = [ \"$a\" ];"
      die "$a is not in $rel"
    fi
    g=$(group "$a")
    [[ -z $g ]] || echo "highwind-pkg: note: $a is also in the opinionated group $g, so it stays installed" >&2
  done
  for a in "${args[@]}"; do
    LC_ALL=C awk -v a="$a" '{ k = $0; sub(/#.*/, "", k); gsub(/[[:space:]]/, "", k) } k != a' "$file" > "$file.new"
    cat "$file.new" > "$file"
    rm -f "$file.new"
  done
  verb=remove
fi
if [[ $verb == add ]]; then echo "highwind-pkg: added ${args[*]} to $rel"; else echo "highwind-pkg: removed ${args[*]} from $rel"; fi

# ── Switch ───────────────────────────────────────────────────────────────────
commit_line() {
  printf "git -C %q commit -m 'packages: %s %s' -- %q\n" "$flake" "$verb" "${args[*]//\'/}" "$rel"
}
if ((switch)); then
  sw=$(command -v highwind-switch || echo "${HIGHWIND_PKG_SWITCH:-}")
  [[ -n $sw ]] || { cat "$backup" > "$file"; die "highwind-switch not found; $rel put back as it was"; }
  if ! "$sw" --flake "$flake" --config "$config"; then
    cat "$backup" > "$file"
    die "highwind-switch failed; $rel put back as it was (the $verb of ${args[*]} undone)"
  fi
else
  echo "highwind-pkg: not switched; run highwind-switch to apply it"
fi
echo "To keep it, review and commit:"
commit_line
