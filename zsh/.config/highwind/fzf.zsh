# ── fzf: finder, previews, colours ───────────────────────────────────────────
# Sourced by .zshrc. Each tool is used only where it is installed (fd, bat and eza come with
# highwind's opinionated set, group general). The colours (Catppuccin Mocha) go on fzf's own
# widgets, Ctrl-T and Alt-C, and not in FZF_DEFAULT_OPTS, so pickers with colours of their own
# (herdr-recent) keep them.
_hw_fzf_theme='--color=bg+:#313244,bg:#1e1e2e,spinner:#f5e0dc,hl:#f38ba8,fg:#cdd6f4,header:#f38ba8,info:#cba6f7,pointer:#f5e0dc,marker:#b4befe,fg+:#cdd6f4,prompt:#cba6f7,hl+:#f38ba8,selected-bg:#45475a,border:#313244'
export FZF_CTRL_T_OPTS="$_hw_fzf_theme" FZF_ALT_C_OPTS="$_hw_fzf_theme"
if (( $+commands[fd] )); then
  export FZF_DEFAULT_COMMAND='fd --type f --hidden --follow --exclude .git'
  export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
  export FZF_ALT_C_COMMAND='fd --type d --hidden --follow --exclude .git'
fi
if (( $+commands[bat] )); then
  FZF_CTRL_T_OPTS+=" --preview 'bat --color=always --style=numbers --line-range=:300 {}'"
fi
if (( $+commands[eza] )); then
  FZF_ALT_C_OPTS+=" --preview 'eza --tree --level=2 --color=always {}'"
fi
unset _hw_fzf_theme
