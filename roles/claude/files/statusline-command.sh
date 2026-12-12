#!/bin/bash
# Claude Code status line
# Fields: context usage, model name, reasoning effort, git branch, current directory

input=$(cat)

# Colors: bold basic ANSI SGR codes (1;3X), matching the approach used by
# the "lukerandall" oh-my-zsh prompt theme. Terminal color schemes map bold
# basic ANSI colors to vivid/saturated tones on both light and dark
# backgrounds, which is why the zsh prompt stays legible everywhere while
# dim 256-color tones do not.
# Use $'...' (ANSI-C quoting) so these hold real ESC (0x1B) bytes from the
# start, not literal backslash-text. Segments built via plain string
# concatenation (the "|"/"-" separators below) need the real byte to be
# invisible for the right-alignment width math later; if it were plain
# text like '\033[2m', it would only become an escape once passed through
# printf's %b, by which point the visible-length calculation has already
# miscounted it as 7 literal characters.
DIM=$'\033[2m'
RESET=$'\033[0m'
CYAN=$'\033[1;36m'     # bold cyan   - model name
MAGENTA=$'\033[1;35m'  # bold magenta- reasoning effort
YELLOW=$'\033[1;33m'   # bold yellow - git branch (matches theme's git status color)
GREEN=$'\033[1;32m'    # bold green  - ctx usage (low) + rate-limit usage (matches theme's user@host color)
BLUE=$'\033[1;34m'     # bold blue   - current directory (matches theme's path color)
WHITE=$'\033[1;37m'    # bold white  - repo name shown for linked worktrees
YELLOW_WARN=$'\033[1;33m' # bold yellow - ctx usage (moderate), reuses same code as branch color
RED=$'\033[1;31m'      # bold red    - ctx usage (critical)

model=$(echo "$input" | jq -r '.model.display_name // "unknown"')
effort=$(echo "$input" | jq -r '.effort.level // empty')
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty')
used_pct=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
five_hour_pct=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
five_hour_resets=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
seven_day_pct=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')
seven_day_resets=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty')

# Format a number of seconds remaining with two units, e.g. "1d 4h",
# "3h 10m", or "0h 45m". Always shows two units so the width stays
# consistent and short remaining times aren't confused with "0".
format_remaining() {
  local secs="$1"
  [ -z "$secs" ] && return
  local now
  now=$(date +%s)
  local remaining=$((secs - now))
  [ "$remaining" -lt 0 ] && remaining=0
  local days=$((remaining / 86400))
  local hours=$(((remaining % 86400) / 3600))
  local mins=$(((remaining % 3600) / 60))
  if [ "$days" -gt 0 ]; then
    printf "%dd %dh" "$days" "$hours"
  else
    printf "%dh %dm" "$hours" "$mins"
  fi
}

# Render the context-window usage as a fixed-width colored progress bar,
# e.g. "[██████░░░░] 62%". Width is fixed so the status line doesn't jump
# around as usage changes. Color thresholds: green under 60% used, yellow
# from 60-79%, red at 80%+ (context getting tight/critical).
CTX_BAR_WIDTH=10
make_context_bar() {
  local pct="$1"
  [ -z "$pct" ] && return
  local filled
  filled=$(awk -v p="$pct" -v w="$CTX_BAR_WIDTH" 'BEGIN{v=int((p/100*w)+0.5); if (v<0) v=0; if (v>w) v=w; print v}')
  local empty=$((CTX_BAR_WIDTH - filled))
  local color="$GREEN"
  if awk -v p="$pct" 'BEGIN{exit !(p>=80)}'; then
    color="$RED"
  elif awk -v p="$pct" 'BEGIN{exit !(p>=60)}'; then
    color="$YELLOW_WARN"
  fi
  local bar="" i
  for ((i = 0; i < filled; i++)); do bar="${bar}█"; done
  for ((i = 0; i < empty; i++)); do bar="${bar}░"; done
  printf "%s[%s] %.0f%%%s" "$color" "$bar" "$pct" "$RESET"
}
context_str="$(make_context_bar "$used_pct")"

dir_name="$(basename "${cwd:-$(pwd)}")"

branch=$(git --no-optional-locks -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null)

