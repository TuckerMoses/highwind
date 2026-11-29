# ── Aliases shared by zsh and bash ───────────────────────────────────────────
# POSIX sh syntax, sourced by .zshrc; a bash user sources it from ~/.bashrc
# (docs/machine-closures.md, "Shells").
alias vim='nvim'
alias v='vim .'

# eza for listings, where it is installed (highwind's opinionated set, group general). ls itself
# is left alone: eza's flags differ from ls's (ls -lt is not eza -lt), and agents type commands
# into interactive shells too.
if command -v eza >/dev/null 2>&1; then
  alias ll='eza -l --git --group-directories-first'
  alias la='eza -la --git --group-directories-first'
  alias lt='eza --tree --level=2'
fi
