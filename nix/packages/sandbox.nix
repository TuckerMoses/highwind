# The throwaway-HOME programs (docs/design/nix-dotfiles.md, section 6): `sandbox` runs a shell
# or one command in a fresh HOME filled from this build; `herdr-sandbox` also starts a herdr
# server inside it. Both refuse to run against the real home and clean up on exit.
#
# With --closure FLAKE --config USER@HOST (what `highwind-switch --sandbox` runs), the HOME is
# filled instead by activating that machine closure's own configuration into it: the closure's
# homeConfigurations."USER@HOST", built with only home.homeDirectory changed to the throwaway
# HOME, and with launchd agents (macOS), macOS defaults (written through cfprefsd to the real
# user's preferences, whatever HOME says) and systemd user services (Linux) left out, since those
# would reach the caller's real session. --herdr starts a herdr server there too.
{
  lib,
  writeShellApplication,
  coreutils,
  diffutils,
  gnused,
  cacert,
  zsh,
  tools,
  scripts,
  home-tree,
  oh-my-zsh-bundle,
  summarizer-plugin,
  herdr-plugins,
  withHerdr ? false,
}:
let
  name = if withHerdr then "herdr-sandbox" else "sandbox";
  certs = "${cacert}/etc/ssl/certs/ca-bundle.crt";
