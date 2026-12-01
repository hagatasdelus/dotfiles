#!/bin/sh
# Print an Antigravity CLI conversation as plain text: the first line names it.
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

root=$HOME/.gemini/antigravity-cli
history=$root/history.jsonl

id=
if [ -n "$pid" ]; then
    id=$(/bin/ps -o args= -p "$pid" 2>/dev/null | awk '{
        for (i = 1; i <= NF; i++) {
            if ($i == "--conversation" || $i == "-r" || $i == "--resume") { print $(i + 1); exit }
            if ($i ~ /^--conversation=/) { sub(/^--conversation=/, "", $i); print $i; exit }
        }
    }')
fi
if [ -z "$id" ] && [ -f "$history" ]; then
    id=$(jq -r --arg workspace "$dir" 'select(.conversationId != null and .workspace == $workspace) | .conversationId' "$history" | tail -1)
fi
if [ -z "$id" ] && [ -f "$history" ]; then
    id=$(jq -r 'select(.conversationId != null) | .conversationId' "$history" | tail -1)
fi
if [ -z "$id" ]; then
    echo "no Antigravity conversation in ${dir:-$PWD}" >&2
    exit 1
fi

logs=$root/brain/$id/.system_generated/logs
file=$logs/transcript_full.jsonl
[ -f "$file" ] || file=$logs/transcript.jsonl
if [ ! -f "$file" ]; then
    echo "no transcript for Antigravity conversation $id" >&2
    exit 1
fi

printf '# antigravity %s\n' "$id"
jq -r -f "$here/antigravity.jq" "$file"
