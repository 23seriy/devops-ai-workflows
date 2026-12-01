---
description: Read-only MongoDB health check — replica-set status, member lag, connection saturation, slow queries, index usage, cache pressure, and oplog window. Generates a markdown report.
argument-hint: "MONGO_ENV=<VAR_NAME> [DB=admin] [TOP_N=20] [DEEP=yes|no] [REPORT_DIR=...]"
category: database
---

# /mongo-health — MongoDB Health Diagnostics

Read-only health check for a MongoDB replica set or standalone. Covers replica-set/member status and **replication lag**, connection saturation, slow queries from the profiler, **index usage and missing-index candidates**, WiredTiger cache pressure, oplog window (critical for backups/lag tolerance), and risky configuration. Produces a severity-ranked Markdown report.

**Read-only strictly enforced** — only `hello`/`serverStatus`/`replSetGetStatus`/`dbStats`/`collStats`/`getIndexes`/`explain` and profiler reads. No `rs.*` mutations, no `createIndex`, no `delete`, no `drop`, no `setParameter`.

## Prerequisites

- `mongosh` (or legacy `mongo`) client.
- A connection via an environment variable holding a URI (`mongodb://user:pass@host:27017/admin?replicaSet=rs0&authSource=admin`).
- A role with `clusterMonitor` (read-only monitoring) — sufficient for all checks below.
- Optional: `jq` not required (mongosh returns JSON-like output).

## Inputs

- **MONGO_ENV** *(required)* — name of the env var holding the connection URI. Default: `MONGO_URI`.
- **DB** — database for collection/index checks. Default: `admin`.
- **TOP_N** — number of rows per ranking. Default: `20`.
- **DEEP** — `yes` also samples `$indexStats` across collections and profiles recent slow ops (read-only). Default: `no`.
- **REPORT_DIR** — report output directory. Default: `./mongo-health-reports`.

Never echo the connection URI or password. Confirm the target (and that it is not production, if relevant) **before running anything**.

---

## Step 1 — Connect and identify

```bash
: "${MONGO_ENV:=MONGO_URI}"
if [ -z "${!MONGO_ENV:-}" ]; then echo "ERROR: \$$MONGO_ENV is not set"; exit 1; fi
mongosh "${!MONGO_ENV}" --quiet --eval '
  const h = db.hello();
  print(JSON.stringify({isWritablePrimary: h.isWritablePrimary, setName: h.setName,
    hosts: h.hosts, primary: h.primary, version: db.version()}, null, 2));'
```

Stop and report if the connection fails.

---

## Step 2 — Replica-set status and lag

```bash
mongosh "${!MONGO_ENV}" --quiet --eval '
  try {
    const s = rs.status();
    s.members.forEach(m => print(JSON.stringify({
      name: m.name, state: m.stateStr, health: m.health,
      optime: m.optimeDate, lagSecs: s.members[0].optimeDate ? "" : ""
    })));
    // lag relative to primary
    const primary = s.members.find(m => m.stateStr === "PRIMARY");
    if (primary) s.members.forEach(m => {
      if (m.optimeDate && primary.optimeDate)
        print(m.name + " lagSecs=" + ((primary.optimeDate - m.optimeDate)/1000).toFixed(1));
    });
  } catch (e) { print("not a replica set or no permission: " + e); }'
```

Flag:

- Any member `health: 0` or state `(not reachable/healthy)`.
- `SECONDARY` member with growing `lagSecs` (sustained > a few seconds) — replication can't keep up; reads on secondaries will be stale.
- No `PRIMARY` / an election in progress — check Step 4 for connection impact.

---

## Step 3 — Connections and operation counters

```bash
mongosh "${!MONGO_ENV}" --quiet --eval '
  const s = db.serverStatus();
  print(JSON.stringify({
    connections: s.connections,
    opcounters: s.opcounters,
    mem: s.mem && {resident: s.mem.resident, virtual: s.mem.virtual},
    wiredTigerCache: s.wiredTiger && s.wiredTiger.cache && {
      "bytes currently in the cache": s.wiredTiger.cache["bytes currently in the cache"],
      "maximum bytes configured": s.wiredTiger.cache["maximum bytes configured"],
      "pages evicted by application threads": s.wiredTiger.cache["pages evicted by application threads"]
    }
  }, null, 2));'
```

