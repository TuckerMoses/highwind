# host-vm: build this host's own system as a VM, boot it headless, run host-check inside, report,
# clean up (nixos/modules/host-vm.nix installs it; nixos/README.md, "Trying a change in a VM").
# It activates nothing and needs no root: the build goes to the Nix store, QEMU runs as the
# caller (with KVM where /dev/kvm is usable), and everything else lives in one temporary
# directory. The guest's additions: ./host-vm-guest.nix.
{
  lib,
  writeShellApplication,
  writeText,
  coreutils,
  gnugrep,
  flakeDir,
  flakeAttr,
}:
let
  # The expression host-vm applies to nixosConfigurations.<host>: the host plus the guest module,
  # as a VM. A file, so the module's text needs no shell quoting.
  apply = writeText "host-vm-apply.nix" ''
    h: (h.extendModules { modules = [ (${builtins.readFile ./host-vm-guest.nix}) ]; }).config.system.build.vm.drvPath
  '';
in
writeShellApplication {
  name = "host-vm";
  runtimeInputs = [
    coreutils
    gnugrep
  ];
  # nix comes from the caller's PATH, the machine's own.
  inheritPath = true;
  text = ''
    usage() {
      cat <<'EOF'
    Usage: host-vm [--flake DIR] [--host NAME] [--base DIR] [--timeout MINUTES] [--keep]

    Builds nixosConfigurations.NAME from the flake as a VM (the host's own configuration, plus what
    host-vm's guest module adds), boots it headless, runs host-check inside, prints its report and
    exits with its code: 0 all passed, 1 a check failed, 2 the VM gave no answer in time, 3 it could
    not start. Nothing on the running system changes.

      --flake DIR     the machine's flake checkout (default: ${flakeDir}, lifeline.flakeDir)
      --host NAME     the host to build (default: ${flakeAttr}, this host)
      --base DIR      build against a highwind checkout (--override-input highwind DIR)
      --timeout MIN   give up after this many minutes (default 20)
      --keep          keep the temporary directory (disk image, console log)

    Relaxed in the VM, because a VM cannot do them: the tailnet (the VM never joins as this machine),
    UEFI boot and the boot checks under it, the firmware boot order, and the hardware watchdog
    where QEMU has no watchdog card for the architecture (x86-64 gets an i6300esb).
    EOF
    }
    die() { echo "host-vm: $*" >&2; exit 3; }

    flake=${lib.escapeShellArg flakeDir}
    host=${lib.escapeShellArg flakeAttr}
    base="" keep=0 timeout=20
    while (( $# )); do
      case $1 in
        --flake) flake=''${2:?--flake needs a directory}; shift 2 ;;
        --host) host=''${2:?--host needs a name}; shift 2 ;;
        --base) base=''${2:?--base needs a directory}; shift 2 ;;
        --timeout) timeout=''${2:?--timeout needs minutes}; shift 2 ;;
        --keep) keep=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; die "unknown argument: $1" ;;
      esac
    done
    if [[ ! $timeout =~ ^[0-9]+$ ]] || (( timeout == 0 )); then die "--timeout wants whole minutes, not '$timeout'"; fi
    [[ -e $flake/flake.nix ]] || die "no flake.nix in $flake (use --flake DIR)"
    command -v nix >/dev/null 2>&1 || die "nix is not on PATH"
    [[ -w /dev/kvm ]] || echo "host-vm: /dev/kvm is not usable: the VM is emulated and slow" >&2

    tmp=$(mktemp -d "''${TMPDIR:-/tmp}/host-vm.XXXXXX")
    pid=""
    # shellcheck disable=SC2329 # run by the EXIT trap
    cleanup() {
      local rc=$?
      if [[ -n $pid ]] && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
      fi
      if (( keep )); then echo "host-vm: kept $tmp" >&2; else rm -rf "$tmp"; fi
      exit "$rc"
    }
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    nixf=(--extra-experimental-features "nix-command flakes")
    buildf=()
    [[ -z $base ]] || buildf=(--override-input highwind "$base")
    echo "host-vm: building $host from $flake''${base:+ with highwind from $base} as a VM" >&2
    drv=$(nix "''${nixf[@]}" eval --raw "''${buildf[@]}" "$flake#nixosConfigurations.\"$host\"" --apply "$(cat ${apply})") \
      || die "could not evaluate nixosConfigurations.\"$host\" in $flake"
    vm=$(nix "''${nixf[@]}" build --no-link --print-out-paths "$drv^out") || die "could not build $host's VM"
    runs=("$vm"/bin/run-*-vm)
    [[ -x ''${runs[0]} ]] || die "$vm has no bin/run-*-vm"

    mkdir -p "$tmp/shared"
    echo "host-vm: booting it (console: $tmp/console.log)" >&2
    (cd "$tmp" && USE_TMPDIR=1 TMPDIR="$tmp" SHARED_DIR="$tmp/shared" NIX_DISK_IMAGE="$tmp/disk.qcow2" \
      exec "''${runs[0]}" > "$tmp/console.log" 2>&1 < /dev/null) &
    pid=$!
    for (( i = 0; i < timeout * 60; i++ )); do
      [[ -e $tmp/shared/host-check.rc ]] && break
      kill -0 "$pid" 2>/dev/null || break
      sleep 1
    done
    if [[ ! -e $tmp/shared/host-check.rc ]]; then
      echo "host-vm: no host-check result after $timeout minutes, or the VM stopped; the console's end:" >&2
      tail -30 "$tmp/console.log" >&2 || true
      exit 2
    fi
    # It powers itself off after writing the result.
    for (( i = 0; i < 60; i++ )); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    rc=$(cat "$tmp/shared/host-check.rc")
    echo "── host-check in the VM of $host ──"
    cat "$tmp/shared/host-check.out"
    echo "── (relaxed in a VM: tailnet, UEFI boot and its checks, firmware order; watchdog only without an x86-64 i6300esb) ──"
    [[ $rc =~ ^[0-9]+$ ]] || { echo "host-vm: the VM wrote no exit code ('$rc')" >&2; exit 2; }
    exit "$rc"
  '';
  meta.description = "Build this host's own system as a VM, boot it headless and run host-check inside";
}
