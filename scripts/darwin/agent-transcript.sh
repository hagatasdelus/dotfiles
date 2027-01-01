#!/bin/sh
# Print the conversation of the agent running in a pane, for Rex scrollback.
#
# The first line names the session; the rest is the text. When this pane runs no
# agent we know how to read, nothing goes to stdout and the exit status is
# non-zero, so the caller can fall back to the terminal's own scrollback.
set -eu

usage() {
    echo "usage: $0 --pid PID [--name NAME] [--path PROGRAM] [--dir DIR] [--lines N]" >&2
    exit 2
}

lines=2000
pid=
name=
path=
dir=
while [ $# -gt 0 ]; do
    case $1 in
    --pid | --name | --path | --dir | --lines)
        [ $# -ge 2 ] || usage
        ;;
    *)
        usage
        ;;
    esac
    case $1 in
    --pid) pid=$2 ;;
    --name) name=$2 ;;
    --path) path=$2 ;;
    --dir) dir=$2 ;;
    --lines) lines=$2 ;;
    esac
    shift 2
done

[ -n "$pid" ] || usage

here=$(cd "$(dirname "$0")" && pwd)

adapter_for() {
    case $1 in
    *opencode*) echo opencode ;;
    pi) echo pi ;;
    omp) echo omp ;;
    agy | antigravity*) echo antigravity ;;
    esac
}

# The pane reports the program it runs; ps covers a pane that reports nothing.
adapter=
for candidate in "${path##*/}" "$name" "$(/bin/ps -o comm= -p "$pid" 2>/dev/null || true)"; do
    [ -n "$candidate" ] || continue
    adapter=$(adapter_for "$candidate")
    [ -n "$adapter" ] && break
done

if [ -z "$adapter" ]; then
    echo "no transcript adapter for ${path:-$name}" >&2
    exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/agent-transcript.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM

if ! "$here/agent-transcript/$adapter.sh" --pid "$pid" --dir "$dir" >"$work/all.txt" 2>"$work/reason.txt"; then
    cat "$work/reason.txt" >&2
    exit 1
fi
if [ ! -s "$work/all.txt" ]; then
    cat "$work/reason.txt" >&2
    exit 1
fi

head -1 "$work/all.txt" >"$work/header.txt"
tail -n +2 "$work/all.txt" >"$work/body.txt"
total=$(wc -l <"$work/body.txt" | tr -d ' ')

tail -n "$lines" "$work/body.txt" >"$work/newest.txt"
# Start at a message boundary, so the text does not open inside a tool's output.
awk '/^### / { found = 1 } found' "$work/newest.txt" >"$work/cut.txt"
[ -s "$work/cut.txt" ] || cp "$work/newest.txt" "$work/cut.txt"
kept=$(wc -l <"$work/cut.txt" | tr -d ' ')

cat "$work/header.txt"
if [ "$total" -gt "$kept" ]; then
    printf '\n... %s earlier lines omitted ...\n\n' "$((total - kept))"
else
    printf '\n'
fi
cat "$work/cut.txt"
