#!/bin/sh
# Print an omp session as plain text: the first line names it.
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

root=$HOME/.omp/agent/sessions
session=
profile=
session_dir=
if [ -n "$pid" ]; then
    args=$(/bin/ps -o args= -p "$pid" 2>/dev/null || true)
    session=$(printf '%s\n' "$args" | awk '{
        for (i = 1; i <= NF; i++) {
            if ($i == "--session" || $i == "--session-id" || $i == "--resume" || $i == "-r" || $i == "--restore") {
                if (i < NF && $(i + 1) !~ /^-/) { print $(i + 1); exit }
            }
            if ($i ~ /^--(session|session-id|resume|restore)=/) {
                sub(/^--(session|session-id|resume|restore)=/, "", $i)
                print $i
                exit
            }
        }
    }')
    session_dir=$(printf '%s\n' "$args" | awk '{
        for (i = 1; i <= NF; i++) {
            if ($i == "--session-dir") { print $(i + 1); exit }
            if ($i ~ /^--session-dir=/) { sub(/^--session-dir=/, "", $i); print $i; exit }
        }
    }')
    profile=$(printf '%s\n' "$args" | awk '{
        for (i = 1; i <= NF; i++) {
            if ($i == "--profile") { print $(i + 1); exit }
            if ($i ~ /^--profile=/) { sub(/^--profile=/, "", $i); print $i; exit }
        }
    }')
fi
if [ -n "$profile" ]; then
    root=$HOME/.omp/profiles/$profile/agent/sessions
fi
if [ -n "$session_dir" ]; then
    root=$session_dir
fi

file=
if [ -n "$session" ] && [ -f "$session" ]; then
    file=$session
elif [ -n "$session" ]; then
    file=$(ls -t "$root"/*/*.jsonl 2>/dev/null | grep -- "$session" | head -1 || true)
fi
if [ -z "$file" ]; then
    cwd=$(pwd -P)
    home=$(cd "$HOME" && pwd -P)
    if [ "$cwd" = "$home" ]; then
        slug=-
    else
        case $cwd in
        "$home"/*)
            rel=${cwd#"$home"/}
            slug="-$(printf '%s' "$rel" | sed 's|[/:]|-|g')"
            ;;
        *)
            slug="--$(printf '%s' "$cwd" | sed 's|^/||; s|[/:]|-|g')--"
            ;;
        esac
    fi
    file=$(ls -t "$root/$slug"/*.jsonl 2>/dev/null | head -1 || true)
fi
if [ -z "$file" ]; then
    while IFS= read -r candidate; do
        [ -n "$candidate" ] || continue
        if [ "$(jq -r 'select(.type == "session") | .cwd // empty' "$candidate" 2>/dev/null | head -1)" = "$cwd" ]; then
            file=$candidate
            break
        fi
    done <<EOF
$(ls -t "$root"/*/*.jsonl 2>/dev/null || true)
EOF
fi
if [ -z "$file" ] || [ ! -f "$file" ]; then
    echo "no omp session in $PWD" >&2
    exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/omp-transcript.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM

btw=$work/btw.jsonl
: >"$btw"
btw_dir="${file%.jsonl}/btw-history"
if [ -d "$btw_dir" ]; then
    for record in "$btw_dir"/*.json; do
        [ -f "$record" ] || continue
        jq -c '. as $topic
            | ([$topic] + ($topic.followUps // []))[]
            | { question: (.question // ""), answer: (.answer // ""), createdAt: (.createdAt // 0) }' \
            "$record" >>"$btw" 2>/dev/null || true
    done
fi

name=$(jq -r 'select((.type == "title" and .title) or (.type == "session" and .name)) | .title // .name' "$file" | head -1)
printf '# omp %s\n' "${name:-$(basename "$file")}"
jq -n -r --slurpfile btw "$btw" -f "$here/omp.jq" "$file"