# A linked worktree has its own .git *file* pointing at a gitdir under the
# main repo's .git/worktrees/<name>, so its "git-dir" differs from the
# "git-common-dir" (which always points at the shared repo data). The main
# checkout has git-dir == git-common-dir. Resolve both to absolute paths
# before comparing, since rev-parse can return either form depending on
# git version/config.
resolve_git_path() {
  local rel="$1"
  case "$rel" in
    /*) (cd "$rel" 2>/dev/null && pwd -P) ;;
    *) (cd "$cwd/$rel" 2>/dev/null && pwd -P) ;;
  esac
}

repo_name=""
git_dir_rel=$(git --no-optional-locks -C "$cwd" rev-parse --git-dir 2>/dev/null)
if [ -n "$git_dir_rel" ]; then
  common_dir_rel=$(git --no-optional-locks -C "$cwd" rev-parse --git-common-dir 2>/dev/null)
  git_dir_abs="$(resolve_git_path "$git_dir_rel")"
  common_dir_abs="$(resolve_git_path "$common_dir_rel")"
  if [ -n "$git_dir_abs" ] && [ "$git_dir_abs" != "$common_dir_abs" ]; then
    # It's a linked worktree - derive "owner/repo" from the origin remote,
    # stripping scheme/user@host and a trailing .git, regardless of
    # whether the remote is SSH (git@host:owner/repo.git),
    # ssh://host/owner/repo.git, or https://host/owner/repo.git.
    remote_url=$(git --no-optional-locks -C "$cwd" remote get-url origin 2>/dev/null)
    if [ -n "$remote_url" ]; then
      repo_name=$(printf '%s' "$remote_url" | sed -E 's#^(https?://|git@|ssh://git@)?[^/:]+[:/]##; s#\.git/?$##')
    fi
  fi
fi

top_line="$(printf "${BLUE}\xf0\x9f\x93\x81 %s${RESET}" "$dir_name")"
[ -n "$branch" ] && top_line="$top_line $(printf "${MAGENTA}\xf0\x9f\x8c\xbf %s${RESET}" "$branch")"
[ -n "$repo_name" ] && top_line="$top_line $(printf "${WHITE}\xf0\x9f\x8c\xb3 %s${RESET}" "$repo_name")"

parts=()
parts+=("$(printf "${CYAN}%s${RESET}" "$model")")
[ -n "$effort" ] && parts+=("$(printf "${YELLOW}%s${RESET}" "$effort")")
[ -n "$context_str" ] && parts+=("${context_str}")

bottom_line=""
for p in "${parts[@]}"; do
  if [ -z "$bottom_line" ]; then
    bottom_line="$p"
  else
    bottom_line="$bottom_line ${DIM}|${RESET} $p"
  fi
done

# Color a rate-limit usage percentage the same way as the context bar:
# green under 50% used, yellow from 50-89%, red at 90%+ (approaching/over
# the subscription limit).
usage_color() {
  local pct="$1"
  local color="$GREEN"
  if awk -v p="$pct" 'BEGIN{exit !(p>=90)}'; then
    color="$RED"
  elif awk -v p="$pct" 'BEGIN{exit !(p>=50)}'; then
    color="$YELLOW_WARN"
  fi
  printf '%s' "$color"
}

usage_line=""
if [ -n "$five_hour_pct" ]; then
  five_hour_rem="$(format_remaining "$five_hour_resets")"
  five_hour_str="$(printf "%.0f%% used %s" "$five_hour_pct" "$five_hour_rem")"
  usage_line="$(printf "%s%s${RESET}" "$(usage_color "$five_hour_pct")" "$five_hour_str")"
fi
if [ -n "$seven_day_pct" ]; then
  seven_day_rem="$(format_remaining "$seven_day_resets")"
  seven_day_str="$(printf "%.0f%% used %s" "$seven_day_pct" "$seven_day_rem")"
  seven_day_line="$(printf "%s%s${RESET}" "$(usage_color "$seven_day_pct")" "$seven_day_str")"
  if [ -n "$usage_line" ]; then
    usage_line="$usage_line ${DIM}-${RESET} $seven_day_line"
  else
    usage_line="$seven_day_line"
  fi
fi

# Strip ANSI SGR escape sequences to compute the *visible* length of a
# string (escape codes have zero on-screen width but non-zero byte length,
# so they must be removed before measuring for alignment purposes).
strip_ansi() {
  printf '%s' "$1" | sed -E $'s/\x1b\\[[0-9;]*m//g'
}

visible_len() {
  strip_ansi "$1" | wc -m | tr -d ' '
}

if [ -n "$usage_line" ]; then
  # Safety margin subtracted from the detected terminal width before
  # computing right-alignment padding. Claude Code's own status-line
  # rendering area appears to be a few columns narrower than what
  # `tput cols`/$COLUMNS reports, so without this margin the
  # right-aligned usage cluster gets pushed past the real edge and
  # clipped with an ellipsis by Claude Code itself. Tune this value if
  # truncation still occurs (increase) or if there's excess unused
  # space on the right (decrease).
  RIGHT_MARGIN=4

  term_width=$(tput cols 2>/dev/null)
  [ -z "$term_width" ] && term_width="${COLUMNS:-80}"
  term_width=$((term_width - RIGHT_MARGIN))

  left_len=$(visible_len "$bottom_line")
  right_len=$(visible_len "$usage_line")
  min_gap=2

  # If the two clusters can't both fit on one line with at least
  # min_gap columns between them, Claude Code's own renderer clips the
  # combined line with a mid-line ellipsis instead of showing a short
  # usage_line. Rather than risk that, drop the usage cluster to its
  # own left-aligned line - never truncated, just an extra row.
  if [ "$term_width" -gt 0 ] && [ $((left_len + min_gap + right_len)) -le "$term_width" ]; then
    padding=$((term_width - left_len - right_len))
    [ "$padding" -lt "$min_gap" ] && padding="$min_gap"
    pad_str=$(printf '%*s' "$padding" '')
    second_line="${bottom_line}${pad_str}${usage_line}"
  else
    second_line="$bottom_line"$'\n'"$usage_line"
  fi
else
  second_line="$bottom_line"
fi

printf "%b\n%b\n" "$top_line" "$second_line"
