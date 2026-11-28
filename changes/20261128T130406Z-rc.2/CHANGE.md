---
lab6_change:
  id: CHG-20261128T130406Z
  candidate: "itsmlab.local/lab6-candidate:c9d714417486"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: canary
  change_type: standard
  risk: low
  rollback_plan: "Set Caddy to 100/0/0 through its admin API; stable keeps running throughout."
  started: 2026-11-28T13:04:06Z
  finished: 2026-11-28T13:06:00Z
  outcome: promoted
  reason: "shadow and all weighted steps passed; final canary served 381 requests at 50%"
  actions:
    - {at: 2026-11-28T13:04:06Z, action: "keep stable serving while preparing the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T13:04:07Z, action: "start svcdesk-canary with the candidate; health is readiness only", autonomy: closed-loop}
    - {at: 2026-11-28T13:04:07Z, action: "route user requests through nginx shadow; candidate answers are discarded", autonomy: closed-loop}
    - {at: 2026-11-28T13:04:12Z, action: "query Prometheus for canary target health before shadow evaluation", autonomy: read-only}
    - {at: 2026-11-28T13:04:13Z, action: "read shadow SLIs at 3s: 71 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:04:18Z, action: "read shadow SLIs at 9s: 270 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:04:23Z, action: "read shadow SLIs at 14s: 470 searches, 2 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:04:28Z, action: "read shadow SLIs at 19s: 671 searches, 2 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:04:28Z, action: "end shadow phase and restore stable-only routing", autonomy: closed-loop}
    - {at: 2026-11-28T13:04:33Z, action: "read canary counter baselines before 10% step", autonomy: read-only}
    - {at: 2026-11-28T13:04:33Z, action: "set weighted canary step to 10%", autonomy: closed-loop}
    - {at: 2026-11-28T13:04:38Z, action: "read 10% canary SLIs at 3s: 0 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:04:43Z, action: "read 10% canary SLIs at 8s: 20 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:04:49Z, action: "read 10% canary SLIs at 13s: 40 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:04:54Z, action: "read 10% canary SLIs at 19s: 60 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:04:59Z, action: "read 10% canary SLIs at 24s: 80 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:05:04Z, action: "read 10% canary SLIs at 29s: 100 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:05:09Z, action: "read 10% canary SLIs at 34s: 120 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:05:14Z, action: "read 10% canary SLIs at 39s: 140 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:05:19Z, action: "read 10% canary SLIs at 44s: 160 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:05:24Z, action: "read 10% canary SLIs at 49s: 180 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:05:25Z, action: "pause candidate traffic and route all user requests to stable", autonomy: closed-loop}
    - {at: 2026-11-28T13:05:35Z, action: "read canary counter baselines before 50% step", autonomy: read-only}
    - {at: 2026-11-28T13:05:35Z, action: "set weighted canary step to 50%", autonomy: closed-loop}
    - {at: 2026-11-28T13:05:40Z, action: "read 50% canary SLIs at 3s: 0 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:05:45Z, action: "read 50% canary SLIs at 8s: 82 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:05:50Z, action: "read 50% canary SLIs at 13s: 182 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:05:55Z, action: "read 50% canary SLIs at 18s: 281 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:06:00Z, action: "read 50% canary SLIs at 23s: 381 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:06:00Z, action: "set Caddy weights 0/100/0 to promote the candidate", autonomy: closed-loop}
---
# Change record

## Why this change type

This is a standard change within the documented Lab 6 release procedure: the stable service is never restarted,
and the candidate first receives mirrored requests whose answers are discarded. Only after the shadow has enough
completed searches and fresh telemetry does a bounded 10% then 50% canary begin. The practice runs provide evidence
that the same procedure distinguishes dependency failures from candidate regressions. A materially different SLO,
proxy topology, or gate would require normal-change assessment before use.

## Risk and what bounds it

The remaining risk is that monitoring, routing, or the shared kb-index dependency behaves differently from its
observed profile. The shadow protects users from candidate answers, while the first user-facing weight is 10%; both
SLI shares and completed-search throughput are checked at aligned timestamps, and missing, stale, NaN, or reset
evidence cannot pass. Any failed gate restores 100/0/0 in one Caddy admin call. The stable container remains alive
throughout; the measured practice blast radii and their limits are documented in BLAST-RADIUS.md.

## The actions and their autonomy

Starting the canary, changing Caddy weights, promotion, and rollback are closed-loop actions: the script executes
them from this documented plan and its observations. Prometheus reads are read-only; there is no approval prompt,
no invented approval, and no operator action during a run.
