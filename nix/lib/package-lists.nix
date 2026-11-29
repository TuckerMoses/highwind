# Reads the package lists of highwind.packageLists (docs/machine-closures.md, "Packages"). Each
# line names one attribute path of `pkgs` (ripgrep, python312Packages.grip); a `#` starts a
# comment; blank lines are skipped. A path starting with `unstable.` (unstable.uv) is taken from
# nixpkgs-unstable: pkgs.unstable where pkgs has it (lib.mkHome's does), else the `unstable` set
# the caller passes (the modules pass highwind's own nixpkgs-unstable, so a route that does not
# go through lib.mkHome, such as the NixOS option highwind.users, reads the same lists).
#
# Called as `read { pkgs; files; exclude ? [ ]; unstable ? null; }`. A line whose attribute is in `exclude` is
# dropped before it is looked up (the opinionated module's highwind.opinionated.packages.exclude).
#
# Returns { packages; attrs; excluded; warnings; errors; }: `attrs` are the attribute paths of
# `packages`, `excluded` the ones `exclude` dropped. An attribute that is missing, or is not a package,
# is an error naming the file and the line; one that exists but whose meta.platforms leave out
# this system (lib.meta.availableOn, which also honours meta.badPlatforms) is skipped with a
# warning, so one list can serve a Mac and a Linux machine. Only meta is read here, so an unfree
# or broken package still fails later with nixpkgs' own message when it is built.
{ lib }:
{
  pkgs,
  files,
  exclude ? [ ],
  unstable ? null,
}:
let
  platform = pkgs.stdenv.hostPlatform;
  # What the attribute paths are looked up in.
  pkgs' = if pkgs ? unstable || unstable == null then pkgs else pkgs // { inherit unstable; };

  entries =
    file:
    lib.filter (e: e.attr != "") (
      lib.imap1 (n: line: {
        inherit file n;
        attr = lib.trim (lib.head (lib.splitString "#" line));
      }) (lib.splitString "\n" (builtins.readFile file))
    );

  where = e: "${toString e.file}, line ${toString e.n}";

  resolve =
    e:
    let
      path = lib.splitString "." e.attr;
      p = lib.getAttrFromPath path pkgs';
    in
    if builtins.match "[A-Za-z_][A-Za-z0-9_'-]*(\\.[A-Za-z_][A-Za-z0-9_'-]*)*" e.attr == null then
      { error = "${where e}: '${e.attr}' is not an attribute path (one per line, like ripgrep)"; }
    else if !lib.hasAttrByPath path pkgs' then
      { error = "${where e}: nixpkgs has no attribute ${e.attr}"; }
    else if !lib.isDerivation p then
      { error = "${where e}: ${e.attr} is a set of packages, not a package; name one inside it"; }
    else if !lib.meta.availableOn platform p then
      { warning = "${where e}: ${e.attr} is not available on ${platform.system}; skipped"; }
    else
      { package = p; };

  all = lib.concatMap entries files;
  kept = lib.filter (e: !lib.elem e.attr exclude) all;
  results = map (e: resolve e // { inherit (e) attr; }) kept;
  pick = k: lib.concatMap (r: lib.optional (r ? ${k}) r.${k}) results;
in
{
  packages = pick "package";
  attrs = map (r: r.attr) (lib.filter (r: r ? package) results);
  excluded = lib.unique (map (e: e.attr) (lib.filter (e: lib.elem e.attr exclude) all));
  warnings = pick "warning";
  errors = pick "error";
}
