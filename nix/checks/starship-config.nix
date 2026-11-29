# starship-config (issue #12): the prompt takes its colours from a named palette
# (catppuccin_mocha), every style it uses names a colour that palette defines, the OS and
# container modules are on in front of the prompt, and what follows them keeps the order it had.
# A module rendered with truecolor shows the palette's own colour (directory: blue #89b4fa).
{ pkgs }:
let
  cfg = ../../starship/.config/starship.toml;
  # What the prompt was before the two modules: kept as it was, behind them.
  before = "$directory$git_branch$git_status$conda$nodejs$python$rust$golang$java$cmd_duration$line_break$character";
in
pkgs.runCommand "check-starship-config"
  {
    nativeBuildInputs = [
      pkgs.starship
      pkgs.yq-go
      pkgs.jq
    ];
  }
  ''
    fail() { echo "starship-config: FAIL: $*" >&2; exit 1; }
    export HOME=$TMPDIR/h STARSHIP_CONFIG=${cfg} STARSHIP_CACHE=$TMPDIR/cache COLORTERM=truecolor
    mkdir -p $HOME
    c=$(yq -o=json ${cfg})
    [ "$(jq -r .palette <<<"$c")" = catppuccin_mocha ] || fail "no palette = \"catppuccin_mocha\""
    defined=$(jq -r '.palettes.catppuccin_mocha // {} | keys[]' <<<"$c")
    [ -n "$defined" ] || fail "[palettes.catppuccin_mocha] defines no colour"
    # Every colour word in every style (and in the character's symbols) is a palette colour.
    used=$(jq -r '[.. | objects | to_entries[] | select(.key | test("style$|_symbol$")) | .value | strings]
      | map(scan("\\(([^)]*)\\)") | .[0]) + ([.. | objects | .style? | strings])
      | map(split(" ")[]) | map(select(. != "" and . != "bold" and . != "italic" and . != "dimmed" and . != "underline"))
      | unique[]' <<<"$c")
    for u in $used; do grep -qx -- "$u" <<<"$defined" || fail "a style uses '$u', which the palette does not define"; done
    [ "$(jq -r '.os.disabled' <<<"$c")" = false ] || fail "the os module is not on"
    [ "$(jq -r '.container.disabled // false' <<<"$c")" = false ] || fail "the container module is off"
    f=$(jq -r .format <<<"$c")
    [[ $f == '$os$container'* ]] || fail "the prompt does not start with \$os\$container: $f"
    [ "''${f#\$os\$container}" = '${before}' ] || fail "the rest of the prompt is not what it was: $f"
    err=$(starship print-config 2>&1 >/dev/null) || fail "starship print-config failed: $err"
    [ -z "$err" ] || fail "starship print-config printed: $err"
    drawn=$(cd $TMPDIR && starship module directory 2>&1)
    [[ $drawn == *$'\e[1;38;2;137;180;250m'* ]] || fail "the directory module is not drawn in the palette's blue (#89b4fa): $(printf %q "$drawn")"
    [ -n "$(starship module os 2>&1)" ] || fail "the os module draws nothing"
    echo "starship-config: palette catppuccin_mocha covers every style, os and container in front, the rest unchanged"
    touch $out
  ''
