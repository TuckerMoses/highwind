# Changelog

All notable changes to highwind.

## [Unreleased]

Work not yet in a pull request lives in the repository's issues.

### Added (herdr-summarize: every Claude agent gets a herdr name)
- `herdr-summarize` names each Claude agent with `herdr agent rename`: a name it did not set is kept; an unnamed agent gets its directory's name, then once the identity's short name; a name herdr cleared is set again while the session is the same. The label leads with the name, so the sidebar name is one `herdr agent prompt` accepts. `HERDR_SUMMARIZER_NO_NAMES` turns it off (`docs/herdr.html`, "Agent names")

### Fixed (herdr-recent: rows with no summary)
- `prefix+a` rows for agents without a transcript summary (Pi, Codex) show the agent's name or kind and its live state (`blocked` as `you`; `unseen` means a turn ended, not that the task is finished) instead of a blank label and `idle`. Check `scripts`

### Changed (tuicr 0.31.0)
- tuicr moves from 0.30.0 to 0.31.0 in `bootstrap.sh` (release binaries, sha256), the Nix package and the `tuicr-skills` input tag; the floor in `tool-versions` follows

### Added (herdr: Codex and pi integrations)
- `bootstrap.sh` installs herdr's Codex and pi integrations beside the Claude one, each only where that agent is set up (`~/.codex`; `~/.pi/agent`, which herdr's pi install requires). Codex's also turns on `[features] hooks` in `~/.codex/config.toml`. They report agent state and session refs to herdr for those panes
- `validate.sh` checks each one that is set up (installed, current); the suite stands in for all three agents so both are installed and checked

