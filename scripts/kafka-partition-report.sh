#!/usr/bin/env bash
# ────────────────────────────────────────────────────────────────
# kafka-partition-report.sh — flag under-replicated / offline partitions
# ────────────────────────────────────────────────────────────────
# Usage: kafka-topics.sh --describe ... | ./scripts/kafka-partition-report.sh
#   Reads `kafka-topics.sh --describe` output on stdin.
#   Prints one line per problem partition:
#     OFFLINE   <topic>-<partition> (replicas=… isr=…)
#     UNDER-REP <topic>-<partition> (replicas=N isr=M)
#   and a final "offline: N  under-replicated: M" summary.
# Exits 0 always (reporting tool, not a gate).
# ────────────────────────────────────────────────────────────────
set -euo pipefail

awk '
  /^[ \t]*Topic:/ { topic = $2 }
  /Partition:/ {
    part=""; repl=""; isr=""; offline=0
    for (i = 1; i <= NF; i++) {
      if ($i == "Partition:")  part = $(i+1)
      if ($i == "Replicas:")   repl = $(i+1)
      if ($i == "Isr:")        isr  = $(i+1)
      if ($i == "Leader:" && $(i+1) == "-1") offline = 1
    }
    nr = split(repl, a, ","); ni = split(isr, b, ",")
    if (offline) {
      printf "OFFLINE   %s-%s (replicas=%s isr=%s)\n", topic, part, repl, isr
      off++
    } else if (ni < nr) {
      printf "UNDER-REP %s-%s (replicas=%d isr=%d)\n", topic, part, nr, ni
      under++
    }
  }
  END { printf "offline: %d  under-replicated: %d\n", off+0, under+0 }
'
