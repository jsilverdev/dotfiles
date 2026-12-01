#!/usr/bin/env sh
set -eu

# Initialize only configs with no Git entries; preserve existing settings.
config="$HOME/.gitconfig.local"
[ -f "$config" ] || exit 0
existing="$(git config --no-includes --file "$config" --list)" || exit 0
[ -z "$existing" ] || exit 0

# SSH signing is opt-in if an agent is reachable with loaded identities.
if command -v ssh-add >/dev/null 2>&1 && ssh-add -l >/dev/null 2>&1; then
    git config --file "$config" gpg.format ssh
    git config --file "$config" commit.gpgsign true
    git config --file "$config" tag.gpgsign true
fi
