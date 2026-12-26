#!/usr/bin/env bash
# Prints the test failures, compile errors and totals from a full test log.
set -euo pipefail

LOG="${1:?usage: summarize-test-log.sh <log>}"
if [[ ! -s "$LOG" ]]; then
	echo "No test log was written."
	exit 0
fi

# Paths are shortened to the repo so lines stay readable. Nothing matching is
# a valid result: a crash or a timeout leaves no failure line behind.
FAILURES="$(grep -E '\.swift:[0-9]+(:[0-9]+)?: error: |^(FAIL|ERROR): |^\*\* .*FAILED \*\*|^(Fatal|Assertion failed|.*: Fatal error)' "$LOG" \
	| sed -E "s#${PWD}/##g" | awk '!seen[$0]++' | head -100 || true)"
TOTALS="$(grep -E '^[[:space:]]*Executed [0-9]+ tests?|^Ran [0-9]+ tests? ' "$LOG" | tail -2 || true)"
# xctest prints a line when a test starts and another when it ends.
UNFINISHED="$(sed -nE "s/^Test Case '(.*)' (started|passed|failed|skipped).*/\2 \1/p" "$LOG" \
	| awk '{ s = $1; sub(/^[a-z]+ /, ""); if (s == "started") open[$0] = 1; else delete open[$0] } END { for (t in open) print t }')"

echo "### Test failures"
echo '```'
echo "${FAILURES:-No failure lines found. The run may have crashed or timed out.}"
[[ -z "$UNFINISHED" ]] || printf 'Started but never finished:\n%s\n' "$UNFINISHED"
[[ -z "$TOTALS" ]] || printf '\n%s\n' "$TOTALS"
echo '```'