in
writeShellApplication {
  inherit name;
  # Only for this outer script; the sandboxed program gets the PATH set below. nix (closure
  # mode) comes from the caller's PATH, which is kept after these.
  runtimeInputs = [
    coreutils
    diffutils
    gnused
  ];
  text = ''
    # ── Arguments ────────────────────────────────────────────────────────────
    herdr_mode=${if withHerdr then "1" else "0"}
    keep=0 with_plugins=0 summarizer=0 attach=1
    closure="" config="" base=""
    usage() {
      if (( herdr_mode )); then
        echo "usage: herdr-sandbox [--keep] [--with-plugins] [--summarizer] [--no-attach] [--] [command...]"
      else
        echo "usage: sandbox [--keep] [--summarizer] [--herdr] [--] [command...]"
      fi
      echo "       sandbox --closure FLAKE --config USER@HOST [--base DIR] [--herdr [--no-attach]] [--keep] [--] [command...]"
    }
    while (( $# )); do
      case "$1" in
        --keep) keep=1 ;;
        --summarizer) summarizer=1 ;;
        --herdr) herdr_mode=1 ;;
        --with-plugins) (( herdr_mode )) || { usage >&2; exit 2; }; with_plugins=1 ;;
        --no-attach) attach=0 ;;
        --closure) closure=''${2:?--closure needs a flake directory}; shift ;;
        --config) config=''${2:?--config needs USER@HOST}; shift ;;
        --base) base=''${2:?--base needs a directory}; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; break ;;
        -*) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
        *) break ;;
      esac
      shift
    done
    if [[ -n "$closure" ]]; then
      [[ -n "$config" ]] || { echo "sandbox: --closure needs --config USER@HOST" >&2; exit 2; }
      (( ! with_plugins && ! summarizer )) || { echo "sandbox: --with-plugins and --summarizer are for the base's own home, not --closure" >&2; exit 2; }
      [[ -e "$closure/flake.nix" ]] || { echo "sandbox: no flake.nix in $closure" >&2; exit 2; }
      command -v nix >/dev/null 2>&1 || { echo "sandbox: --closure needs nix on PATH" >&2; exit 3; }
    elif [[ -n "$config$base" ]]; then
      echo "sandbox: --config and --base go with --closure" >&2; exit 2
    fi

    # ── Guards ───────────────────────────────────────────────────────────────
    canon() { (cd "$1" 2>/dev/null && pwd -P) || printf '%s\n' "$1"; }
    # The user database's home, not $HOME; the same call on Linux and macOS.
    passwd_home="$(${tools}/bin/python3 -I -c 'import os, pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')"
    [[ -n "$passwd_home" ]] || { echo "sandbox: could not read this user's home from the user database" >&2; exit 3; }
    caller_home="''${HOME:-}"

    # ── Cleanup ──────────────────────────────────────────────────────────────
    # Until the guards pass, only an empty directory is ever removed (rmdir).
    home="" home_ok=0 server_pid="" tmux_tmpdir=""
    # shellcheck disable=SC2329 # run by the EXIT trap
    cleanup() {
      local rc=$? sock pf pid
      if [[ -n "$server_pid" ]]; then
        inenv herdr server stop >/dev/null 2>&1 || true
        for _ in $(seq 1 50); do kill -0 "$server_pid" 2>/dev/null || break; sleep 0.1; done
        kill "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
      fi
      # atuin's daemon: with [daemon] autostart any prompt in the sandbox starts it (the shell
      # records each command through it), and it would outlive the throwaway HOME. Stopped by the
      # pidfile in the sandbox's own home, and only if that pid is an atuin process; atuin itself
      # is never run here (run from this cleanup, it wrote into the caller's real home: vm-home).
      if (( home_ok )); then
        for pf in "$home/.atuin/data/atuin-daemon.pid" "$home/.local/share/atuin/atuin-daemon.pid"; do
          [[ -s "$pf" ]] || continue
          pid="$(head -1 "$pf")"
          [[ "$pid" =~ ^[0-9]+$ ]] || continue
          # Its command line: /proc on Linux, the system's ps on macOS (no ps on a build's PATH).
          # Where ps is refused (a macOS build user), the pidfile in this throwaway home, which
          # only atuin writes, is taken at its word.
          if [[ -r "/proc/$pid/cmdline" ]]; then pf="$(tr '\0' ' ' < "/proc/$pid/cmdline")"
          elif ! pf="$(/bin/ps -o command= -p "$pid" 2>&1)"; then
            [[ "$pf" == *"not permitted"* ]] && pf=atuin || pf=""
          fi
          if [[ "$pf" == *atuin* ]]; then kill "$pid" 2>/dev/null || true; fi
        done
      fi
      if [[ -n "$tmux_tmpdir" ]]; then
        for sock in "$tmux_tmpdir/tmux-$(id -u)"/*; do
          if [[ -S "$sock" ]]; then inenv tmux -S "$sock" kill-server >/dev/null 2>&1 || true; fi
        done
      fi
      if [[ -z "$home" ]]; then :
      elif (( ! home_ok )); then rmdir "$home" 2>/dev/null || true
      elif (( keep )); then echo "sandbox: kept $home" >&2
      elif [[ "$home" == /tmp/dfs.* || "$home" == /private/tmp/dfs.* ]]; then
        # Go's module cache (herdr plugin builds) and copied store files are read-only.
        chmod -R u+w "$home" 2>/dev/null || true
        rm -rf "$home"
      fi
      exit "$rc"
    }
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    home="$(canon "$(mktemp -d /tmp/dfs.XXXXXX)")"
    # herdr's and tmux's sockets live under it; sun_path is 104 bytes on macOS.
    (( ''${#home} <= 40 )) || { echo "sandbox: HOME path too long for unix sockets: $home" >&2; exit 3; }
    for h in "$passwd_home" "$caller_home"; do
      [[ -z "$h" || "$home" != "$(canon "$h")" ]] || { echo "sandbox: refusing: new HOME $home is the real home" >&2; exit 3; }
    done
    tmux_tmpdir="$home/.tmp"
    [[ "$tmux_tmpdir" == "$home"/* ]] || { echo "sandbox: refusing: TMUX_TMPDIR is outside HOME" >&2; exit 3; }
    home_ok=1
    mkdir -p "$tmux_tmpdir" "$home/.run"
    chmod 700 "$tmux_tmpdir" "$home/.run"

    # ── The throwaway HOME ───────────────────────────────────────────────────
    if [[ -z "$closure" ]]; then
      # From this build: the base's own files, as the Home Manager module places them.
      cp -R ${home-tree}/. "$home/"
      chmod -R u+w "$home"
      mkdir -p "$home/.local/bin" "$home/.local/share/highwind"
      ln -s ${oh-my-zsh-bundle} "$home/.oh-my-zsh"
      for s in herdr-summarize herdr-recent herdr-login-warning herdr-plugins herdr-move; do
        ln -s "${scripts}/bin/$s" "$home/.local/bin/$s"
      done
      ln -s ${summarizer-plugin} "$home/.local/share/highwind/herdr-summarizer-plugin"
      # herdr's third-party plugins from this build, where the Home Manager module puts them.
      mkdir -p "$home/.local/share/highwind/herdr-plugins"
      for p in ${herdr-plugins}/*; do
        ln -s "$(readlink -f "$p")" "$home/.local/share/highwind/herdr-plugins/''${p##*/}"
      done
      run_path="${tools}/bin:${scripts}/bin"
      run_shell="${zsh}/bin/zsh"
    else
      # From the closure: its configuration, built for this HOME and activated into it.
      nixbin="$(dirname "$(command -v nix)")"
      nixf=(--extra-experimental-features "nix-command flakes")
      buildf=()
      [[ -z "$base" ]] || buildf=(--override-input highwind "$base")
      # Home Manager keeps its generations in $XDG_STATE_HOME/nix/profiles when that exists and
      # otherwise in /nix/var/nix/profiles/per-user/$USER, which is the real user's: make it.
      mkdir -p "$home/.local/state/nix/profiles"
      overlay="{ lib, ... }: {
        home.homeDirectory = lib.mkForce \"$home\";
        launchd.enable = lib.mkForce false;
        systemd.user.startServices = lib.mkForce false;
        targets.darwin.defaults = lib.mkForce { };
        targets.darwin.currentHostDefaults = lib.mkForce { };
      }"
      echo "sandbox: building $config from $closure''${base:+ with highwind from $base}, for $home" >&2
      drv="$(nix "''${nixf[@]}" eval --raw "''${buildf[@]}" "$closure#homeConfigurations.\"$config\"" \
        --apply "hc: (hc.extendModules { modules = [ ($overlay) ]; }).activationPackage.drvPath")" \
        || { echo "sandbox: could not evaluate homeConfigurations.\"$config\" in $closure" >&2; exit 1; }
      gen="$(nix "''${nixf[@]}" build --no-link --print-out-paths "$drv^out")" \
        || { echo "sandbox: could not build homeConfigurations.\"$config\"" >&2; exit 1; }
      [[ -x "$gen/activate" ]] || { echo "sandbox: $gen is not a Home Manager activation package" >&2; exit 1; }

      # What the real home's Nix state is now; the activation must leave it as it is.
      real_state() {
        local u; u="$(id -un)"
        for p in "$passwd_home/.nix-profile" "$passwd_home/.local/state/nix/profiles/home-manager" \
          "$passwd_home/.local/state/home-manager/gcroots/current-home" \
          "/nix/var/nix/profiles/per-user/$u/home-manager" "/nix/var/nix/profiles/per-user/$u/profile"; do
          printf '%s -> %s\n' "$p" "$(readlink "$p" 2>/dev/null || echo -)"
        done
      }
      before="$(real_state)"
      actenv=(
        HOME="$home" USER="$(id -un)" LOGNAME="$(id -un)"
        PATH="$nixbin:/usr/bin:/bin:/usr/sbin:/sbin"
        TMPDIR="$tmux_tmpdir" XDG_RUNTIME_DIR="$home/.run" TERM="''${TERM:-xterm-256color}"
        SSL_CERT_FILE="${certs}" NIX_SSL_CERT_FILE="${certs}"
      )
      (cd "$home" && env -i "''${actenv[@]}" "$gen/activate" --driver-version 1) \
        || { echo "sandbox: activating $config into $home failed" >&2; exit 1; }
      after="$(real_state)"
      [[ "$before" == "$after" ]] || {
        echo "sandbox: the activation changed the real home's Nix state:" >&2
        diff <(echo "$before") <(echo "$after") >&2 || true
        exit 3
      }
      echo "sandbox: activated $config into $home; the real home's profiles are as they were" >&2
      run_path="$home/.nix-profile/bin:$gen/home-path/bin:$nixbin"
      # NixOS: the system's own commands and setuid wrappers.
      for d in /run/wrappers/bin /run/current-system/sw/bin; do
        [[ ! -d "$d" ]] || run_path+=":$d"
      done
      run_path+=":/usr/bin:/bin:/usr/sbin:/sbin"
      run_shell="$gen/home-path/bin/zsh"
      [[ -x "$run_shell" ]] || run_shell="$gen/home-path/bin/bash"
      [[ -x "$run_shell" ]] || run_shell=/bin/sh
    fi

    # nixpkgs' zsh sources /etc/set-environment on NixOS, replacing PATH, unless
    # __NIXOS_SET_ENVIRONMENT_DONE is set.
    envv=(
      HOME="$home"
      USER="$(id -un)"
      LOGNAME="$(id -un)"
      PATH="$run_path"
      SHELL="$run_shell"
      TERM=xterm-256color
      LANG=C.UTF-8
      COLORTERM=truecolor
      HIGHWIND_SANDBOX=1
      SSL_CERT_FILE="${certs}"
      NIX_SSL_CERT_FILE="${certs}"
      TMUX_TMPDIR="$tmux_tmpdir"
      TMPDIR="$tmux_tmpdir"
      XDG_RUNTIME_DIR="$home/.run"
      __NIXOS_SET_ENVIRONMENT_DONE=1
    )
    (( summarizer )) && envv+=(HERDR_SUMMARIZER_DRY=1)
    inenv() { (cd "$home" && env -i "''${envv[@]}" "$@"); }

    # ── herdr ────────────────────────────────────────────────────────────────
    if (( herdr_mode )); then
      inenv sh -c 'command -v herdr' >/dev/null || { echo "sandbox: no herdr in this home" >&2; exit 1; }
      sock="$(inenv herdr status server 2>/dev/null | sed -n 's/^ *socket: //p' | head -1 | tr -s /)"
      [[ -n "$sock" && "$sock" == "$home"/* ]] || { echo "sandbox: refusing: herdr would use socket '$sock', not inside $home" >&2; exit 3; }
      (cd "$home" && exec env -i "''${envv[@]}" herdr server > "$home/.herdr-server.log" 2>&1 < /dev/null) &
      server_pid=$!
      for _ in $(seq 1 600); do inenv herdr workspace list >/dev/null 2>&1 && break; sleep 0.1; done
      inenv herdr workspace list >/dev/null 2>&1 \
        || { echo "sandbox: herdr server did not answer within 60s; log:" >&2; tail -20 "$home/.herdr-server.log" >&2; exit 1; }
      if [[ -n "$closure" ]]; then
        : # The activation linked the closure's plugins already, as on a real machine.
      elif (( with_plugins )); then
        # The plugins come from this build, linked as the module links them. --with-plugins
        # installs them with herdr's own installer instead (network, go and cargo), to test it.
        inenv highwind-herdr-plugins-sync || { echo "sandbox: plugin sync failed" >&2; exit 1; }
      else
        for p in "$home/.local/share/highwind/herdr-plugins"/*; do
          inenv herdr plugin link "$p" >/dev/null \
            || { echo "sandbox: linking the herdr plugin $p failed" >&2; exit 1; }
        done
      fi
      if (( summarizer )); then
        inenv herdr plugin link "$home/.local/share/highwind/herdr-summarizer-plugin" >/dev/null \
          || { echo "sandbox: linking the summarizer plugin failed" >&2; exit 1; }
      fi
    fi

    # ── Run ──────────────────────────────────────────────────────────────────
    rc=0
    if (( $# )); then
      inenv "$@" || rc=$?
    elif (( herdr_mode )); then
      (( attach )) && { inenv herdr || rc=$?; }
    else
      inenv "$run_shell" -i || rc=$?
    fi
    exit "$rc"
  '';
  meta = {
    description =
      if withHerdr then
        "A herdr server and client in a throwaway HOME filled from this build"
      else
        "A shell or command in a throwaway HOME filled from this build or from a machine closure";
    platforms = lib.platforms.unix;
    mainProgram = name;
  };
}