### Added (herdr: moving panes between tabs and workspaces)
- `herdr-move` and three popups on `herdr pane move`, which keeps the pane's process and scrollback: `prefix+!` makes the focused pane its own tab, asking its name (tmux break-pane); `prefix+m` sends it to a new tab, a new workspace or another tab picked from a list (move-pane); `prefix+M` pulls a pane picked from any other tab in beside the focused one (join-pane). In the lists `enter` puts the pane to the right, `ctrl+d` below
- `prefix+<` / `prefix+>` move the focused tab one place (herdr's `move_tab_previous` / `move_tab_next`; they wrap at the ends)
- Check `scripts` drives each mode against a fake herdr; `validate.sh` checks the three bindings and a `break` against a fake herdr

### Fixed (Linux bootstrap: the lazyjj download was gone)
- cargo-quickinstall removed its lazyjj releases, so `bootstrap.sh` stopped at a 404 on every Linux run (since 2026-12-12) and the `suite` jobs failed on every pull request. x86-64 Linux now takes lazyjj 0.5.0 from the project's own release (`Cretezy/lazyjj`, static musl, pinned by sha256)
- arm64 Linux has no prebuilt lazyjj anywhere: `bootstrap.sh` skips it with a one-line notice and `validate.sh` reports it as info, not a failure. Nix machines are unaffected (nixpkgs builds lazyjj on both)
- `prefix+alt+j` runs lazyjj when it is on PATH and otherwise says it is not installed and waits for Enter, instead of a shell error. Checked by `validate.sh` and the flake check `configs` (with and without a lazyjj on PATH)

### Added (opinionated set: a Claude Code status line)
- `highwind.opinionated.claude.statusLine.enable` (on with the set) places `~/.claude/statusline-command.sh`: herdr agent name, folder, git state, context use and model. Only the script: the `statusLine` entry belongs to `~/.claude/settings.json`, which Claude Code rewrites; `docs/machine-closures.md` gives the line to add
- The script never descends into submodules (`diff.ignoreSubmodules=all`), so a submodule's repo-local clean filter is not run
- Check `opinionated`: places it, switches it off, runs it on a sample input in a git repo and with a submodule whose clean filter leaves a marker

### Added (safe-switch keeps changes that cannot lock anyone out)
- Each NixOS system writes `/etc/safe-rebuild/access`, the store paths and values a new SSH login from another machine goes through (sshd, firewall, NetworkManager, networkd and Tailscale units; `sshd_config`, authorized keys, sshd's PAM stack, `nsswitch.conf`; systemd and Tailscale; the lifeline user's account; `net.*` sysctls)
- `safe-switch` compares that file between the running system and the new one. Unchanged: after a self-test (the ways in running, `sshd -t`, a key exchange on every SSH port, Tailscale connected) it keeps the change itself, with no new login. Changed: it names the lines that moved and waits for `safe-confirm` as before. `safe-switch --manual` always waits; option `safeRebuild.autoConfirm` (on) turns it off for a host. `trial-boot` is unchanged
- Check `safe-rebuild-access` (4 harmless changes must leave the file alone, 12 risky ones must move it) and VM test `vm-safe-switch` (kept by itself, `--manual`, a change to sshd waiting and naming what moved)

### Fixed (herdr-summarizer: session names that stopped at the first task)
- A session's name is also reconsidered after every three of the owner's messages (or half as many as the last check counted, when that is more), not only at conversation-token checkpoints: a session where the owner writes little and the agent works through tools kept the name from its first three messages (2.3k tokens) with the next check due at 10k
- The naming call is shown the places the session's tools worked in (repos, else folders, from file paths and `cd` targets, most used first), and may name an umbrella over several related tasks (rule 2(c)) instead of the first task or the latest
- Names are worked out by Sonnet (`IDENTITY_MODEL`); on such a session Haiku kept the first task's name or took the latest's in most trials, Sonnet named the umbrella in every one
- A name cut to fit no longer ends in a stray `&` or `+`
- Check `scripts`: when a name is due, and how places are counted and collapsed

### Added (herdr-summarizer as an option)
- Home Manager option `highwind.herdrSummarizer.enable` (off by default; it calls a model through `claude -p`): each switch `herdr plugin link`s the summarizer plugin the module already places, like the pinned plugins, so a closure that turns it on gets pane descriptions, the sidebar's `$summary`/`$heat`/`$stale` and the `prefix+a` descriptions on every machine instead of only where `install.sh` was run. Turning it off does not unlink it
- Check `home-closure`: the summarizer is linked only with the option on, with or without `highwind.herdrPlugins.enable`

### Added (unfree packages, allowed by name)
- Home Manager option `highwind.unfreeLists`: plain-text files in the machine closure (`packages/unfree.txt`), one package name per line; nixpkgs builds the unfree packages they name and still refuses every other one (it is the configuration's `nixpkgs.config.allowUnfreePredicate`)
- `highwind-pkg add --unfree <attr>`: allows each unfree package by name in `packages/unfree.txt` and adds it, both lists put back if the switch fails; without `--unfree`, `add` and `try` refuse a package nixpkgs would refuse, naming the command to run instead of failing in the switch. `remove` leaves the allowance and says so
- Checks: `home-closure` (a listed name builds, an unlisted one stays refused) and `scripts` (the `--unfree` paths of `highwind-pkg`)

### Changed (how changes arrive)
- A pull request is the proposal (merged accepts, closed rejects). `docs/proposals/` is retired: of its 13 files, 5 become pull requests (from issues #9 to #13), 5 are inbox issues #14 to #18, and 3 were overtaken (`mise-version-manager`, `jujutsu-adoption`, `quick-config-fixes`); all stay in git history
- Issues are a bounded inbox: three labels only (`needs-decision`, `waiting-upstream`, `needs-real-machine`), at most six open, each saying in its first lines what closes it; the scout drains them weekly (an answer becomes a pull request, real-machine work becomes a draft pull request) and closes one with no owner comment for six weeks
- `/build-proposals` shrinks to what still needs a real machine: one pull request or `needs-real-machine` issue at a time, tried with `highwind-switch --sandbox`, `highwind-pkg try` and `host-vm` before anything goes live
- `docs/plans/` is frozen as the record of what was built until 2026-11-29; pull request descriptions are the record from now on

### Added (opinionated tool configuration)
- `eza` and `bat` join the opinionated set's `general` group; `ll`, `la` and `lt` use eza where it is installed (check `cli-tools`)
- fzf: `fd` as the finder, `bat` and `eza` previews, Catppuccin Mocha colours on its own widgets (check `fzf-config`)
- Starship: a named Catppuccin Mocha palette used by every style, with the OS and container modules in front (check `starship-config`)
- Opinionated set: git configuration (delta as the pager, histogram diffs, `lg`, `recent` and `undo` aliases); identity stays in `~/.gitconfig` (check `git-config`)
- atuin searches through its daemon (`daemon-fuzzy`), which atuin starts itself; the sandbox stops that daemon on the way out (checks `atuin-daemon`, `closure-testing`)

### Fixed (sandbox and switch)
- `highwind-switch --dry-run` counts a folder link as changed when its target moves, instead of comparing it with `cmp`
- `highwind-switch --sandbox` runs the sandbox from the closure's highwind (`nix run`), and a flake that exports a sandbox (highwind itself) runs its own
- Issue marks (`In progress: <branch>`) are honoured only while fresh: two weeks, or an open pull request referencing the issue

### Added (testing any closure can use)
- `highwind-switch --sandbox [--herdr [--no-attach]] [--keep] [--base DIR] [-- COMMAND]`: the closure's own user configuration, built with only `home.homeDirectory` changed to a throwaway home under `/tmp`, activated there (launchd agents, macOS defaults and systemd user services left out), its shell or COMMAND run there; refuses the real home, checks the real home's Nix profiles did not move, removes the home on exit. It is the sandbox program's new closure mode (`sandbox --closure FLAKE --config USER@HOST`), which also gains `--herdr`
- `highwind-pkg try <attr>... [-- COMMAND]`: a `nix shell` with packages from the closure's pinned set, checked as for `add`; nothing installed
- `host-vm` on every NixOS host: builds the host's own system as a VM, boots it headless, runs `host-check` inside, reports and cleans up; no root, nothing activated. Relaxed in the VM only: the tailnet, UEFI boot (new option `hostCheck.requireUefiBoot`) and firmware order, and the watchdog where QEMU has no card (x86-64 gets an i6300esb)
- Check `closure-testing` for all three (fake nix, fake activation, fake VM); the macOS CI job runs `highwind-switch --sandbox --herdr` on its own configuration and checks the real home did not move

### Added (opinionated tool set)
- `homeManagerModules.opinionated` gains a tool set: lists in `nix/home-manager/opinionated/` (`general`, on by default, and `hardware`, off), seeded from the owner's machine lists, each with `highwind.opinionated.packages.<group>.enable`; `highwind.opinionated.packages.exclude` drops single tools (a name in no enabled group is an error); `highwind.opinionated.skills.enable` (on) lets a machine take the tools without the skills; read-only `highwind.opinionated.packages.provided`
- The set's packages are low priority, so a shared file (GCC's licence man pages, on Linux with `hardware`) no longer breaks the build; a closure list naming a tool of the set gets a warning
- `highwind-pkg`: `add` refuses a tool the set installs or excludes; `remove` of a tool only the set installs prints the exclude line
- `nix/lib/package-lists.nix` takes `{ pkgs; files; exclude; unstable; }` and also returns the attributes it read; `unstable.` lines fall back to highwind's own nixpkgs-unstable where `pkgs` has none, so a list (the set's or a closure's) also reads on routes other than `lib.mkHome`, such as the NixOS option `highwind.users`
- Check `opinionated`: a user with the whole set on is built on every system, its switches, exclusion and typo guard, tools without skills, the doubled-line warning, and no program of the set shadowed by a different one of the base; `scripts` covers the new `highwind-pkg` answers

### Fixed
- `herdr-summarize` looks tools up on `$PATH` first and its fixed list (`/opt/homebrew/bin` and the rest, the fallback for launchd's bare `PATH`) after it: before, a Homebrew herdr outranked the one first on `PATH`. The packaged `herdr-summarize`, `herdr-recent` and `herdr-login-warning` append the build's own herdr to `PATH`, so a bare `PATH` finds that one before the fixed list. This made the `scripts` check fail on a Mac with Homebrew's herdr installed (Nix builds there are not sandboxed); its `herdr-recent` test now fails with "not isolated" if the herdr that ran was not its fake, and a new test covers the lookup order

### Removed
- `result-1`, a Nix build-result link committed by accident; `.gitignore` covers `result-*`

### Added (weekly bump)
- `.github/workflows/flake-bump.yml`: weekly and on dispatch, `nix flake update` with no model involved; when the lock moved it runs every job of `nix.yml` on it in the same run, diffs the closures of `desktop-x86_64` and `test@vm` before and after, and keeps one rolling pull request from `bot/flake-update` (opened, or updated in place; marked `(CHECKS FAILING)` with the failed jobs named when a check fails)
- `nix.yml` can be called as a reusable workflow (`workflow_call`, inputs `ref` and `lock-artifact`)
- Fixture host `desktop-x86_64`: the x86-64 guest with the desktop on, so the diff shows the browsers
- Check `flake-bump`: every workflow passes actionlint and shellcheck, the bump calls `nix.yml` on its lock and opens the pull request even when a check failed, the desktop fixture has both browsers, and the description script lists moved inputs, the reboot decision, version-only diff lines and failed jobs, cut to fit
- `CLAUDE.md`: the rule against `nix flake update` names this workflow as its one exception

### Added (skills)
- Home Manager option `highwind.skills.<name> = { source; enable; }`: links skill folders and plugin folders into `~/.claude/skills`, refuses a source with neither `SKILL.md` nor `.claude-plugin/plugin.json`; the base links the `herdr` and `tuicr` skills (new inputs `herdr-skills` and `tuicr-skills`, at the tags of the shipped releases) and its own `add-machine-closure` and `install-nixos`, each with its own switch
- `homeManagerModules.opinionated`: a separate opt-in module (`highwind.opinionated.enable`) that also links `claude-materia`, `vault`, `skill-creator`, `frontend-design` and `mattpocock-skills`, from new `flake = false` inputs a closure can follow with `inputs.highwind.inputs.<name>.follows`
- Check `skills`: every enabled entry links as a skill or plugin folder, a disabled one does not, a broken source is refused, and the opinionated module imported but off changes nothing

### Added (packages)
- Home Manager option `highwind.packageLists`: plain-text package lists kept in the machine closure (`packages/<name>.txt`), one nixpkgs attribute per line; a missing attribute fails the evaluation with the file and line, one not built for the system is skipped with a warning
- `highwind-pkg add|remove|list|search` (package, app, and installed by the module): edits a list after checking the attribute in the closure's pinned nixpkgs, runs `highwind-switch`, puts the list back if the switch fails, and prints the commit line to run
- `highwind.direnv.enable` (direnv with nix-direnv; `.zshrc` runs the hook when direnv is installed) and `highwind.nixFlakes.enable` (`nix-command` and `flakes` in `~/.config/nix/nix.conf`), both on by default
- `vim` and `v` aliases moved to `~/.config/highwind/aliases.sh` (in the `zsh` package), sourced by `.zshrc` and, with one line in `~/.bashrc`, by bash
- Checks: `scripts` tests `highwind-pkg` with a fake `nix` and `highwind-switch`; `home-closure` builds a user with a package list and checks the error for a missing attribute; `zsh-interactive` checks the `v` alias

### Changed (base and machine closures)
- highwind is now only a **base**: the package set, the Home Manager module, the NixOS modules, the checks and the test fixtures. A real machine is a machine closure, a separate (usually private) flake that takes highwind as an input and calls the new `lib.mkHost` and `lib.mkHome` (`docs/machine-closures.md`). The real host, its two users and their disk layout leave this repo; `nixosModules.default` and `nixosModules.disk-efi-btrfs` (the layout without a device, `nixos/disko/efi-btrfs.nix`) are exported for them. The remaining configurations are fixtures: `test@vm`, `runner@mac-ci`, `vm-x86_64`, `vm-aarch64`
- The base checkout is `~/highwind` (it kept its pre-rename directory name until now) in comments, docs, `bootstrap.sh` and `herdr-plugins`
- New Home Manager option `highwind.flake`: the machine's flake checkout, written to `~/.config/highwind/flake`. `highwind-switch` builds from `--flake DIR`, else `$HIGHWIND_FLAKE`, else that file, else `~/highwind`; the new `--base DIR` passes `--override-input highwind DIR`, to try an unpublished base change against the machine's flake
- `herdr-plugins update` moves a Nix-built plugin's pin in the highwind checkout (`--repo DIR`, else `$HIGHWIND_CHECKOUT`, else `~/highwind`), no longer in `$HIGHWIND_FLAKE`, which now names the machine's flake; its follow-up command is `highwind-switch --base <checkout>`
- Tailscale is off unless a host turns it on (`lifeline.tailscale.enable`, `lifeline.tailscale.ssh`), and `lifeline.flakeDir` has no default: each host sets it. The VM fixtures use the account `admin` and a test key; `nixos/install.sh` takes the machine's flake directory and the host
- New flake checks `home-closure` (a user made with `lib.mkHome` and `highwind.flake` gets the file `highwind-switch` reads) and `machine-closure` (a host made with `lib.mkHost` from the exported modules evaluates); `scripts` now also tests `highwind-switch`'s flake order and `--base`
- CI evaluates and builds only the fixtures; the macOS job builds the Darwin checks and activates `runner@mac-ci`

### Removed (base and machine closures)
- The `personal` profile (`highwind.profiles.personal.enable`) and its files: the herdr-plus project templates, worktree layouts and the validate-highwind quick action now come from the machine closure, with `home.file`. `link-modes` keeps the guard: it fails on any config that names a non-hidden directory under the home or holds a herdr-plus project or worktree entry
- The `claude-jobs` alias from `.zshrc`: it matched one owner's launchd label prefix, so it belongs in that machine's `~/.zshrc.local`
- Executed proposals `mac-on-nix` and the Linux host's user switch (their record is `docs/design/nix-dotfiles.md`), and the host's agent-access and disk-encryption proposals, which moved to the machine closure's repo

### Added
- The dotfiles build as a Nix package set, a second route beside Stow (`flake.nix`, `nix/`; design in `docs/design/nix-dotfiles.md`). No machine's live environment uses it yet, and the Mac and `bootstrap.sh` are unchanged. Packages: `home-tree` (the Stow packages' files laid out like `$HOME`), `scripts` (the four herdr scripts with store interpreters), `summarizer-plugin`, `oh-my-zsh-bundle` (Oh My Zsh with the four custom plugins), `tmux-plugins` (TPM and three plugins), `tools` (every program the configs call, plus basic utilities). herdr and jujutsu come from nixpkgs-unstable, tuicr from the release binary `bootstrap.sh` pins. All of them build on an x86-64 NixOS host. The arm64 Linux and macOS outputs are only evaluated so far, and nothing has been tried on macOS
- A Home Manager module (`homeManagerModules.default`) that links the configs one file at a time, from the build (`store` mode) or into a checkout (`checkout` mode, live edits as with Stow), and `nixos/modules/dotfiles-user.nix`, whose `dotfiles.users` option turns it on per user. No host names a user, and the real host's built system is unchanged
- `nix run .#sandbox` and `nix run .#herdr-sandbox`: a shell, a command or a herdr server in a throwaway `HOME` under `/tmp`, started with `env -i` and only the build's tools on `PATH`. `herdr-sandbox --with-plugins` installs the pinned herdr plugins there, and `--summarizer` links the summarizer plugin, run dry. On an x86-64 NixOS host this gave a clean interactive zsh, and plugin installs and nvim's `Lazy restore` worked inside it
- Flake checks: build-sandbox checks (`configs`, `zsh-interactive`, `scripts`, `herdr-headless`, `tool-versions`, `lifeline-guard`, `link-modes`) and NixOS VM tests (`vm-home`, `vm-lifeline`); see `test/README.md`
- `.github/workflows/nix.yml`: on pull requests it evaluates every output and NixOS host, builds the build-sandbox checks on x86-64 and arm64 runners, and the VM tests on x86-64. It has not yet run on GitHub
- `herdr-plugins sync`, which installs every pinned plugin at its pin and refuses outside a sandbox; `herdr-plugins` reads `bootstrap.sh` from `DOTFILES_DIR` when that is set
- `validate.sh`: files placed from the Nix store pass when their bytes equal the checkout's; no owner home directory path under `nix/` or `nixos/`; every Python call uses `-I` with one fallback; `herdr-plugins` honours `DOTFILES_DIR` and `sync` refuses outside a sandbox; `herdr-summarize` finds commands on `PATH`
- Three proposals for what comes next: switching the Linux host's user to the module, switching the Mac, and building the herdr plugins with Nix
- Standalone Home Manager configurations, `homeConfigurations."<user>@<host>"` (the Linux host's user: store mode, personal profile, zsh in herdr and Ghostty with bash as the login shell; `test@vm`), and `dotfiles-switch`, which builds the caller's configuration and activates it as that user, without root or `safe-switch` (`--dry-run` lists what would change and what is in the way, `--rollback` goes back one generation). herdr reloads its config by itself when its server is running; nvim and Ghostty need a restart
- The module's `dotfiles.profiles.personal.enable` (files that name the owner's directories: herdr-plus projects and worktree layouts, the validate-dotfiles action) and `dotfiles.interactiveShell`. The `vm-switch` test switches a bash-login user to one generation and then another with herdr running, reboots, and rolls back

- herdr's three pinned plugins (vim-herdr-navigation, herdr-plus, herdr-fingers) as Nix builds, at the pins in `bootstrap.sh`, with their hashes in `nix/packages/herdr-plugins/hashes.nix`. On the Nix route the Home Manager module places them and `herdr plugin link`s each (`dotfiles.herdrPlugins.enable`), so a Nix-managed home has no imperative plugin install; `herdr-sandbox` links them by default. `nix run .#herdr-plugin-hashes` prints new hashes after a pin moves. `herdr-plugins status` and `check` see a linked build's commit (`.dotfiles-pin`), and `validate.sh` checks that they do. The Mac and `bootstrap.sh` are unchanged
- The Mac's user environment as a standalone Home Manager configuration, `homeConfigurations."<user>@mac"` (aarch64-darwin, store mode, personal profile, herdr plugins from the build), and `docs/mac-cutover.md`, the owner's runbook for switching the Mac from Stow to it and back. Nothing on the Mac has changed yet. On macOS the user's tools leave out the compilers, git, python3 and the GNU base commands, so Xcode's, rustup's, the venv's and the BSD ones stay first; tuicr stays from Homebrew (nixpkgs has 0.29.0); the font goes to `~/Library/Fonts` and fontconfig is off. `dotfiles-switch` calls any Mac `mac`
- `checks.aarch64-darwin` (every build-sandbox check except `lifeline-guard`, which is NixOS-only) and a `darwin` job in `nix.yml` on GitHub's macOS runner: it builds the Mac's configuration and the Darwin checks, then activates `runner@mac-ci` for the runner's own user (dry run, switch, a clean interactive login zsh, `herdr config check`, the plugins listed, a rollback). It has not run yet

### Changed
- The build-sandbox checks run in the plain Nix build sandbox, without `bwrap`: the `scripts` package rewrites `/usr/bin/env python3` in script bodies, and CI no longer lifts Ubuntu's user-namespace restriction
- `herdr-summarize` also searches `PATH` for herdr, claude and jj, after its fixed directories
- `herdr-plugins update` on a Nix-built plugin reviews it and moves its pin in the checkout's `bootstrap.sh` (`--repo DIR`, else `$DOTFILES_FLAKE` or the checkout, then named dotfiles, when the packaged copy is read-only) without reinstalling, then prints `nix run .#herdr-plugin-hashes ...` and `dotfiles-switch`; it used to skip it. Every pin move also names the `hashes.nix` refresh. The worktree and not-a-checkout refusals and the Stow route are unchanged
- `validate.sh`'s home-path check under `nix/` and `nixos/` allows a macOS home built from the user name and still fails on a literal `/Users/<name>` or the owner's Linux home
- `validate.sh`, `herdr-plugins` and `test/suite.sh` use `python3` from `PATH` where `/usr/bin/python3` does not exist, and every Python call runs with `-I`
- The project is renamed **highwind** (2026-11-28); behaviour is unchanged. `dotfiles-switch` and `dotfiles-herdr-plugins-sync` become `highwind-switch` and `highwind-herdr-plugins-sync` (flake apps, packages and `nix/packages/highwind-switch.{sh,nix}`); `pkgs.dotfiles` becomes `pkgs.highwind` and the derivations `dotfiles-*` become `highwind-*`; the Home Manager options `dotfiles.*` become `highwind.*` and the NixOS option `dotfiles.users` becomes `highwind.users` (`nixos/modules/highwind-user.nix`); the per-user data directory `~/.local/share/dotfiles/` becomes `~/.local/share/highwind/`; the environment variables `DOTFILES_DIR`, `DOTFILES_FLAKE` and `DOTFILES_SANDBOX` become `HIGHWIND_DIR`, `HIGHWIND_FLAKE` and `HIGHWIND_SANDBOX` (no fallback to the old names); a plugin build's pin file `.dotfiles-pin` becomes `.highwind-pin`; activation messages start `highwind:`; the herdr-plus project, worktree layout and quick action are `highwind.toml` and `validate-highwind.toml`, shown as "highwind" and "Validate highwind". The checkout keeps its old directory name for now (Claude Code keys project memory on that path), and so do the Stow-route internals (`DOTFILES_DIR` inside `bootstrap.sh` and `validate.sh`, the `DOTFILES_TEST_*` tunables). `vm-switch` now also switches from an environment laid out under the old names to the new one

### Removed
- The tmux configuration: herdr is the multiplexer. The `tmux` Stow package (`.tmux.conf`), TPM and its three plugins, `bootstrap.sh`'s TPM sync and tmux reload, `validate.sh`'s tmux config checks (config loads, copy-mode `y`, other files on tmux's search path, servers older than the config), and on the Nix route the `tmux-plugins` and `tpm` packages, the `~/.tmux/plugins` links and the tmux assertions of the `configs` check. The tmux binary stays installed by both routes: the test suite and the `zsh-interactive` check use a throwaway tmux server as their pty, and it runs with no config

## [2026-11-18]

### Added
- Linux is a tested target on x86-64 and arm64 (Ubuntu 26.04; `dnf` distros stay best-effort and untested). `bootstrap.sh` now installs everything the Mac gets: zsh, a clipboard tool, `jj` and `lazyjj` (pinned release binaries checked by sha256), herdr, zsh-vi-mode, the JetBrains Mono Nerd Font, with every installer non-interactive and user-level binaries in `~/.local/bin`
- `test/suite.sh <local|vm-native|vm-emulated|here>`: one suite for an isolated throwaway `$HOME` on this machine, a fresh QEMU guest of the host's architecture, and an emulated guest of the other one. It runs `bootstrap.sh` three times (the third must install nothing), a headless herdr server, nvim plugins, a summarizer hook run, an interactive zsh, then `validate.sh` to exit 0. See `test/README.md`
- `/build-proposals` runs that suite in all three environments before it touches the live machine, and stops if an environment cannot be started
- `validate.sh`: an interactive zsh starts with nothing on stderr and with zsh-vi-mode loaded; the Nerd Font is installed; tmux's copy-mode `y` pipes to a command that exists; on Linux, a running Ghostty older than its config
- A GitHub Actions job runs the suite on hosted x86-64 and arm64 Linux runners for pull requests that touch bootstrap, validate, the packages or `test/`
- Every third-party herdr plugin is pinned in `bootstrap.sh`: vim-herdr-navigation at `7873100` and herdr-plus at `f38df35` join the new fingers pin. herdr-plus installs only when Go is present, because without Go its build step downloads the latest release binary rather than building the pin. `herdr-plugins` (stowed to `~/.local/bin`) handles updates:
  - `status` shows each plugin's pinned, installed and upstream commits
  - `review <plugin>` shows what changed and leaves the judgement to the user: the new commits, diffs of the manifest, of the scripts its build runs and of any changed build-tool file (`build.rs`, `Cargo.toml`, `Makefile`, `go.mod`, ...), the release tag when the build downloads a release, lock-file package changes and every other changed file by name; it exits 1 for a target that is not upstream's own commit and 2 when that cannot be checked (built show-only; an earlier install-script scanner was dropped before merge, see `docs/plans/herdr-plugin-pins.md`)
  - `update` is the user's: it needs a terminal and reads its confirmations from it. It steps through each plugin that is behind; on yes it reinstalls that plugin without `--yes`, then moves its pin. A plugin installed off its pin is reinstalled at the pin first. `update <plugin> <sha>` moves one plugin to that commit (a tagged release, on upstream's default branch or a tag's commit; a fork-only commit is refused) instead of upstream HEAD, and `update` refuses to run from a linked worktree
  - `update` moves the pin only after the new commit installs, and puts the old pin back if it does not
- `validate.sh`: installed plugins match their pins (through `herdr-plugins check`), `herdr-plugins` on PATH is this checkout's, and the copied herdr-plus config rules are checked against the commit they were read at

### Fixed
- `zsh/.zshrc` no longer needs Homebrew: zsh-vi-mode comes from brew when brew has it, else from the Oh My Zsh custom plugin; the `launchctl` alias is macOS-only; `~/.local/bin` is put on `PATH` when missing
- tmux copy mode on Linux picks, at each copy, `wl-copy` in a Wayland session, `xclip`, if installed, in an X11 one, else tmux's own buffer, where it used to assume `xclip`
- bootstrap on a machine with no `~/.zshrc`: the Oh My Zsh installer wrote a template there, which made stow abort
- bootstrap reinstalled the herdr plugins on some re-runs: `herdr plugin list | grep -q` failed under `pipefail` when grep exited first
- bootstrap's Linux downloads give up on a dead connection (under 1 KB/s for a minute) and retry; plain `curl` waited on one forever, which hung an emulated test guest for six hours
- bootstrap skips herdr's Claude integration with a hint when `~/.claude` does not exist, and `validate.sh` reports that case as not checked, where both used to fail

## [2026-11-17]

### Added
- herdr-plus is wired up. Its config is stowed from the herdr package into `~/.config/herdr/plugins/config/cloudmanic.herdr-plus/`: four project templates (dotfiles, claude-materia, Vault, aios), worktree auto-layouts for the two git repos, and three quick actions (validate dotfiles, reload herdr, summarizer pass). `prefix+t` opens projects and `prefix+space` opens quick actions, both as popups
- tuicr (diff review for git and jj, including jj repos with no `.git`): `prefix+alt+r` opens `tuicr -w` in a popup on the focused pane's uncommitted diff (jj: `@`). The agent reads the comments with `tuicr review comments`, through tuicr's agent skill, which the user installs once with `npx skills add agavra/tuicr` (bootstrap does not). macOS gets it from brew; Linux gets the pinned v0.30.0 static release binary, checked by sha256
- herdr-reviewr was built (pinned at `bb71050`), tried live and replaced by tuicr before merge: it needs git, so it cannot review the jj-only repos, and native jj support was declined upstream (persiyanov/herdr-reviewr#106). Its record is `docs/plans/herdr-reviewr.md`
- herdr-fingers (trial), pinned at `2d9fc99`: `prefix+f` puts hints over paths, URLs, SHAs and numbers in the focused pane, and typing a hint copies the match through OSC 52. Bootstrap builds it only when cargo is present. To remove the trial, remove the targets listed in `docs/plans/herdr-fingers-trial.md`
- `$jj_status` in the spaces sidebar row: a space whose first pane is in a jj repo shows its bookmark (else the parent's bookmark, else the short change id), with `*` when `@` has changes. herdr-summarize reads it without snapshotting (`jj --ignore-working-copy`) during the passes it already runs. It is empty in other repos. `herdr-summarize jj-status DIR` prints it
- `validate.sh`:
  - every `plugin_action` key binding must name an action herdr lists, for all plugins
  - herdr-plus templates and quick actions load
  - tuicr runs, and reads a throwaway git repo and a throwaway jj repo with no `.git` (under a throwaway `HOME`, so its session store is untouched); its agent skill is installed (a warning when not)
  - every popup and pane key binding runs a command that is on `PATH`
  - fingers' binary runs
  - `$jj_status` is computed correctly on a throwaway repo and shown on open jj spaces

## [2026-11-14]

### Fixed
- herdr-summarizer: a session's name no longer follows its latest turns. Asking a top-level session to start another agent used to rename that session, its tab and its space after the side task. Each session now has a fixed identity (short name, topic, purpose) worked out from its whole history and from names it already has; the label is that short name plus what the session is doing now, and a space is summarized from its sessions' identities
- Identity is reconsidered at 1k, 10k, 30k and 100k tokens of conversation and then every 100k, only when the owner has said something since the last check; each rename is logged with its reason
- A session that started or instructed three or more agents is named as their orchestrator, counted from its commands; pane IDs such as `w3:p1` are no longer mistaken for agent names
- No two open sessions share a short name or topic: clashes are resolved in code
- Model output is filtered before it is shown or fed back: printable characters only, length caps, no colon inside a name or state, and quoted when reused in a prompt

### Changed
- On upgrade, each session is named once and its label rewritten once (about two small model calls per open session, at most three sessions named per pass). Tabs the summarizer named earlier may be renamed once, since topics from before this change are not kept

## [2026-11-12]

### Changed
- atuin: `auto_sync = false` is set explicitly and `sync_address` points at the reserved `https://sync-disabled.invalid`, so nothing syncs in the background (atuin 18.24 rejects an empty address); `validate.sh` checks both
- The `/claude` PR review workflow runs only for comments by the repo owner, and the README clones over HTTPS from the new repo name

## [2026-11-11]

### Added
- herdr-summarizer names tabs: a tab still on herdr's default name (a number) is named after the session in it, two or three words for its subject. Tabs you named are never touched; rename one to a number to hand it back. The topic changes only with the session's subject, not its status

## [2026-11-10]

### Changed
- Work now flows proposal → plan → change. `docs/proposals/` is the queue: every file there on `master` is approved, and merging a proposal is the approval. `docs/plans/` becomes the record of what was built
- `/execute-plans` is renamed `/build-proposals`, after what it does (takes a proposal, writes its plan, builds it): it reads only `docs/proposals/` on `master`, writes each plan at execution time against the repo as it is then, and its PR deletes the executed proposals and adds their plans. It no longer reads open plan PRs or takes idea names
- The two pending plans (Jujutsu adoption, herdr-summarizer for other harnesses) moved to `docs/proposals/`, each with a "Needs decision" section
- "dotfiles scout" routine: besides keeping `ideas.md`, it submits its best ideas as proposal PRs, at most three open at a time

## [2026-11-09]

### Added
- `/execute-plans` project skill (`.claude/skills/execute-plans/`): reviews the pending plans and open plan PRs, implements independent units in parallel worktrees with Opus agents, requires a new `validate.sh` check from each, merges into one integration branch, validates it live, runs `claude-materia:adversarial-review`, and opens a single PR
- `/execute-plans` also writes plans, for ideas the user names (from the scout's `ideas.md`, the Planned list, or their own words); `--plan-only` stops at a plans-only PR
- Cloud routines restructured: "dotfiles scout" (monthly, discovery only, keeps `ideas.md` on `claude/research`) replaces the researcher and planner; "dotfiles tidy" (weekly, opens a PR) replaces the daily manager; plan execution moved out of the cloud to `/execute-plans`
- `docs/herdr.html`: guide to the whole herdr setup (sidebar, picker, statuses and herdr's dots, how event-driven updates work, key bindings, plugins, install, troubleshooting, limits), replacing the outdated annotated page from the first version

### Changed
- `bootstrap.sh` ends by running `validate.sh -q`; failures are reported but never fail the bootstrap
- herdr sidebar: a session that needs you *and* has a turn you haven't seen (herdr's `done`) gets an orange label instead of a second dot under herdr's state icon; it returns to normal when you focus the pane
- Picker: the summarizer's `done` status is shown as `finished`, since herdr uses `done` for an unseen turn; the `?` guide explains each herdr state dot and the orange label

### Added
- `validate.sh`: read-only check that every stowed file links back to this checkout, bootstrap's tools are installed, configs parse (tmux via a throwaway server, ghostty, starship, atuin, nvim, zsh), herdr plugins and the Claude integration are healthy, and the herdr-summarizer has no failed hook runs; lists come from `bootstrap.sh`
- `validate.sh` checks what programs actually load: shadow config files on tmux's built-in search path and Ghostty's Application Support config, redirecting environment variables, config-like files in nvim's `site` dir, zsh startup files outside the repo, and tmux servers, nvim instances, Ghostty and herdr still running a config from before the last change

## [2026-11-08]

### Added
- herdr-summarize v2: summaries change only after a turn ends with new conversation, and only when the model judges the change material; statuses (needs-you, working, idle, done) plus stale (untouched a week longer than the newest session) with a one-time Opus review of each stale session; links resolve through remembered and transcript-harvested agent names, so moved or renamed agents stay nested
- herdr pane descriptions: `herdr-summarize` writes a label, heat (time since the transcript changed), whose move it is, and a full description for each Claude pane and space, from transcripts on disk via Haiku; nothing is sent to running agents
- `prefix+a` recent-sessions popup (`herdr-recent`, fzf): decisions first, then hottest, with the description previewed; sessions an orchestrator drives by name are nested under it
- `herdr-summarizer/`: opt-in herdr plugin driven by herdr events (turn ended, agent detected, pane moved or focused) instead of a timer; the hook hands off to a detached worker so herdr never waits on a model; `install.sh` links it, removes the launchd job used by the first version, and is never run by `bootstrap.sh`
- `prefix+a` picker: `?` shows a guide to the statuses, columns and update rules

### Changed
- herdr sidebar: width 26 → 34; agent rows show heat and whose-move with the label below (agent-kind row dropped); space rows add a summary row
- ghostty: `macos-non-native-fullscreen = visible-menu`, so the menu-bar reveal no longer swallows clicks on the herdr tab row

## [2026-06-24]

### Fixed
- Removed stale `claude-config` references from `.gitignore` and `bootstrap.sh` (leftover from the package removal)

## [2026-06-23]

### Fixed
- Corrected README description of game-sounds plugin — bootstrap configures the custom sound pack but doesn't install the plugin itself

## [2026-06-20]

### Changed
- Removed `claude-config` stow package from dotfiles — Claude Code config migrated to a standalone private repo (`~/claude-config`). Bootstrap no longer stows claude-config.

## [2026-05-17]

### Changed
- Updated CLAUDE.md and README.md structure descriptions to include `plans/` in the `claude-config` stow package listing

## [2026-04-14]

### Fixed
- Removed stale `.claude/` directory references from CLAUDE.md and README.md structure trees (replaced by `claude-config` stow package in PR #18)

## [2026-04-12]

### Added
- adversarial-review skill for multi-reviewer plan verification with iterative refinement loops
- Structured discussion mode and stuck protocol in global interaction contract
- DOM pattern documentation for telescopius-research skill

### Fixed
- Triage agent: prospective precondition evaluation when gate is blocked

## [2026-04-09]

### Added
- `claude-config` stow package: migrated `~/.claude` authored config (agents, skills, kinds, settings) into version-controlled dotfiles ([PR #18](https://github.com/TuckerMoses/dotfile-setup/pull/18), [plan](docs/plans/claude-context-management.md))
  - Global CLAUDE.md with interaction contract and layered system philosophy
  - 7 custom agents (architect, debugger, expert, house-cleaner, house-wrecker, researcher, teacher)
  - 20+ skills (consult, disco, kind-bootstrapper, level-up, project-manager, skill-creator, and more)
  - Kind system (`kinds/index.md`, `workspace.md`, `project.md`) for organizing work artifacts
  - Global settings.json with permission and tool policies
- Global BACKLOG.md and CHANGELOG.md at `~/.claude` for cross-session tracking
- Backlog and Changelog as container-scoped kinds in the kind system
- Adversarial verify loop in workspace-manager and project-manager facelift subcommands

### Changed
- Bootstrap stows `claude-config` with `--no-folding` to create file-level symlinks inside `~/.claude/` (preserves Claude Code's skill discovery and sandbox)
- Removed old `.claude/agents/` and `.claude/skills/` files (replaced by `claude-config` package)
- CLAUDE.md: light Claude config changes (skill/agent/settings edits) can bypass the worktree workflow and commit directly to `master`

## [2026-04-08]

### Added
- Expanded Top Gun sound pack with ~50 new clips across all event types ([PR #17](https://github.com/TuckerMoses/dotfile-setup/pull/17))

### Changed
- Reorganized notification-sounds into franchise subdirectories (`batman/`, `mario/`, `metal-gear-solid/`, `top-gun/`, etc.) — previously flat `<event>/` structure ([PR #17](https://github.com/TuckerMoses/dotfile-setup/pull/17))
- Bootstrap builds custom sound pack from selected themes via `--sounds=` flag, with `--all` as default and `--list-sounds` to enumerate available themes ([PR #17](https://github.com/TuckerMoses/dotfile-setup/pull/17))
- Re-enabled all event sounds (session-start, task-acknowledge, error) — reverting the limit from PR #16 ([PR #17](https://github.com/TuckerMoses/dotfile-setup/pull/17))

### Fixed
- Use hardlinks instead of symlinks for custom sound pack (BSD `find -type f` skips symlinks) ([PR #17](https://github.com/TuckerMoses/dotfile-setup/pull/17))

## [2026-04-06]

### Changed
- Limit game-sounds plugin to `task-complete` and `permission` events only; disabled `session-start`, `task-acknowledge`, and `error` so notifications only fire when Claude is waiting for user input ([PR #16](https://github.com/TuckerMoses/dotfile-setup/pull/16))

### Fixed
- Claude Code plugin marketplace and config path issues in `bootstrap.sh`: use `Citedy/claude-plugins` marketplace, correct `game-sounds@citedy` install syntax, write notifications config to the plugin's actual cache path, and bump `find` maxdepth to match versioned cache directories ([PR #15](https://github.com/TuckerMoses/dotfile-setup/pull/15))

## [2026-04-02]

### Added
- Claude Code notification system with custom game sound pack ([PR #11](https://github.com/TuckerMoses/dotfile-setup/pull/11), [plan](docs/plans/tmux-agent-notifications.md))
  - Desktop banners via claude-notifications-go plugin (click-to-focus tmux pane switching)
  - Game sound effects via game-sounds plugin with curated `notification-sounds/` pack
  - Bootstrap installs both plugins and configures custom sound pack

## [2026-04-01]

### Added
- Atuin shell history stow package with bootstrap support ([PR #10](https://github.com/TuckerMoses/dotfile-setup/pull/10))
- fzf-tab plugin and tuned autosuggestions strategy ([PR #9](https://github.com/TuckerMoses/dotfile-setup/pull/9))

### Changed
- Removed vim keybinding support from atuin config (reverted after testing)

## [2026-03-31]

### Added
- Neovim stow package with Claude Code sync plugins (auto-reload, diffview.nvim, claudecode.nvim) ([PR #8](https://github.com/TuckerMoses/dotfile-setup/pull/8), [plan](docs/plans/neovim-claude-sync.md))
- tmux session persistence with resurrect + continuum ([PR #6](https://github.com/TuckerMoses/dotfile-setup/pull/6), [plan](docs/plans/tmux-session-persistence.md))
- `.worktrees/` added to `.gitignore`
- Worktree testing guidance for stow-based repos in CLAUDE.md

## [2026-03-30]

### Added
- Claude context management plan
- Jujutsu adoption plan for lock-free agent workflows
- Claude Code Action workflow for PR reviews (`.github/workflows/claude-pr-review.yml`)
- Git worktree session workflow guidelines in CLAUDE.md

### Changed
- Refined Claude Code Action workflow configuration (permissions, triggers)

## [2026-03-29]

### Added
- tmux session persistence plan

### Fixed
- Suppress zoxide false positive in non-interactive shells

## [2026-03-27]

### Added
- Implementation plans for agent notifications and neovim sync
- Custom Claude Code agents (plan-executor, terminal-brainstorm)
- zsh-vi-mode plugin

### Changed
- Moved zoxide init to end of .zshrc (fixes config warning)
- Merged system-agnostic dotfiles PR (portable paths, platform guards)
- Moved machine-specific config to `~/.zshrc.local`

## [2026-03-26]

### Added
- Initial dotfiles repo with GNU Stow
- Ghostty config: Catppuccin Mocha theme, JetBrains Mono Nerd Font
- tmux config: Catppuccin status bar, vim-tmux-navigator, vi copy mode
- zsh config: Starship prompt, fzf, zoxide, autosuggestions, syntax-highlighting
- Bootstrap script for one-command setup on new machines
- CLAUDE.md project instructions and refine-terminal skill

### Changed
- Enhanced refine-terminal skill with suggest/research modes and agentic workflow focus

### Fixed
- Ghostty theme name (spaces not dashes)
- Removed invalid `repaint-after-input` from Ghostty config
- Cleaned up `.zshenv` self-replicating Android SDK exports (392KB → 2 lines)
