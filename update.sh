#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"
command -v chezmoi >/dev/null 2>&1 || { printf 'chezmoi is required; run bootstrap.sh first.\n' >&2; exit 1; }
chezmoi update

# Resolve the *active* chezmoi checkout, not this script's directory.
# They can differ in CI and when update.sh is invoked from an older clone.
REPO_ROOT="$(chezmoi execute-template '{{ .chezmoi.workingTree }}' 2>/dev/null || true)"
if [[ ! -f "$REPO_ROOT/install.sh" ]]; then
    SOURCE_ROOT="$(chezmoi source-path 2>/dev/null || true)"
    if [[ -f "$SOURCE_ROOT/install.sh" ]]; then
        REPO_ROOT="$SOURCE_ROOT"
    else
        REPO_ROOT="$(dirname "$SOURCE_ROOT")"
    fi
fi
[[ -f "$REPO_ROOT/install.sh" ]] || { printf 'Unable to resolve the chezmoi working tree.\n' >&2; exit 1; }
exec "$REPO_ROOT/install.sh" --update "$@"
