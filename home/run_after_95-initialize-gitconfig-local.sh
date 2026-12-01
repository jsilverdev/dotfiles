#!/usr/bin/env sh
set -eu

# Configure SSH signing without removing existing Git settings.
config="$HOME/.gitconfig.local"
[ -f "$config" ] || exit 0
git config --no-includes --file "$config" --list >/dev/null 2>&1 || exit 0

# SSH signing is opt-in if an agent is reachable with loaded identities.
if command -v ssh-add >/dev/null 2>&1 && ssh-add -l >/dev/null 2>&1; then
    git config --file "$config" --replace-all gpg.format ssh
    git config --file "$config" --replace-all commit.gpgsign true
    git config --file "$config" --replace-all tag.gpgsign true
fi
