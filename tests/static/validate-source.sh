#!/usr/bin/env bash
set -euo pipefail

repo_root="${GITHUB_WORKSPACE:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)}"
cd "$repo_root"

validate_shell() {
    local shell_files=(
        bootstrap.sh
        install.sh
        update.sh
        tests/linux/assert-state.sh
        tests/linux/run-ci.sh
        scripts/linux/cleanup-broken-managed-links.sh
        tests/linux/validate-installer.sh
        tests/static/validate-source.sh
        home/run_after_95-initialize-gitconfig-local.sh
    )
    bash -n "${shell_files[@]}"
    shellcheck -x -S error "${shell_files[@]}"
}

validate_migration_scripts() {
    local temporary_shell rendered_start status temp_dir
    temp_dir="$(mktemp -d)"
    temporary_shell="$repo_root/home/run_after_95-initialize-gitconfig-local.sh"
    rendered_start="$(head -c 2 "$temporary_shell")"
    [[ "$rendered_start" == "#!" ]] || { echo "Linux migration script has no first-byte shebang" >&2; return 1; }
    [[ "$(head -c 1 "$repo_root/home/run_after_95-initialize-gitconfig-local.cmd")" == "@" ]] || return 1

    # Execute via the kernel (not 'sh script') to catch exec format errors.
    cp "$temporary_shell" "$temp_dir/migrate.sh"
    chmod +x "$temp_dir/migrate.sh"
    mkdir -p "$temp_dir/bin"
    cat > "$temp_dir/bin/ssh-add" <<'EOF'
#!/bin/sh
[ "${1:-}" = "-l" ] || exit 2
exit "${FAKE_SSH_ADD_EXIT:-1}"
EOF
    chmod +x "$temp_dir/bin/ssh-add"

    for status in 0 2; do
        : > "$temp_dir/.gitconfig.local"
        HOME="$temp_dir" FAKE_SSH_ADD_EXIT="$status" PATH="$temp_dir/bin:$PATH" "$temp_dir/migrate.sh"
        if [[ "$status" == 0 ]]; then
            [[ "$(git config --no-includes --file "$temp_dir/.gitconfig.local" --get commit.gpgsign)" == true ]] || return 1
            [[ "$(git config --no-includes --file "$temp_dir/.gitconfig.local" --get tag.gpgsign)" == true ]] || return 1
        else
            [[ ! -s "$temp_dir/.gitconfig.local" ]] || return 1
        fi
    done

    # create_ template writes a comment, so it must remain eligible for migration.
    printf '%s\n' '# Machine-specific settings; created once and never overwritten by chezmoi.' > "$temp_dir/.gitconfig.local"
    HOME="$temp_dir" FAKE_SSH_ADD_EXIT=0 PATH="$temp_dir/bin:$PATH" "$temp_dir/migrate.sh"
    [[ "$(git config --no-includes --file "$temp_dir/.gitconfig.local" --get gpg.format)" == ssh ]] || return 1
    [[ "$(git config --no-includes --file "$temp_dir/.gitconfig.local" --get commit.gpgsign)" == true ]] || return 1

    # Malformed local configs must not be modified either.
    printf '[invalid\n' > "$temp_dir/.gitconfig.local"
    HOME="$temp_dir" FAKE_SSH_ADD_EXIT=0 PATH="$temp_dir/bin:$PATH" "$temp_dir/migrate.sh"
    [[ "$(cat "$temp_dir/.gitconfig.local")" == '[invalid' ]] || return 1

    printf '[user]\n\tname = preserved\n[gpg]\n\tformat = openpgp\n[commit]\n\tgpgsign = false\n[tag]\n\tgpgsign = false\n' > "$temp_dir/.gitconfig.local"
    HOME="$temp_dir" FAKE_SSH_ADD_EXIT=0 PATH="$temp_dir/bin:$PATH" "$temp_dir/migrate.sh"
    [[ "$(git config --no-includes --file "$temp_dir/.gitconfig.local" --get user.name)" == preserved ]] || return 1
    [[ "$(git config --no-includes --file "$temp_dir/.gitconfig.local" --get gpg.format)" == ssh ]] || return 1
    [[ "$(git config --no-includes --file "$temp_dir/.gitconfig.local" --get commit.gpgsign)" == true ]] || return 1
    [[ "$(git config --no-includes --file "$temp_dir/.gitconfig.local" --get tag.gpgsign)" == true ]] || return 1

    # Without agent keys, existing settings are left unchanged.
    printf '[user]\n\tname = preserved\n[commit]\n\tgpgsign = false\n' > "$temp_dir/.gitconfig.local"
    HOME="$temp_dir" FAKE_SSH_ADD_EXIT=2 PATH="$temp_dir/bin:$PATH" "$temp_dir/migrate.sh"
    [[ "$(git config --no-includes --file "$temp_dir/.gitconfig.local" --get user.name)" == preserved ]] || return 1
    [[ "$(git config --no-includes --file "$temp_dir/.gitconfig.local" --get commit.gpgsign)" == false ]] || return 1
    rm -rf "$temp_dir"
}

