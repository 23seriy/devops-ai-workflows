---
description: Read-only Kafka health check — consumer lag, under-replicated and offline partitions, ISR churn, disk pressure, controller issues, and broker config risks. Generates a markdown report.
argument-hint: "BROKERS=<host:port,...> [GROUP=...] [TOP_N=20] [DEEP=yes|no] [REPORT_DIR=...]"
category: database
---

# /kafka-health — Kafka Cluster Health Diagnostics

Read-only health check for a Kafka cluster (or a single consumer group). Covers cluster metadata, **under-replicated / offline partitions**, ISR shrink, **consumer lag**, controller status, broker disk pressure, and risky topic/broker configuration. Produces a severity-ranked Markdown report.

**Read-only strictly enforced** — only metadata and describe/list operations (`kafka-topics --describe`, `kafka-consumer-groups --describe`, `kafka-broker-api-versions`, AdminClient-style reads). No topic/partition/reassignment/ACL mutations.

## Prerequisites

- Kafka CLI tools matching the broker major version (under `$KAFKA_HOME/bin`) — `kafka-topics.sh`, `kafka-consumer-groups.sh`, `kafka-broker-api-versions.sh`.
- Network access to the bootstrap brokers.
- Optional: `kcat` (kafkacat) for per-partition offsets, `jq` for JSON output.
- Optional: JMX access (`kafka-run-class kafka.tools.JmxTool`) for broker metrics.

## Inputs

- **BROKERS** *(required)* — bootstrap servers, `host1:9092,host2:9092`.
- **GROUP** — a consumer group to inspect in depth. Default: all groups (summary only).
- **TOP_N** — number of rows per ranking. Default: `20`.
- **DEEP** — `yes` also dumps per-partition offsets and JMX metrics (slower). Default: `no`.
- **REPORT_DIR** — report output directory. Default: `./kafka-health-reports`.

Confirm the cluster (and that it is not production, if relevant) **before running anything**.

---

## Step 1 — Verify connectivity and cluster identity

```bash
: "${BROKERS:?set BROKERS=host:port,...}"
"$KAFKA_HOME/bin/kafka-broker-api-versions.sh" --bootstrap-server "$BROKERS" 2>/dev/null | head -5 \
  || echo "ERROR: cannot reach brokers $BROKERS"
"$KAFKA_HOME/bin/kafka-topics.sh" --bootstrap-server "$BROKERS" --list 2>/dev/null | wc -l \
  | xargs -I{} echo "topics: {}"
```

Stop and report if the cluster is unreachable.

---

## Step 2 — Under-replicated and offline partitions

`kafka-topics.sh --describe` lists `Replicas:` and `Isr:` per partition; a partition is under-replicated when the ISR is smaller than the replica set, and offline when `Leader: -1`.

```bash
"$KAFKA_HOME/bin/kafka-topics.sh" --bootstrap-server "$BROKERS" --describe 2>/dev/null \
| awk '
  /^\s*Topic:/            { topic = $2 }
  /Partition:/ {
    part=""; repl=""; isr=""; offline=0
    for (i = 1; i <= NF; i++) {
      if ($i == "Partition:")     part = $(i+1)
      if ($i == "Replicas:")      repl = $(i+1)
      if ($i == "Isr:")           isr  = $(i+1)
      if ($i == "Leader:" && $(i+1) == "-1") offline = 1
    }
    nr = split(repl, a, ","); ni = split(isr, b, ",")
    if (offline)      printf "OFFLINE   %s-%s (replicas=%s isr=%s)\n", topic, part, repl, isr
    else if (ni < nr) printf "UNDER-REP %s-%s (replicas=%d isr=%d)\n", topic, part, nr, ni
  }' | tee /tmp/kafka-repl.$$ | head -"${TOP_N:-20}"

echo "offline: $(grep -c '^OFFLINE' /tmp/kafka-repl.$$)  under-replicated: $(grep -c '^UNDER-REP' /tmp/kafka-repl.$$)"
rm -f /tmp/kafka-repl.$$
```

Flag:

- Any **offline partition** (`OFFLINE`) — data unavailable for that partition; critical.
- **UNDER-REP** partitions — a replica is out of sync; a broker may be slow, uncatchable, or down.
- Frequent ISR shrink/grow (check JMX `IsrShrinksPerSec` in DEEP) — broker instability or GC pauses.

## Step 3 — Consumer group lag

