#!/usr/bin/env bash
# Gate: scripts/coderabbit-pr-watch.sh — bash ShellCheck at warning+ (repo default).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/coderabbit-pr-watch.sh"

if ! command -v shellcheck >/dev/null 2>&1; then
	echo "Install shellcheck (e.g. apt install shellcheck) to run this test." >&2
	exit 1
fi

[[ -f "$SCRIPT" ]] || {
	echo "missing: $SCRIPT" >&2
	exit 1
}

shellcheck -s bash --severity=warning -x "$SCRIPT"
echo "coderabbit-pr-watch shellcheck OK"