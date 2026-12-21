#!/usr/bin/env bash
# Drop-in hunkdiff override using HUNK_BIN_PATH, which must be exported:
#   export HUNK_BIN_PATH=/path/to/dotfiles/scripts/hunkdiff.sh
set -eo pipefail

# fzf previews re-enter this script from another shell.
script_path="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

# Prevent delegated bunx calls from routing back through this override.
unset HUNK_BIN_PATH

preview_commit() {
    local hash=$1 message
    git show -s --date=default --color=always \
        --format='%C(yellow)commit %H%C(auto)%d%C(reset)%nDate: %ad' "$hash"
    echo
    message=$(git show -s --format='%B' "$hash")
    if [[ -n $message ]]; then
        printf '%s\n' "$message" | sed '/^$/!s/^/    /'
    fi
    echo '---'
    git show --color=always --stat --format='' "$hash" | sed '/./,$!d'
    echo
    git show --color=always --format='' --patch "$hash" | delta --dark --paging=never
}

pick_commit() {
    local commits selection hash
    commits=$(git log --no-color --format='%h %s')
    if [[ -z $commits ]]; then
        echo "hunkdiff.sh: no commits to select" >&2
        exit 1
    fi

    selection=$(
        printf '%s\n' "$commits" |
            fzf --ansi --delimiter ' ' \
                --preview "$(printf '%q' "$script_path") --preview {1}" \
                --preview-window 'right,70%,wrap'
    ) || exit $?
    if [[ -z $selection ]]; then
        exit 1
    fi
    hash=${selection%% *}
    exec bunx hunkdiff show "$hash" "$@"
}

show() {
    local arg pick=false seen_separator=false
    local -a args=()
    for arg in "$@"; do
        if [[ $arg == "--" ]]; then
            seen_separator=true
        fi
        if [[ $seen_separator == false && ( $arg == "-p" || $arg == "--pick" ) ]]; then
            pick=true
            continue
        fi
        args+=("$arg")
    done
    if [[ $pick == true ]]; then
        pick_commit "${args[@]}"
    else
        exec bunx hunkdiff show "${args[@]}"
    fi
}

case "${1:-}" in
show)
    shift
    show "$@"
    ;;
--preview)
    shift
    if [[ $# -ne 1 ]]; then
        echo "hunkdiff.sh: --preview requires a commit" >&2
        exit 1
    fi
    preview_commit "$1"
    ;;
-p | --pick)
    shift
    pick_commit "$@"
    ;;
*)
    exec bunx hunkdiff "$@"
    ;;
esac
