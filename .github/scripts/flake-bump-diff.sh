#!/usr/bin/env bash
# flake-bump-diff: build the x86-64 fixtures with the old and the new flake.lock and write what
# moved, for flake-bump-report.sh (.github/workflows/flake-bump.yml):
#
#   flake-bump-diff.sh OLD.lock NEW.lock OUT
#
# Run from the root of a highwind checkout; its flake.lock is replaced, and put back at the end.
# Writes OUT/<fixture>.diff (nix store diff-closures) and OUT/versions-{before,after}.json (read
# by evaluation: the kernel and NVIDIA driver, which decide between safe-switch and trial-boot,
# and Tailscale).
set -euo pipefail

old=$(realpath "${1:?old flake.lock}")
new=$(realpath "${2:?new flake.lock}")
out=${3:?output directory}
mkdir -p "$out"
out=$(realpath "$out")
[[ -e flake.nix ]] || { echo "flake-bump-diff: run it from the root of a highwind checkout" >&2; exit 1; }

# Name, and the output that is built and diffed. The desktop host is the vm guest with GNOME and
# the browsers; test@vm is a user's home (herdr and the tools).
fixtures=(
  "desktop-x86_64|.#nixosConfigurations.desktop-x86_64.config.system.build.toplevel"
  "test@vm|.#homeConfigurations.\"test@vm\".activationPackage"
)
# The NVIDIA driver is read from the desktop host with it on (unfree: evaluated, never built).
versions='h: let n = h.extendModules { modules = [ { desktop.nvidia = true; } ]; }; in {
  kernel = h.config.boot.kernelPackages.kernel.version;
  nvidia = n.config.hardware.nvidia.package.version;
  tailscale = h.config.services.tailscale.package.version;
}'

saved=$(mktemp)
cp flake.lock "$saved"
trap 'cp "$saved" flake.lock; rm -f "$saved"' EXIT

build() {
  local side=$1 lock=$2 f name attr
  cp "$lock" flake.lock
  nix eval --json .#nixosConfigurations.desktop-x86_64 --apply "$versions" > "$out/versions-$side.json"
  for f in "${fixtures[@]}"; do
    name=${f%%|*} attr=${f#*|}
    echo "::group::$side: $name"
    nix build --no-link --print-out-paths "$attr" > "$out/$name.$side"
    echo "::endgroup::"
  done
}
build before "$old"
build after "$new"

for f in "${fixtures[@]}"; do
  name=${f%%|*}
  nix store diff-closures "$(cat "$out/$name.before")" "$(cat "$out/$name.after")" > "$out/$name.diff"
  rm -f "$out/$name.before" "$out/$name.after"
  echo "$name: $(grep -c '→' "$out/$name.diff" || true) packages changed version"
done