```bash
if [ -n "${GROUP:-}" ]; then
  "$KAFKA_HOME/bin/kafka-consumer-groups.sh" --bootstrap-server "$BROKERS" --describe --group "$GROUP" 2>/dev/null
else
  echo "=== groups ==="
  "$KAFKA_HOME/bin/kafka-consumer-groups.sh" --bootstrap-server "$BROKERS" --list 2>/dev/null | head -50
  echo "=== lag summary per group (first 50) ==="
  for g in $("$KAFKA_HOME/bin/kafka-consumer-groups.sh" --bootstrap-server "$BROKERS" --list 2>/dev/null | head -50); do
    total=$("$KAFKA_HOME/bin/kafka-consumer-groups.sh" --bootstrap-server "$BROKERS" --describe --group "$g" 2>/dev/null \
      | awk 'NR>1 && $6 ~ /^[0-9]+$/ {s+=$6} END{print s+0}')
    printf '%-40s lag=%s\n' "$g" "$total"
  done | sort -t= -k2 -rn | head -"${TOP_N:-20}"
fi
```

Flag:

- Groups with **large or growing lag** — the consumer can't keep up (scale out, or a slow downstream).
- Groups with **no active members** (`STATE: Empty` / `Stable` but no consumer) — lag will grow unbounded; a job may be down.
- `CONSUMER-ID: -` rows — assigned partition with no live consumer.
- Note that summing lag across partitions is an approximation if partitions have different rates.

---

## Step 4 — Controller and broker state

```bash
"$KAFKA_HOME/bin/kafka-broker-api-versions.sh" --bootstrap-server "$BROKERS" 2>/dev/null | grep -c 'id:' | xargs -I{} echo "brokers: {}"
# ZK-based clusters: zookeeper-shell get /controller ; KRaft: kafka-metadata-quorum describe --status
if command -v "$KAFKA_HOME/bin/kafka-metadata-quorum.sh" >/dev/null 2>&1; then
  "$KAFKA_HOME/bin/kafka-metadata-quorum.sh" --bootstrap-server "$BROKERS" describe --status 2>/dev/null | head -20
fi
```

Flag:

- No active controller / repeated controller elections (KRaft quorum unhealthy).
- Broker count lower than expected — a broker is down.

---

## Step 5 — Disk pressure and broker config (DEEP)

```bash
if [ "${DEEP:-no}" = "yes" ] && command -v "$KAFKA_HOME/bin/kafka-configs.sh" >/dev/null 2>&1; then
  echo "=== broker config relevant to retention/disk ==="
  "$KAFKA_HOME/bin/kafka-configs.sh" --bootstrap-server "$BROKERS" --entity-type brokers \
    --entity-default --describe --all 2>/dev/null \
    | grep -E 'log.retention.(bytes|hours|ms)|log.segment.bytes|log.cleanup.policy|replica.fetch' | head -20
fi
```

Flag:

- `log.retention.bytes = -1` with no time cap on high-volume topics — unbounded disk growth.
- Very small `log.segment.bytes` — too many segments, more compaction overhead.
- `min.insync.replicas=1` on topics with `acks=all` expectations — durability gap.

---

## Step 6 — Topic configuration risks

```bash
"$KAFKA_HOME/bin/kafka-topics.sh" --bootstrap-server "$BROKERS" --describe 2>/dev/null \
  | awk '/Topic:/{t=$2} /ReplicationFactor:/{for(i=1;i<=NF;i++) if($i=="ReplicationFactor:") rf=$(i+1); if(rf==1) print "RF=1 topic:", t}' | sort -u | head -20
```

Flag:

- **ReplicationFactor = 1** — no redundancy; a broker loss loses data.
- Topics with `min.insync.replicas` > replication factor.
- Very high partition counts on tiny topics — metadata/controller pressure.

---

## Step 7 — Generate report

```text
$REPORT_DIR/kafka-health-<cluster-slug>-<YYYYMMDD-HHMMSS>.md
```

### Report structure

```markdown
# Kafka Health Report

| Field | Value |
|---|---|
| Generated | <timestamp> |
| Brokers | <n> |
| Topics | <n> |
| Offline partitions | <n> |
| Under-replicated | <n> |
| Groups checked | <n or targeted> |

## Executive summary
<verdict: 🟢 healthy / 🟡 needs attention / 🔴 critical findings>
<top 3–5 findings ranked by severity>

## Findings by category
### Cluster and controller
### Partition replication
### Consumer lag
### Disk and retention
### Topic configuration

## Recommended actions
<prioritized — reassign/scale/retention fixes listed for the operator, never executed>
```

---

## Safety rules

- Read-only: describe/list operations only. Never run `--alter`, `--delete`, `--create`, `kafka-reassign-partitions --execute`, `kafka-acls --add`, or `kafka-configs --alter`.
- Never print message contents; only metadata, offsets, and counts.
- Never reset consumer offsets (`--reset-offsets --execute`).
- If a command fails due to ACLs, record it and continue — never attempt privilege escalation.
- Confirm the cluster with the user before running anything.
