# home-closure: the path a machine's own flake takes. A user built with lib.mkHome and
# highwind.flake set gets that path in ~/.config/highwind/flake, the file highwind-switch reads
# when it is given no --flake and no $HIGHWIND_FLAKE. The packages a highwind.packageLists file
# names are in home.path, with highwind-pkg and direnv; a name nixpkgs lacks stops the
# evaluation with a message naming the file and line, and one not built for this system is
# skipped with a warning. A name in a highwind.unfreeLists file is the one unfree package its
# nixpkgs builds; with no list, unrar stays refused. highwind.herdrSummarizer.enable adds
# herdr-summarizer to the plugins the activation links, and nothing links it when it is off.
# The user's flake registry points nixpkgs at the nixpkgs highwind is locked to, unless
# highwind.nixpkgsRegistry.enable is off.
{
  pkgs,
  self,
  system,
}:
let
  lib = pkgs.lib;
  # Built from the user name, as lib.mkHome builds the home itself, so no literal home is written.
  home = import ../lib/home-directory.nix { inherit lib; } system "alice";
  flake = "${home}/machinery";

  # The list names a Linux-only and a macOS-only package; the other system's is skipped here.
  # toString keeps each path inside the flake's source, as the module reports it.
  common = ./package-lists/common.txt;
  broken = ./package-lists/broken.txt;
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  foreign = if isDarwin then "inotify-tools" else "terminal-notifier";
  foreignLine = if isDarwin then "5" else "6";

  hm = self.lib.mkHome "alice" system {
    highwind.flake = flake;
    highwind.packageLists = [ common ];
  };
  bad = self.lib.mkHome "alice" system { highwind.packageLists = [ broken ]; };
  withUnfree = self.lib.mkHome "alice" system { highwind.unfreeLists = [ ./package-lists/unfree.txt ]; };
  builds = p: (builtins.tryEval p.drvPath).success;
  summarizerPath = "${home}/.local/share/highwind/herdr-summarizer-plugin";
  linkScript = c: c.config.home.activation.highwindHerdrPlugins.data or "";
  summarizerOn = self.lib.mkHome "alice" system { highwind.herdrSummarizer.enable = true; };
  summarizerAlone = self.lib.mkHome "alice" system {
    highwind.herdrSummarizer.enable = true;
    highwind.herdrPlugins.enable = false;
  };
  noRegistry = self.lib.mkHome "alice" system { highwind.nixpkgsRegistry.enable = false; };
  act = hm.activationPackage;
  hp = hm.config.home.path;

  # A configuration with a failed assertion throws on any access, so the message is read from
  # the reader the module turns into assertions, and the throw is caught on its own below.
  badMessages = (import ../lib/package-lists.nix { inherit lib; } {
    pkgs = hm.pkgs;
    files = [ broken ];
  }).errors;
  wantMessage = "${toString broken}, line 2: nixpkgs has no attribute no-such-package-anywhere";
  wantWarning = "highwind.packageLists: ${toString common}, line ${foreignLine}: ${foreign} is not available on ${system}; skipped";
in
assert lib.assertMsg (hm.config.home.homeDirectory == home)
  "home-closure: lib.mkHome put alice's home at ${hm.config.home.homeDirectory}, not ${home}";
assert lib.assertMsg (badMessages == [ wantMessage ])
  "home-closure: a list naming a missing attribute gave the failed assertions ${builtins.toJSON badMessages}, expected [ ${wantMessage} ]";
assert lib.assertMsg (!(builtins.tryEval bad.activationPackage.drvPath).success)
  "home-closure: a list naming a missing attribute evaluates";
assert lib.assertMsg (builds withUnfree.pkgs.unrar)
  "home-closure: unrar, named in highwind.unfreeLists, is still refused";
assert lib.assertMsg (!builds hm.pkgs.unrar)
  "home-closure: unrar, unfree and in no highwind.unfreeLists file, is allowed";
assert lib.assertMsg (!withUnfree.pkgs.config.allowUnfreePredicate { pname = "obsidian"; })
  "home-closure: highwind.unfreeLists allows a name it does not list";
assert lib.assertMsg (lib.hasInfix "[herdr-summarizer]=${summarizerPath}" (linkScript summarizerOn))
  "home-closure: highwind.herdrSummarizer.enable does not link herdr-summarizer from ${summarizerPath}";
assert lib.assertMsg (lib.hasInfix "[vim-herdr-navigation]=" (linkScript summarizerOn))
  "home-closure: with the summarizer on, the pinned plugins are no longer linked";
assert lib.assertMsg (!lib.hasInfix "herdr-summarizer" (linkScript hm))
  "home-closure: herdr-summarizer is linked with highwind.herdrSummarizer.enable off";
assert lib.assertMsg (
  lib.hasInfix "[herdr-summarizer]=" (linkScript summarizerAlone)
  && !lib.hasInfix "[vim-herdr-navigation]=" (linkScript summarizerAlone)
) "home-closure: the summarizer on and herdrPlugins off should link the summarizer alone";
assert lib.assertMsg (!noRegistry.config.nix.registry ? nixpkgs)
  "home-closure: the registry names nixpkgs with highwind.nixpkgsRegistry.enable off";
assert lib.assertMsg (lib.elem wantWarning hm.config.warnings)
  "home-closure: no warning '${wantWarning}' among ${builtins.toJSON hm.config.warnings}";
pkgs.runCommand "check-home-closure" { } ''
  fail() { echo "home-closure: FAIL: $*" >&2; exit 1; }
  f=${act}/home-files/.config/highwind/flake
  [ -e "$f" ] || fail "the activation package places no .config/highwind/flake"
  got=$(cat "$f")
  [ "$got" = ${lib.escapeShellArg flake} ] || fail ".config/highwind/flake holds '$got', not ${flake}"
  [ "$(wc -l < "$f")" -eq 1 ] || fail ".config/highwind/flake is not one line: $(cat "$f")"
  echo "home-closure: lib.mkHome places .config/highwind/flake = ${flake}"

  for b in hello figlet cowsay highwind-pkg highwind-switch direnv; do
    [ -x ${hp}/bin/$b ] || fail "home.path has no bin/$b"
  done
  [ ! -e ${hp}/bin/${foreign} ] || fail "home.path has ${foreign}, which is not for ${system}"
  grep -qx 'experimental-features = nix-command flakes' ${act}/home-files/.config/nix/nix.conf \
    || fail ".config/nix/nix.conf does not enable nix-command and flakes: $(cat ${act}/home-files/.config/nix/nix.conf)"
  r=${act}/home-files/.config/nix/registry.json
  [ -e "$r" ] || fail "the activation package places no .config/nix/registry.json"
  got=$(${lib.getExe pkgs.jq} -r '.flakes[] | select(.from.id == "nixpkgs") | .to.path' "$r")
  [ "$got" = ${self.inputs.nixpkgs.outPath} ] \
    || fail "the registry points nixpkgs at '$got', not ${self.inputs.nixpkgs.outPath}"
  echo "home-closure: nixpkgs# resolves to the nixpkgs highwind is locked to"
  [ -e ${act}/home-files/.config/direnv/lib/hm-nix-direnv.sh ] || fail "nix-direnv's library is not placed"
  echo "home-closure: the listed hello and figlet are in home.path with highwind-pkg and direnv; ${foreign} skipped with a warning; a missing attribute fails with: ${wantMessage}"
  touch $out
''
