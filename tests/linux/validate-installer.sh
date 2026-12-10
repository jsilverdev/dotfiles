#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
# install.sh only invokes main when executed, not when sourced.
source "$repo_root/install.sh"

fail() { printf 'ASSERTION FAILED: %s\n' "$1" >&2; exit 1; }
assert_calls() {
    local expected=$1
    [[ "${calls[*]}" == "$expected" ]] || fail "expected [$expected], got [${calls[*]}]"
}

calls=()
check_package_or_run() { calls+=("check:$1:$2"); }
install_with_pacman() { calls+=("pacman:$1"); }

DISTRO=debian
NON_INTERACTIVE=false
install_optional_packages <<< '3,1-2,2,99'
assert_calls 'check:mise:install_mise_en_place check:docker:install_docker check:dagger:install_dagger'

calls=()
install_optional_packages <<< '3-1,99'
assert_calls ''

calls=()
install_optional_packages <<< ''
assert_calls ''

# EOF (for example, closed stdin) also means the optional menu was skipped.
calls=()
install_optional_packages </dev/null
assert_calls ''

calls=()
install_optional_packages <<< '0,4,unknown,2-1'
assert_calls ''

# An unknown optional package or distro must not evaluate arbitrary commands.
if install_optional_package unexpected-package 2>/dev/null; then
    fail 'unknown optional package was accepted'
fi

calls=()
NON_INTERACTIVE=true
install_optional_packages
assert_calls ''
NON_INTERACTIVE=false

DISTRO=arch
calls=()
install_optional_packages <<< '3,1'
assert_calls 'pacman:mise pacman:dagger'

# Subshell installers cannot update arrays in the parent. Capture the
# simulated yay invocation in a file to verify its arguments.
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
yay_log="$fixture/yay.log"
yay() { printf '%s\n' "$*" >> "$yay_log"; }
UPDATE=true
install_yay
[[ "$(cat "$yay_log")" == '-S --needed --noconfirm yay' ]] || fail 'yay update did not use the package manager'
UPDATE=false
: > "$yay_log"
install_yay
[[ ! -s "$yay_log" ]] || fail 'already installed yay was rebuilt outside update mode'
unset -f yay

# Downloads/builds may fail. Every installer must remove its temporary files.
mkdir -p "$fixture/tmp"
export TMPDIR="$fixture/tmp"
assert_clean_temp() {
    if [[ -n "$(find "$TMPDIR" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
        fail "temporary files leaked: $(find "$TMPDIR" -mindepth 1 -maxdepth 1)"
    fi
}

github_release_asset_url() { printf '%s\n' 'https://example.invalid/fixture.deb'; }
curl() { return 31; }
if install_github_deb_asset demo/demo '.*deb$'; then fail 'failed deb download unexpectedly succeeded'; fi
assert_clean_temp
if install_starship; then fail 'failed starship download unexpectedly succeeded'; fi
assert_clean_temp
if install_docker; then fail 'failed Docker download unexpectedly succeeded'; fi
assert_clean_temp

sudo() { return 0; }
git() { return 32; }
if install_yay; then fail 'failed yay clone unexpectedly succeeded'; fi
assert_clean_temp

printf 'linux-installer-regressions-ok\n'
