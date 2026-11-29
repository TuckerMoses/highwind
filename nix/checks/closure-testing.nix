# closure-testing: the three tools any machine closure can test with, none of which names a
# machine (docs/machine-closures.md, "Trying a change").
#
# - highwind-switch stays small: its closure holds no sandbox and none of the base's full tools
#   (go, cargo, rustc would follow into every home that installs it, a Mac's included); --sandbox
#   runs the sandbox from the closure's own pinned highwind (nix run --inputs-from), or from --base.
# - highwind-switch --sandbox: with a fake nix, the closure's configuration is evaluated with
#   only home.homeDirectory changed to the throwaway HOME and with launchd agents, macOS defaults
#   and systemd user services forced off; its activation runs in that HOME (as that HOME's user,
#   with --driver-version 1); the command runs there; the HOME is gone afterwards; --base reaches
#   nix as --override-input highwind.
# - highwind-pkg try: each attribute is checked, nix shell gets the configuration's own pkgs and
#   the command; a missing attribute is refused; no list changes and nothing switches.
# - host-vm: on a host made with lib.mkHost, the guest module puts host-check's relaxations, the i6300esb watchdog (x86-64) and
#   the boot-time run into the VM only (the host's own system is unchanged); with a fake nix and
#   a fake VM, host-vm prints the guest's report and exits with its code, reports a VM that gave
#   no answer (2), and leaves no temporary directory.
{
  pkgs,
  self,
}:
let
  lib = pkgs.lib;
  d = pkgs.highwind;

  # ── host-vm's guest module, on a host that relaxes nothing itself ────────
  # As a closure writes one (the machine-closure check's myhost); the vm fixtures relax
  # host-check on their own, so they would prove nothing here.
  host = self.lib.mkHost "myhost" "x86_64-linux" (
    { config, ... }:
    {
      imports = [ self.nixosModules.disk-efi-btrfs ];
      disko.devices.disk.main.device = "/dev/disk/by-id/nvme-EXAMPLE";
      networking.hostName = "myhost";
      lifeline = {
        user = "alice";
        authorizedKeys = [ (lib.fileContents ../../nixos/test/keys/id_ed25519.pub) ];
        flakeDir = "/home/${config.lifeline.user}/machinery";
      };
    }
  );
  guest = (host.extendModules { modules = [ ../../nixos/modules/host-vm-guest.nix ]; }).config;
  vm = guest.virtualisation.vmVariant;
  check = cond: msg: lib.assertMsg cond "closure-testing: ${msg}";

  hostVm = pkgs.callPackage ../../nixos/modules/host-vm-package.nix {
    flakeDir = "/nonexistent/flake";
    flakeAttr = "myhost";
  };
