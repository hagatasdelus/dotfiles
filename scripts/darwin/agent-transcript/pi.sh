#!/bin/sh
# Print a pi session as plain text: the first line names it.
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

root=$HOME/.pi/agent/sessions
session=
if [ -n "$pid" ]; then
    args=$(/bin/ps -o args= -p "$pid" 2>/dev/null || true)
    session=$(printf '%s\n' "$args" | awk '{
        for (i = 1; i <= NF; i++) {
            if ($i == "--session" || $i == "--session-id") { print $(i + 1); exit }
            if ($i ~ /^--session(-id)?=/) { sub(/^--session(-id)?=/, "", $i); print $i; exit }
        }
    }')
    session_dir=$(printf '%s\n' "$args" | awk '{
        for (i = 1; i <= NF; i++) {
            if ($i == "--session-dir") { print $(i + 1); exit }
            if ($i ~ /^--session-dir=/) { sub(/^--session-dir=/, "", $i); print $i; exit }
        }
    }')
    if [ -n "$session_dir" ]; then
        root=$session_dir
    fi
fi

file=
if [ -n "$session" ] && [ -f "$session" ]; then
    file=$session
elif [ -n "$session" ]; then
    file=$(ls -t "$root"/*/*.jsonl 2>/dev/null | grep -- "$session" | head -1)
fi
if [ -z "$file" ]; then
    slug="--$(printf '%s' "$PWD" | sed 's|^/||; s|/|-|g')--"
    file=$(ls -t "$root/$slug"/*.jsonl 2>/dev/null | head -1)
fi
if [ -z "$file" ]; then
    echo "no pi session in $PWD" >&2
    exit 1
fi

name=$(jq -r 'select(.type == "session") | .name // empty' "$file" | head -1)
printf '# pi %s\n' "${name:-$(basename "$file")}"
jq -r -f "$here/pi.jq" "$file"