validate_gitconfig_template() {
    local temp_dir template common result status helper
    temp_dir="$(mktemp -d)"
    template="$repo_root/home/create_dot_gitconfig.local.tmpl"
    common="$repo_root/home/dot_gitconfig.tmpl"
    mkdir -p "$temp_dir/bin"
    cat > "$temp_dir/bin/ssh-add" <<'EOF'
#!/bin/sh
[ "${1:-}" = "-l" ] || exit 2
exit "${FAKE_SSH_ADD_EXIT:-1}"
EOF
    chmod +x "$temp_dir/bin/ssh-add"

    chezmoi --source "$repo_root" execute-template < "$common" > "$temp_dir/gitconfig"
    helper="$(git config --no-includes --file "$temp_dir/gitconfig" --get credential.helper)"
    [[ "$helper" == "store" ]] || { echo "unexpected Linux credential helper: $helper" >&2; return 1; }
    ! git config --no-includes --file "$temp_dir/gitconfig" --get credential.gitHubAccountFiltering >/dev/null || return 1
    [[ "$(git config --no-includes --file "$temp_dir/gitconfig" --get-all credential.helper | wc -l)" -eq 2 ]] || return 1

    for status in 0 1 2; do
        FAKE_SSH_ADD_EXIT="$status" PATH="$temp_dir/bin:$PATH" \
            chezmoi --source "$repo_root" execute-template < "$template" > "$temp_dir/gitconfig.local"
        result="$temp_dir/gitconfig.local"
        ! git config --no-includes --file "$result" --get credential.helper >/dev/null || return 1
        if [[ "$status" == 0 ]]; then
            [[ "$(git config --no-includes --file "$result" --get gpg.format)" == ssh ]] || return 1
            [[ "$(git config --no-includes --file "$result" --get commit.gpgsign)" == true ]] || return 1
            [[ "$(git config --no-includes --file "$result" --get tag.gpgsign)" == true ]] || return 1
        else
            ! git config --no-includes --file "$result" --get gpg.format >/dev/null || return 1
            ! git config --no-includes --file "$result" --get commit.gpgsign >/dev/null || return 1
            ! git config --no-includes --file "$result" --get tag.gpgsign >/dev/null || return 1
        fi
    done
    rm -rf -- "$temp_dir"
}

validate_chezmoi() {
    chezmoi --source "$repo_root" managed >/dev/null
    while IFS= read -r -d '' template; do
        chezmoi --source "$repo_root" execute-template < "$template" >/dev/null
    done < <(find "$repo_root" -type f -name '*.tmpl' -print0)
    validate_gitconfig_template
    validate_migration_scripts
    # Ignore patterns must match chezmoi's stripped *target* script names.
    local managed_scripts
    managed_scripts="$(chezmoi --source "$repo_root" managed --include=scripts --path-style=source-relative)"
    if grep -Fq "run_after_95-initialize-gitconfig-local.cmd" <<< "$managed_scripts"; then
        echo "Windows CMD migration script must be ignored on Linux" >&2
        return 1
    fi
    if ! grep -Fq "run_after_95-initialize-gitconfig-local.sh" <<< "$managed_scripts"; then
        echo "Linux migration script not managed on Linux" >&2
        return 1
    fi
}

case "${1:-all}" in
    shell) validate_shell ;;
    chezmoi) validate_chezmoi ;;
    all)
        validate_shell
        validate_chezmoi
        ;;
    *)
        printf 'usage: %s [shell|chezmoi|all]\n' "$0" >&2
        exit 2
        ;;
esac
