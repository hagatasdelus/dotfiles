#!/bin/sh
# Print an OpenCode session as plain text: the first line names it.
set -eu

here=$(cd "$(dirname "$0")" && pwd)

usage() {
    echo "usage: $0 --pid PID [--dir DIR]" >&2
    exit 2
}

pid=
dir=
while [ $# -gt 0 ]; do
    case $1 in
    --pid | --dir)
        [ $# -ge 2 ] || usage
        ;;
    *)
        usage
        ;;
    esac
    case $1 in
    --pid) pid=$2 ;;
    --dir) dir=$2 ;;
    esac
    shift 2
done

if [ -n "$dir" ] && [ -d "$dir" ]; then
    cd "$dir"
fi

session=
if [ -n "$pid" ]; then
    session=$(/bin/ps -o args= -p "$pid" 2>/dev/null | awk '{
        for (i = 1; i <= NF; i++) {
            if ($i == "-s" || $i == "--session") { print $(i + 1); exit }
            if ($i ~ /^--session=/) { sub(/^--session=/, "", $i); print $i; exit }
        }
    }')
fi
if [ -z "$session" ]; then
    session=$(opencode session list --format json --max-count 1 | jq -r '.[0].id // empty')
fi
if [ -z "$session" ]; then
    echo "no OpenCode session in ${dir:-$PWD}" >&2
    exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/opencode-transcript.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM

opencode session export "$session" >"$work/session.json"
printf '# opencode %s\n' "$(jq -r '.info.title // .info.id' "$work/session.json")"
jq -r -f "$here/opencode.jq" "$work/session.json"