Flag:

- `connections.current` near `connections.available` — connection exhaustion (missing pooling / the driver not closing).
- WiredTiger cache `bytes currently in the cache` repeatedly near `maximum bytes configured` with non-zero "pages evicted by application threads" — cache pressure causing slow reads.

---

## Step 4 — Oplog window

```bash
mongosh "${!MONGO_ENV}" --quiet --eval '
  try {
    const o = db.getSiblingDB("local").oplog.rs;
    const first = o.find().sort({$natural: 1}).limit(1).next();
    const last  = o.find().sort({$natural: -1}).limit(1).next();
    if (first && last) {
      const hrs = (last.ts.getHighBits() - first.ts.getHighBits());
      print("oplogWindowHours=" + hrs.toFixed(1));
    }
  } catch (e) { print("oplog read failed: " + e); }'
```

Flag:

- **Oplog window < 24h** on a replica set with any lag or batch backups — a secondary that falls behind longer than the window must re-sync from scratch (expensive). Recommend ≥ 24–72h.
- Window shrinking over time — write volume outpacing oplog size.

---

## Step 5 — Index usage and missing-index candidates (DEEP)

```bash
mongosh "${!MONGO_ENV}" --quiet --eval '
  const d = db.getSiblingDB("'"${DB:-admin}"'");
  d.getCollectionNames().forEach(c => {
    try {
      d.getCollection(c).aggregate([{$indexStats:{}}]).forEach(ix => {
        if (ix.accesses.ops === 0) print("UNUSED_INDEX " + c + " " + ix.name);
      });
    } catch (e) {}
  });' | head -"${TOP_N:-20}"
```

Flag:

- **Zero-`ops` indexes** — candidates for review (not deletion; verify with query patterns first).
- Collections with large `COLLSCAN`-heavy queries in the profiler — missing-index candidates (report, don't create).

---

## Step 6 — Slow query profile snapshot

```bash
mongosh "${!MONGO_ENV}" --quiet --eval '
  const d = db.getSiblingDB("'"${DB:-admin}"'");
  print("profilingLevel=" + d.getProfilingLevel());
  if (d.getProfilingLevel() > 0) {
    d.system.profile.find({ millis: { $gt: 100 } })
      .sort({ millis: -1 }).limit('"${TOP_N:-20}"')
      .forEach(p => print(JSON.stringify({
        op: p.op, ns: p.ns, millis: p.millis, plan: p.planSummary
      })));
  } else { print("profiler off — enable per-DB only if approved (db.setProfilingLevel)"); }'
```

Flag:

- `profilingLevel=0` — no profile data; say so rather than implying a clean bill of health.
- High `millis` with `plan: COLLSCAN` — query not using an index.
- Never print full query documents (may contain data); report `op`, `ns`, `millis`, and `planSummary` only.

---

## Step 7 — Generate report

```text
$REPORT_DIR/mongo-health-<host-slug>-<YYYYMMDD-HHMMSS>.md
```

### Report structure

```markdown
# MongoDB Health Report

| Field | Value |
|---|---|
| Generated | <timestamp> |
| Version | <version> |
| Topology | replica set / standalone |
| Primary | <host> |
| Members | <n> |
| Max lag (s) | <n> |
| Oplog window (h) | <n> |

## Executive summary
<verdict: 🟢 healthy / 🟡 needs attention / 🔴 critical findings>
<top 3–5 findings ranked by severity>

## Findings by category
### Replica set and replication
### Connections
### WiredTiger cache
### Oplog
### Indexes and slow queries

## Recommended actions
<prioritized — index creation, rs config, cache/oplog sizing listed for the operator, never executed>
```

---

## Safety rules

- Read-only: `hello`, `serverStatus`, `replSetGetStatus`, `dbStats`, `collStats`, `getIndexes`, `aggregate $indexStats`, `explain`, profiler reads. Never `rs.add/remove/stepDown`, `createIndex`, `drop`, `delete`, `setParameter`, `fsyncLock`.
- Never print the connection URI or password.
- Never print document contents; only `op`/`ns`/`millis`/`planSummary` from the profiler.
- If a command is denied by auth, record it and continue — never attempt privilege escalation.
- Confirm the target host/topology with the user before running any command.
