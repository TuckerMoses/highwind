# highwind

A base for machines: a terminal development setup (zsh, herdr, Neovim, Ghostty, Starship, Atuin) as a Nix
package set, a Home Manager module that places it for a user, and NixOS modules for a host. It defines no real
machine: a machine is its own flake, usually private, that takes this one as an input
(`docs/machine-closures.md`):

```nix
# flake.nix of a machine's own repo, for example ~/machinery
{
  inputs.highwind.url = "github:TuckerMoses/highwind";
  outputs = { highwind, ... }: {
    nixosConfigurations.myhost = highwind.lib.mkHost "myhost" "x86_64-linux" ./hosts/myhost;
    homeConfigurations."alice@myhost" = highwind.lib.mkHome "alice" "x86_64-linux" (
      { config, ... }: { highwind.flake = "${config.home.homeDirectory}/machinery"; }
    );
  };
}
```

`highwind-switch` then builds and activates `alice@myhost` from that flake, as the user and without root.

## Setup with Stow (retired)

The older route links the same files with [GNU Stow](https://www.gnu.org/software/stow/). It is due to be
removed:

```bash
git clone https://github.com/TuckerMoses/highwind.git ~/highwind
cd ~/highwind
./bootstrap.sh
./validate.sh    # checks everything is linked, installed and loading cleanly
```

Works on macOS and on Linux (x86-64 and arm64; tested on Ubuntu 26.04, `dnf` distros are best-effort).
On Linux, bootstrap installs system packages with `sudo apt-get` and everything else into `~/.local/bin`,
and prints the `chsh` command for making zsh your login shell without running it.

## Structure

Each config directory is a Stow package that mirrors `$HOME`; the Nix route places the same files:

```
highwind/
├── .github/workflows/                — CI (Claude Code Action for PR reviews, Linux test on x86-64 and arm64, Nix checks)
├── flake.nix, flake.lock, nix/       — the Nix package set, Home Manager module and checks (not stowed; see Nix below)
├── nixos/                            — NixOS modules and the QEMU fixture hosts (not stowed; see nixos/README.md)
├── atuin/.config/atuin/config.toml   → ~/.config/atuin/config.toml
├── ghostty/.config/ghostty/config    → ~/.config/ghostty/config
├── herdr/.config/herdr/config.toml   → ~/.config/herdr/config.toml (plus herdr-summarize, herdr-recent, herdr-plugins, herdr-login-warning, herdr-move → ~/.local/bin)
│   └── .config/herdr/plugins/config/ → herdr-plus settings and quick actions (project templates come from the machine's flake)
├── herdr-summarizer/                 — opt-in herdr plugin (not stowed; herdr-summarizer/install.sh)
├── nvim/.config/nvim/                → ~/.config/nvim/
├── starship/.config/starship.toml    → ~/.config/starship.toml
├── zsh/.zshrc                        → ~/.zshrc
├── bootstrap.sh                      — one-command setup
├── validate.sh                       — read-only check that everything here is live and working
├── test/                             — one test suite for three environments: isolated local, Linux VM, emulated Linux VM (see test/README.md)
├── docs/herdr.html                   — guide to the herdr setup: sidebar, picker, summarizer, keys (open in a browser)
├── docs/design/, docs/machine-closures.md, docs/mac-cutover.md, docs/research/ — Nix design, machine closures, Mac cutover runbook, research notes
├── docs/plans/                       — record of what was built until 2026-11-29 (frozen)
├── .claude/skills/build-proposals/   — /build-proposals: what still needs a real machine
├── CHANGELOG.md                      — project changelog
├── CLAUDE.md                         — AI assistant instructions
└── README.md
```

## What's included

| Package | Purpose |
|---------|---------|
| **atuin** | Shell history with fuzzy search and per-directory filtering |
| **ghostty** | Ghostty terminal emulator (Catppuccin Mocha theme, JetBrains Mono NF) |
| **herdr** | Herdr terminal workspace manager (tmux-style keys, sounds, pane descriptions, `prefix+a` recent-sessions picker, pane moves between tabs and workspaces `prefix+!`/`m`/`M`, tab reordering `prefix+<`/`>`, `$jj_status` for jj repos, tuicr diff review popup `prefix+alt+r` for git and jj repos; plugins herdr-plus `prefix+t`/`prefix+space`, herdr-fingers trial `prefix+f`); stowed with `--no-folding` |
| **nvim** | Neovim with Claude Code sync plugins (auto-reload, diffview.nvim, claudecode.nvim) |
| **starship** | Cross-shell prompt (minimal single-line, language detection) |
| **zsh** | Zsh shell via Oh My Zsh (fzf-tab, autosuggestions, syntax-highlighting) |

Claude Code notifications and sounds are handled by Herdr (toasts, `prefix+o` jump-to-agent, and its built-in sounds via `[ui.sound]`). The opt-in `herdr-summarizer/` plugin is not stowed; on a Nix home `highwind.herdrSummarizer.enable = true;` links it at each switch, elsewhere `herdr-summarizer/install.sh` does.

## Nix

The configs build as a Nix package set (`flake.nix`, `nix/`). Nix builds each package from pinned sources
into a read-only store, and Home Manager (a Nix tool that places files and packages in a user's home) links
the configs and installs the tools. The design is `docs/design/nix-dotfiles.md`.

On a machine with Nix (Linux or macOS), from a checkout:

```bash
nix build .#tools                 # every program the configs call, as one environment
nix flake check                   # build-sandbox checks and NixOS VM tests (see test/README.md)
nix run .#sandbox                 # an interactive zsh in a throwaway HOME filled from this build
nix run .#sandbox -- <command>    # run one command there and exit with its status
nix run .#herdr-sandbox           # a herdr server and client in a throwaway HOME (see docs/herdr.html)
```

The Home Manager module (`homeManagerModules.default`) links configs either from the build (`store`
mode: an edit needs a rebuild) or into a checkout (`checkout` mode: edits are live, as with Stow).
`highwind.flake` names the machine's flake for `highwind-switch`, and `highwind-switch --base ~/highwind`
builds that flake against a local checkout of this repo, to try a change before it is published.
`highwind.packageLists` adds the packages a machine's flake lists in `packages/<name>.txt`, and
`highwind-pkg add <attr>` edits such a list and switches, in place of `brew install`
(`docs/machine-closures.md`, "Packages"). NixOS hosts
can also turn the module on per user with `highwind.users` (see `nixos/README.md`).

## Adding a new config

```bash
mkdir -p ~/highwind/tool/.config/tool
mv ~/.config/tool/config ~/highwind/tool/.config/tool/config
cd ~/highwind && stow tool
```
