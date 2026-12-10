#!/usr/bin/env zsh

repo_root="${GITHUB_WORKSPACE:?GITHUB_WORKSPACE is required}"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-fzf-test.XXXXXXXX")" || exit 1
trap 'rm -rf -- "$test_dir"' EXIT

# Source the real configuration and override only the interactive fzf command.
# Source as in an interactive Zsh session; the startup configuration does
# not require nounset and third-party init scripts may expect unset variables.
source "$repo_root/home/dot_config/zsh/lib/utilities.zsh"
set -eu

export FZF_TEST_LOG="$test_dir/state-paths"
fzf() {
  [[ -f "$FZF_RG_QUERY_FILE" && -f "$FZF_FZF_QUERY_FILE" ]] || return 1
  [[ "$FZF_RG_QUERY_FILE" != "$FZF_FZF_QUERY_FILE" ]] || return 1
  print -r -- "$FZF_RG_QUERY_FILE" >> "$FZF_TEST_LOG"
  # Both bindings must refer to the exported, per-invocation paths.
  local args="$*"
  [[ "$args" == *'$FZF_RG_QUERY_FILE'* && "$args" == *'$FZF_FZF_QUERY_FILE'* ]] || return 1
}

# Concurrent searches must not share the same state files.
fzf_content_search first &
first_pid=$!
fzf_content_search second &
second_pid=$!
wait "$first_pid"
wait "$second_pid"

[[ "$(wc -l < "$FZF_TEST_LOG")" -eq 2 ]] || exit 1
[[ "$(sort -u "$FZF_TEST_LOG" | wc -l)" -eq 2 ]] || exit 1
while IFS= read -r state_path; do
  [[ ! -e "$state_path" ]] || exit 1
  [[ ! -d "${state_path:h}" ]] || exit 1
done < "$FZF_TEST_LOG"

print 'fzf state isolation and cleanup passed'
