# A store directory laid out like $HOME: the union of the Stow packages, minus the scripts
# (packaged with rewritten interpreters in scripts.nix). Only these directories are in the
# source, so an edit elsewhere in the repo does not rebuild it.
{ lib, runCommand }:
let
  fs = lib.fileset;
  root = ../..;
  stowPackages = [
    "atuin"
    "ghostty"
    "herdr"
    "nvim"
    "starship"
    "zsh"
  ];
  fileset = fs.difference (fs.unions (map (p: root + "/${p}") stowPackages)) (
    root + "/herdr/.local/bin"
  );
  src = fs.toSource { inherit root fileset; };

  # ── Machine-specific content ─────────────────────────────────────────────
  # What no file here may contain outside a comment (link-modes checks it), because it belongs
  # to one machine's own flake: a directory directly under the home that is not hidden (a
  # checkout, a project: ~/highwind, $HOME/src), or a herdr-plus project or worktree entry,
  # which names one. Configs reach only dot-directories under the home. ERE, for grep -E.
  machineSpecificPattern = ''(~|\$HOME|\$\{HOME\})/[[:alnum:]_]|^[[:space:]]*(working_dir|repo)[[:space:]]*='';

  # Each file as { pkg; rel; }, rel being its path under $HOME, for the Home Manager
  # module to link one by one. passthru only, so the build itself is unchanged.
  files = lib.concatMap (
    p:
    map (
      f:
      let
        rel = lib.removePrefix "./" (lib.path.removePrefix (root + "/${p}") f);
      in
      {
        pkg = p;
        inherit rel;
      }
    ) (fs.toList (fs.intersection fileset (root + "/${p}")))
  ) stowPackages;
in
runCommand "highwind-home-tree" { passthru = { inherit stowPackages files machineSpecificPattern; }; } ''
  mkdir -p $out
  for p in ${lib.escapeShellArgs stowPackages}; do
    # "dir/." copies the dotfiles too.
    cp -r ${src}/$p/. $out/
    chmod -R u+w $out
  done
  # Two packages placing the same file would mean one silently wins.
  want=$(cd ${src} && find ${lib.escapeShellArgs stowPackages} -type f | wc -l)
  got=$(find $out -type f | wc -l)
  [ "$want" -eq "$got" ] || { echo "home-tree: $want files in, $got out (a path collides)" >&2; exit 1; }
''
