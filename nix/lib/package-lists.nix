# Reads the package lists of highwind.packageLists (docs/machine-closures.md, "Packages"). Each
# line names one attribute path of `pkgs` (ripgrep, python312Packages.grip); a `#` starts a
# comment; blank lines are skipped. A path starting with `unstable.` (unstable.uv) is taken from
# nixpkgs-unstable, where lib.mkHome's pkgs carries it.
#
# Returns { packages; warnings; errors; }: an attribute that is missing, or is not a package,
# is an error naming the file and the line; one that exists but whose meta.platforms leave out
# this system (lib.meta.availableOn, which also honours meta.badPlatforms) is skipped with a
# warning, so one list can serve a Mac and a Linux machine. Only meta is read here, so an unfree
# or broken package still fails later with nixpkgs' own message when it is built.
{ lib }:
pkgs: files:
let
  platform = pkgs.stdenv.hostPlatform;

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
      p = lib.getAttrFromPath path pkgs;
    in
    if builtins.match "[A-Za-z_][A-Za-z0-9_'-]*(\\.[A-Za-z_][A-Za-z0-9_'-]*)*" e.attr == null then
      { error = "${where e}: '${e.attr}' is not an attribute path (one per line, like ripgrep)"; }
    else if !lib.hasAttrByPath path pkgs then
      { error = "${where e}: nixpkgs has no attribute ${e.attr}"; }
    else if !lib.isDerivation p then
      { error = "${where e}: ${e.attr} is a set of packages, not a package; name one inside it"; }
    else if !lib.meta.availableOn platform p then
      { warning = "${where e}: ${e.attr} is not available on ${platform.system}; skipped"; }
    else
      { package = p; };

  results = map resolve (lib.concatMap entries files);
  pick = k: lib.concatMap (r: lib.optional (r ? ${k}) r.${k}) results;
in
{
  packages = pick "package";
  warnings = pick "warning";
  errors = pick "error";
}
