# Redis Health Report

> Example output from `/redis-health`. Hosts and values are fictional.

| Field | Value |
|---|---|
| Generated | 2026-03-14 08:15:22 UTC |
| Version | 7.2.4 |
| Mode / role | standalone, primary |
| Host | cache-01 |
| Used / Max memory | 5.8 GiB / 6.0 GiB |
| Connected clients | 940 |
| Evicted keys | 1,204,551 |

## Executive summary

🟡 **Needs attention.** The instance is at 97% of `maxmemory` and has evicted 1.2M keys — the working set no longer fits, so cache hit-rate is degrading. Persistence is healthy, but `appendonly` is off and the RDB cadence is slow for a cache this hot.

Top findings:

1. Memory pressure with `maxmemory-policy noeviction`-adjacent behaviour — writes are close to failing.
2. `mem_fragmentation_ratio` 1.9 — allocator fragmentation wasting ~2 GiB RSS.
3. `appendonly no` + `save 900 1` — up to 15 min of writes at risk on restart.

## Findings

### Memory and eviction

- `used_memory` 5.8 GiB vs `maxmemory` 6.0 GiB; `evicted_keys` 1,204,551 since start.
- `keyspace_hits/misses` ratio dropped from 0.91 → 0.72 over the window — eviction is hurting hit rate.
- `mem_fragmentation_ratio` 1.9 (> 1.5) — consider `activedefrag yes` or a restart during a maintenance window.

### Persistence

- `rdb_last_bgsave_status: ok`; last save 14 min ago.
- `appendonly: no` — if durability matters for this data, enable AOF.

### Clients

- `connected_clients` 940 of `maxclients` 10000 — headroom is fine.
- `blocked_clients` 0.

### Configuration

- `maxmemory-policy` = `allkeys-lru` — appropriate for a pure cache; fine.
- `protected-mode` = `yes` — good.

## Recommended actions

1. Raise `maxmemory` (or add a replica/shard) so the working set fits — eviction is now degrading hit rate.
2. Investigate fragmentation (`activedefrag` or a rolling restart).
3. Enable AOF if this dataset is more than a pure cache.
4. Review TTLs on the largest keyspace — many keys appear to have no expiry.
