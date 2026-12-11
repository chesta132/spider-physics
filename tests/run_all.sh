#!/usr/bin/env bash
# Runs every headless check in tests/ and prints one line per file plus a summary.
# Usage: tests/run_all.sh [path-to-godot]     (default: "godot" on PATH)
# Full output of each run goes to tests/logs/now/<name>.log (git-ignored).

GODOT="${1:-godot}"
now=$(date +%s)
cd "$(dirname "$0")/.." || exit 2
mkdir -p tests/logs/$now

# A fresh checkout has no import cache, and the checks load imported assets.
"$GODOT" --headless --import >tests/logs/$now/_import.log 2>&1

failed=0
for test in tests/*_check.gd; do
	name=$(basename "$test" .gd)
	timeout 300 "$GODOT" --headless -s "$test" >"tests/logs/$now/$name.log" 2>&1
	code=$?
	if [ $code -eq 0 ]; then
		echo "ok    $name"
	else
		echo "FAIL  $name (exit $code)"
		grep -E "^FAIL|SCRIPT ERROR|Parse Error" "tests/logs/$now/$name.log" | head -5 | sed 's/^/        /'
		failed=$((failed + 1))
	fi
done

echo
if [ $failed -eq 0 ]; then
	echo "All checks passed."
else
	echo "$failed check file(s) failed. See tests/logs/$now/."
fi
exit $failed
