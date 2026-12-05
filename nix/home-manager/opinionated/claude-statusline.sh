#!/usr/bin/env bash
# Claude Code status line, in the Starship prompt's style (Catppuccin Mocha): herdr agent name,
# folder, git branch and state, context use, model, vim mode.
#
# Placed at ~/.claude/statusline-command.sh by highwind's opinionated module
# (highwind.opinionated.claude.statusLine.enable). Claude Code runs it from the statusLine entry
# in ~/.claude/settings.json, which highwind does not manage (Claude Code writes to that file):
#   "statusLine": { "type": "command", "command": "bash \"$HOME/.claude/statusline-command.sh\"" }
# Input: JSON on stdin from Claude Code. Needs jq and git on PATH.

input=$(cat)

# ── Directory (truncated to 3 segments, repo-relative when possible) ──────────
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd')
project_dir=$(echo "$input" | jq -r '.workspace.project_dir // empty')

# Abbreviate $HOME to ~. The tilde comes from a variable: bash 5.2 and later tilde-expands a bare ~ in the
# replacement, which turns the abbreviation back into the full path; bash 3.2 (macOS) does not.
tilde='~'
cwd_display="${cwd/#$HOME/$tilde}"

# Truncate to last 3 path segments
IFS='/' read -ra parts <<< "$cwd_display"
count="${#parts[@]}"
if [ "$count" -gt 3 ]; then
  cwd_display="…/${parts[$((count-3))]:-}/${parts[$((count-2))]:-}/${parts[$((count-1))]:-}"
fi

# ── Git branch and status ─────────────────────────────────────────────────────
git_part=""
# Read-only git wrapper. --no-optional-locks is a global option (it must come
# before the subcommand). This runs automatically in whatever directory the
# session is in, cloned repos included, so repo-local config must not get to
# execute commands. The -c overrides disable fsmonitor, hooks and diff.external;
# diff calls add --no-ext-diff/--no-textconv; clean/smudge filters can't be
# disabled by flag, so the dirty check below is skipped when a repo defines any.
sgit() {
  # diff.ignoreSubmodules=all: the dirty check would otherwise descend into submodules, whose own
  # repo-local config (clean filters included) the filter check below never looked at.
  git --no-optional-locks -C "$cwd" \
    -c core.fsmonitor=false -c core.hooksPath=/dev/null \
    -c diff.external= -c diff.ignoreSubmodules=all "$@"
}
if sgit rev-parse --git-dir >/dev/null 2>&1; then
  branch=$(sgit symbolic-ref --short HEAD 2>/dev/null || sgit rev-parse --short HEAD 2>/dev/null)
  if [ -n "$branch" ]; then
    # Check for dirty state (modified/untracked)
    git_flags=""
    # Clean/smudge filters run when diff compares worktree files; their commands
    # come from repo-local config, so a repo defining any skips the dirty check.
    # Global/system filters (e.g. git-lfs from ~/.gitconfig) are trusted.
    # Any scope other than global/system (local, worktree, ...) is repo-controlled.
    if sgit config --show-scope --includes --get-regexp '^filter\.' 2>/dev/null \
        | grep -qvE '^(global|system)[[:space:]]'; then
      git_flags="~"
    elif ! sgit diff --quiet --no-ext-diff --no-textconv --ignore-submodules=all 2>/dev/null; then
      git_flags="!"
    fi
    if [ -n "$(sgit ls-files --others --exclude-standard 2>/dev/null)" ]; then
      git_flags="${git_flags}?"
    fi
    if ! sgit diff --cached --quiet --no-ext-diff --no-textconv --ignore-submodules=all 2>/dev/null; then
      git_flags="${git_flags}+"
    fi
    ahead=$(sgit rev-list --count @{u}..HEAD 2>/dev/null || echo "")
    behind=$(sgit rev-list --count HEAD..@{u} 2>/dev/null || echo "")
    [ "${ahead:-0}" -gt 0 ] 2>/dev/null && git_flags="${git_flags}⇡"
    [ "${behind:-0}" -gt 0 ] 2>/dev/null && git_flags="${git_flags}⇣"

    if [ -n "$git_flags" ]; then
      git_part=" $branch [$git_flags]"
    else
      git_part=" $branch"
    fi
  fi
fi

# ── Model ─────────────────────────────────────────────────────────────────────
model=$(echo "$input" | jq -r '.model.display_name // .model.id // empty')

# ── Context usage ─────────────────────────────────────────────────────────────
# Claude Code passes a .context_window object with the window size already
# resolved for the active model, so don't infer it from the model ID — that
# misses models whose window is 1M without a "[1m]" suffix (e.g. Fable 5) and
# reports >100%. Prefer the host's own used_percentage; fall back to computing
# it from the token totals if only those are present. Fresh sessions default to
# 0% so the segment is always visible.
pct=$(echo "$input" | jq -r '
  (.context_window // {}) as $c
  | if ($c.used_percentage // null) != null then
      $c.used_percentage
    elif (($c.context_window_size // 0) > 0) then
      (($c.total_input_tokens // 0) * 100 / $c.context_window_size)
    else
      0
    end
  | floor
' 2>/dev/null)
[ -n "$pct" ] || pct=0
ctx_part=" ctx:${pct}%"

# ── Session name ─────────────────────────────────────────────────────────────
# Inside herdr, show the herdr agent name: the one `herdr agent prompt <name>`
# accepts, so what you read here is what you can paste into another session.
# Matched by Claude session id, not $HERDR_PANE_ID, which goes stale when a
# pane moves. Without a herdr name, fall back to Claude Code's own title
# (/rename or auto-generated).
session_part=""
session_name=""
session_id=$(echo "$input" | jq -r '.session_id // empty')
herdr_bin="${HERDR_BIN_PATH:-$(command -v herdr 2>/dev/null)}"
if [ -n "${HERDR_ENV:-}" ] && [ -n "$session_id" ] && [ -x "$herdr_bin" ]; then
  session_name=$("$herdr_bin" agent list 2>/dev/null | jq -r --arg s "$session_id" \
    '.result.agents[]? | select(.agent_session.value == $s) | .name // empty' 2>/dev/null | head -1)
fi
if [ -z "$session_name" ]; then
  session_name=$(echo "$input" | jq -r '.session_name // empty')
fi
if [ -n "$session_name" ]; then
  session_part="${session_name} "
fi

# ── Vim mode ─────────────────────────────────────────────────────────────────
vim_part=""
vim_mode=$(echo "$input" | jq -r '.vim.mode // empty')
if [ -n "$vim_mode" ]; then
  vim_part=" [$vim_mode]"
fi

# ── Sanitize — strip control chars so a crafted dir/branch/session name can't
# inject terminal escape sequences ───────────────────────────────────────────
strip() { printf '%s' "$1" | tr -d '\000-\037\177'; }
session_part=$(strip "$session_part")
cwd_display=$(strip "$cwd_display")
git_part=$(strip "$git_part")
model=$(strip "$model")

# ── Assemble — Catppuccin Mocha colors (dimmed-friendly) ─────────────────────
# peach (session, 24-bit #fab387)=\e[38;2;250;179;135m
# blue=\e[34m  purple=\e[35m  yellow=\e[33m  red=\e[31m  reset=\e[0m
printf "\e[1;38;2;250;179;135m%s\e[0m\e[34m%s\e[0m\e[35m%s\e[0m\e[33m%s\e[0m\e[32m%s\e[0m\e[36m%s\e[0m" \
  "$session_part" \
  "$cwd_display" \
  "$git_part" \
  "$ctx_part" \
  "${model:+ $model}" \
  "$vim_part"
