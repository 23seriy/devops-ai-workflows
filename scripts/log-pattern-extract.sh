#!/usr/bin/env bash
# ────────────────────────────────────────────────────────────────
# log-pattern-extract.sh — rank distinct error message shapes
# ────────────────────────────────────────────────────────────────
# Usage: ./scripts/log-pattern-extract.sh <log-file> [top_n] [level]
#   level: error (default) | warn | all
# Normalises volatile values (timestamps, UUIDs, IPs, hex, numbers, quoted
# strings) so identical *shapes* collapse, then prints "count<TAB>pattern"
# sorted by frequency. Read-only; never modifies the source.
# ────────────────────────────────────────────────────────────────
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: $0 <log-file> [top_n] [level]" >&2
  exit 2
fi

src=$1
top=${2:-25}
level=${3:-error}

case "$level" in
  error) re='(ERROR|ERRO|FATAL|CRIT|panic|Exception|level=error)' ;;
  warn)  re='(WARN|WARNING|level=warn)' ;;
  all)   re='.' ;;
  *) echo "unknown level: $level" >&2; exit 2 ;;
esac

norm='s/[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9:.]+Z?//g;
      s/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/<UUID>/Ig;
      s/[0-9]{1,3}(\.[0-9]{1,3}){3}/<IP>/g;
      s/[0-9a-f]{16,}/<HEX>/Ig;
      s/[0-9]+/<N>/g;
      s/"[^"]*"/"<STR>"/g'

grep -iE -- "$re" "$src" 2>/dev/null \
  | sed -E "$norm" \
  | sed -E 's/^[^ ]+[ T][0-9:.]+ //' \
  | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' \
  | sort | uniq -c | sort -rn | head -"$top" \
  | awk '{$1=$1; print}' || true