in
assert check (!vm.hostCheck.requireTailnet) "the VM still requires the tailnet";
assert check (!vm.hostCheck.requireUefiBoot) "the VM still requires UEFI boot";
assert check (!vm.hostCheck.requireFirmwareOrder) "the VM still requires the firmware order";
assert check vm.hostCheck.requireWatchdog "the x86-64 VM relaxes the watchdog although it has an i6300esb";
assert check (lib.elem "-device i6300esb" vm.virtualisation.qemu.options) "the x86-64 VM has no i6300esb";
assert check (vm.systemd.services ? host-vm-check) "the VM does not run host-check at boot";
assert check (
  lib.hasPrefix "/run/wrappers/bin:" vm.systemd.services.host-vm-check.environment.PATH
) "the VM's host-check run does not find the setuid sudo first (its sudo check fails with the store's sudo)";
assert check (
  guest.hostCheck.requireTailnet && guest.hostCheck.requireUefiBoot && guest.hostCheck.requireFirmwareOrder
) "the guest module relaxed host-check on the host's own system, not only in the VM";
assert check (!(guest.systemd.services ? host-vm-check)) "the guest module added its boot-time run to the host's own system";
assert check (
  guest.system.build.toplevel.drvPath == host.config.system.build.toplevel.drvPath
) "the guest module changes the host's own system";
assert check (lib.elem "host-vm" (map (p: p.name or "") host.config.environment.systemPackages)) "a host made with lib.mkHost has no host-vm";
pkgs.runCommand "check-closure-testing" {
  nativeBuildInputs = [ pkgs.jq ];
  switchClosure = pkgs.closureInfo { rootPaths = [ d.highwind-switch ]; };
} ''
  set -euo pipefail
  fail() { echo "closure-testing: FAIL: $*" >&2; exit 1; }
  t=$TMPDIR/ct
  mkdir -p "$t/bin" "$t/closure"
  touch "$t/closure/flake.nix"
  export HOME=$t/home
  mkdir -p "$HOME"

  # ── highwind-switch's own closure ────────────────────────────────────────
  big=$(grep -E -- '-(sandbox|highwind-tools|go-[0-9]|cargo-[0-9]|rustc-[0-9])' "$switchClosure/store-paths" || true)
  [ -z "$big" ] || fail "highwind-switch's closure holds the sandbox or the full tools, which every home installing it would carry: $big"

  # ── A fake nix ───────────────────────────────────────────────────────────
  # eval: records its arguments, prints $t/eval.out. build: prints $t/build.out. shell: records
  # its arguments and runs what follows --command.
  cat > "$t/bin/nix" <<EOF
  #!${pkgs.runtimeShell}
  for a in "\$@"; do
    case \$a in eval|build|shell|run) sub=\$a; break ;; esac
  done
  printf '%s\n' "\$@" > "$t/nix-\$sub-args"
  case \$sub in
    eval)
      # A flake that exports packages.<system>.sandbox answers only when $t/exports-sandbox exists.
      case "\$*" in *"#packages."*".sandbox.name"*) [ -e "$t/exports-sandbox" ] && echo sandbox && exit 0; exit 1 ;; esac
      cat "$t/eval.out" ;;
    build) cat "$t/build.out" ;;
    shell) while (( \$# )) && [[ \$1 != --command ]]; do shift; done; shift; exec "\$@" ;;
    run) exit 0 ;;
  esac
  EOF
  chmod +x "$t/bin/nix"
  export PATH="$t/bin:$PATH"

  # ── highwind-switch --sandbox ────────────────────────────────────────────
  printf '#!${pkgs.runtimeShell}\nwhile :; do ${pkgs.coreutils}/bin/sleep 1; done\n' > "$t/atuin-fake-daemon"
  chmod +x "$t/atuin-fake-daemon"
  # A fake activation package: records HOME, USER and its arguments, and fills .nix-profile.
  gen=$t/gen
  mkdir -p "$gen/home-files" "$gen/home-path/bin"
  cat > "$gen/activate" <<EOF
  #!${pkgs.runtimeShell}
  { echo "HOME=\$HOME"; echo "USER=\$USER"; echo "ARGS=\$*"; } > "$t/activated"
  ${pkgs.coreutils}/bin/mkdir -p "\$HOME/.nix-profile/bin"
  printf '#!${pkgs.runtimeShell}\necho from-the-closure\n' > "\$HOME/.nix-profile/bin/probe"
  ${pkgs.coreutils}/bin/chmod +x "\$HOME/.nix-profile/bin/probe"
  # An atuin that records any call (the cleanup must make none), and a running "daemon" whose pid
  # is in the sandbox's own pidfile: the sandbox must stop it on the way out.
  printf '#!${pkgs.runtimeShell}\necho "\$*" >> "$t/atuin-calls"\n' > "\$HOME/.nix-profile/bin/atuin"
  ${pkgs.coreutils}/bin/chmod +x "\$HOME/.nix-profile/bin/atuin"
  ${pkgs.coreutils}/bin/mkdir -p "\$HOME/.atuin/data"
  "$t/atuin-fake-daemon" > /dev/null 2>&1 &
  echo "\$!" > "\$HOME/.atuin/data/atuin-daemon.pid"
  echo "\$!" > "$t/daemon-pid"
  EOF
  chmod +x "$gen/activate"
  echo "/fake.drv" > "$t/eval.out"
  echo "$gen" > "$t/build.out"
  sw=${d.highwind-switch}/bin/highwind-switch
  # Without HIGHWIND_SANDBOX: the sandbox comes from the closure's pinned highwind, or from --base.
  unset HIGHWIND_SANDBOX
  "$sw" --sandbox --flake "$t/closure" --config alice@myhost -- true >/dev/null 2>&1 || fail "highwind-switch --sandbox (nix run) failed"
  args=$(cat "$t/nix-run-args")
  grep -qx -- --inputs-from <<<"$args" && grep -qxF "$t/closure" <<<"$args" && grep -qx 'highwind#sandbox' <<<"$args" \
    || fail "--sandbox did not run highwind#sandbox from the closure's inputs: $args"
  grep -qx -- --closure <<<"$args" && grep -qx alice@myhost <<<"$args" || fail "--sandbox did not pass the closure and config on: $args"
  "$sw" --sandbox --flake "$t/closure" --config alice@myhost --base "$t/closure" -- true >/dev/null 2>&1 || fail "--sandbox --base (nix run) failed"
  grep -qxF "$t/closure#sandbox" "$t/nix-run-args" || fail "--sandbox --base did not run the base's sandbox: $(cat "$t/nix-run-args")"
  # A flake that exports a sandbox itself (highwind, for its own fixtures) runs its own.
  touch "$t/exports-sandbox"
  "$sw" --sandbox --flake "$t/closure" --config alice@myhost -- true >/dev/null 2>&1 || fail "--sandbox on a flake with its own sandbox failed"
  grep -qxF "$t/closure#sandbox" "$t/nix-run-args" && ! grep -qx -- --inputs-from "$t/nix-run-args" \
    || fail "--sandbox on a flake that exports a sandbox did not run that one: $(cat "$t/nix-run-args")"
  rm -f "$t/exports-sandbox"
  # With it: that program, here the real one from this build.
  export HIGHWIND_SANDBOX=${d.sandbox}/bin/sandbox
  res=$("$sw" --sandbox --flake "$t/closure" --config alice@myhost --base "$t/closure" -- \
    ${pkgs.runtimeShell} -c 'echo "inside=$HOME"; probe' 2>&1) || fail "highwind-switch --sandbox failed: $res"
  sbhome=$(sed -n 's/^HOME=//p' "$t/activated")
  [[ $sbhome == /tmp/dfs.* || $sbhome == /private/tmp/dfs.* ]] || fail "the activation ran with HOME=$sbhome, not a throwaway HOME"
  [[ $sbhome != "$HOME" ]] || fail "the activation ran in the caller's HOME"
  grep -qx "ARGS=--driver-version 1" "$t/activated" || fail "the activation was not run with --driver-version 1: $(cat "$t/activated")"
  grep -qxF "inside=$sbhome" <<<"$res" || fail "the command did not run in the throwaway HOME: $res"
  grep -qx from-the-closure <<<"$res" || fail "the command did not get the activated profile's PATH: $res"
  [ ! -e "$sbhome" ] || fail "the throwaway HOME $sbhome is left behind"
  dpid=$(cat "$t/daemon-pid")
  for _ in $(seq 1 50); do kill -0 "$dpid" 2>/dev/null || break; sleep 0.1; done
  if kill -0 "$dpid" 2>/dev/null; then kill "$dpid"; fail "the sandbox did not stop atuin's daemon on the way out (a prompt autostarts it, and it would outlive the HOME)"; fi
  [ ! -s "$t/atuin-calls" ] || fail "the sandbox's cleanup ran atuin, which can write into the real home: $(cat "$t/atuin-calls")"
  args=$(cat "$t/nix-eval-args")
  grep -qxF "$t/closure#homeConfigurations.\"alice@myhost\"" <<<"$args" || fail "--sandbox did not evaluate the closure's alice@myhost: $args"
  grep -qF "home.homeDirectory = lib.mkForce \"$sbhome\";" <<<"$args" || fail "--sandbox's overlay does not set home.homeDirectory to $sbhome: $args"
  for want in 'launchd.enable = lib.mkForce false;' 'systemd.user.startServices = lib.mkForce false;' \
    'targets.darwin.defaults = lib.mkForce { };' 'targets.darwin.currentHostDefaults = lib.mkForce { };'; do
    grep -qF -- "$want" <<<"$args" || fail "--sandbox's overlay lacks: $want"
  done
  grep -qx -- --override-input <<<"$args" && grep -qx highwind <<<"$args" || fail "--base did not reach nix as --override-input highwind"
  ! "$sw" --sandbox --dry-run --flake "$t/closure" >/dev/null 2>&1 || fail "--sandbox --dry-run was accepted"
  ! "$sw" --herdr --flake "$t/closure" >/dev/null 2>&1 || fail "--herdr without --sandbox was accepted"
  echo "closure-testing: highwind-switch --sandbox builds the closure's configuration for a throwaway HOME, activates and runs there, and removes it"

  # ── highwind-pkg try ─────────────────────────────────────────────────────
  pkg=${d.highwind-pkg}/bin/highwind-pkg
  mkdir -p "$t/closure/packages"
  printf 'bat\n' > "$t/closure/packages/common.txt"
  cp "$t/closure/packages/common.txt" "$t/list-before"
  echo '{"hello": "ok", "unstable.uv": "ok", "nosuch": "missing"}' > "$t/eval.out"
  res=$("$pkg" try hello unstable.uv --flake "$t/closure" --config alice@myhost -- echo ran-inside 2>&1) || fail "highwind-pkg try failed: $res"
  grep -qx ran-inside <<<"$res" || fail "try did not run the command: $res"
  args=$(cat "$t/nix-shell-args")
  for i in "$t/closure#homeConfigurations.\"alice@myhost\".pkgs.hello" "$t/closure#homeConfigurations.\"alice@myhost\".pkgs.unstable.uv"; do
    grep -qxF -- "$i" <<<"$args" || fail "try did not give nix shell $i: $args"
  done
  ! res=$("$pkg" try nosuch --flake "$t/closure" --config alice@myhost -- true 2>&1) || fail "try of a missing attribute succeeded"
  [[ $res == *"has no attribute nosuch"* ]] || fail "try of a missing attribute: $res"
  cmp -s "$t/list-before" "$t/closure/packages/common.txt" || fail "try changed the list"
  echo "closure-testing: highwind-pkg try checks each attribute and opens nix shell on the closure's pkgs, changing nothing"

  # ── host-vm ──────────────────────────────────────────────────────────────
  # A fake VM: its run script writes a report and an exit code where the guest would.
  mkdir -p "$t/vm/bin"
  cat > "$t/vm/bin/run-myhost-vm" <<EOF
  #!${pkgs.runtimeShell}
  [ -n "\$SHARED_DIR" ] || exit 9
  [ "\$NIX_DISK_IMAGE" = "\$TMPDIR/disk.qcow2" ] || exit 9
  case \$(cat "$t/vm-mode") in
    pass) echo "fake host-check: all passed" > "\$SHARED_DIR/host-check.out"; echo 0 > "\$SHARED_DIR/host-check.rc" ;;
    fail) echo "fake host-check: 1 FAILED" > "\$SHARED_DIR/host-check.out"; echo 1 > "\$SHARED_DIR/host-check.rc" ;;
    silent) echo "kernel panic, as far as the console shows" ;;
  esac
  EOF
  chmod +x "$t/vm/bin/run-myhost-vm"
  echo "/fake-vm.drv" > "$t/eval.out"
  echo "$t/vm" > "$t/build.out"
  mkdir -p "$t/vmtmp"
  hv() { TMPDIR="$t/vmtmp" ${hostVm}/bin/host-vm --flake "$t/closure" "$@" 2>&1; }
  echo pass > "$t/vm-mode"
  res=$(hv) || fail "host-vm with a passing guest exited non-zero: $res"
  grep -qx "fake host-check: all passed" <<<"$res" || fail "host-vm did not print the guest's report: $res"
  grep -qxF "$t/closure#nixosConfigurations.\"myhost\"" "$t/nix-eval-args" || fail "host-vm did not build its own host by default: $(cat "$t/nix-eval-args")"
  echo fail > "$t/vm-mode"
  rc=0; res=$(hv) || rc=$?
  [ $rc -eq 1 ] || fail "host-vm with a failing guest exited $rc, not 1: $res"
  echo silent > "$t/vm-mode"
  rc=0; res=$(hv --timeout 1) || rc=$?
  [ $rc -eq 2 ] || fail "host-vm with a VM that gave no answer exited $rc, not 2: $res"
  [[ $res == *"kernel panic, as far as the console shows"* ]] || fail "host-vm did not show the console of a VM that gave no answer: $res"
  [ -z "$(ls -A "$t/vmtmp")" ] || fail "host-vm left $(ls "$t/vmtmp") behind"
  hv --base /some/highwind > /dev/null || true
  grep -qx -- --override-input "$t/nix-eval-args" || fail "host-vm --base did not override the highwind input"
  echo "closure-testing: host-vm reports the guest's host-check and its code, reports a silent VM, and cleans up; the guest's relaxations are in the VM only"
  touch $out
''
