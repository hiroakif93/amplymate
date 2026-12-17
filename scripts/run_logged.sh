#!/usr/bin/env bash
# Run outside the worker/container so its nonzero exit, including 137, is recorded.
prefix=$1
shift
mkdir -p "$(dirname "$prefix")"
diagnostic=$(mktemp)
trap 'rm -f "$diagnostic"' EXIT
"$@" 2>&1 | tee -a "$prefix.out" "$diagnostic"
status=${PIPESTATUS[0]}
if (( status != 0 )); then
    {
        printf 'Failed---%s | exit=%s | command=' "$(date '+%Y-%m-%d %H:%M:%S')" "$status"
        printf '%q ' "$@"
        printf '\n'
        cat "$diagnostic"
    } >> "$prefix.failed"
fi
exit "$status"
