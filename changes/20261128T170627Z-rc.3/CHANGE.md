---
lab6_change:
  id: CHG-20261128T170627Z
  candidate: "itsmlab.local/lab6-candidate:3b62d5ffdf6b"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: canary
  change_type: standard
  risk: low
  rollback_plan: "Set Caddy to 100/0/0 through its admin API; stable keeps running throughout."
  started: 2026-11-28T17:06:27Z
  finished: 2026-11-28T17:08:18Z
  outcome: promoted
  reason: "shadow and all weighted canary steps passed; final canary served 369 requests at 50%"
  actions:
    - {at: 2026-11-28T17:06:28Z, action: "keep stable serving while preparing the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T17:06:30Z, action: "start svcdesk-canary with the candidate; health is readiness only", autonomy: closed-loop}
    - {at: 2026-11-28T17:06:30Z, action: "route user requests through nginx shadow; candidate answers are discarded", autonomy: closed-loop}
    - {at: 2026-11-28T17:06:35Z, action: "query Prometheus for canary target health before shadow evaluation", autonomy: read-only}
    - {at: 2026-11-28T17:06:35Z, action: "read shadow SLIs at 3s: 85 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:06:40Z, action: "read shadow SLIs at 8s: 285 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:06:45Z, action: "read shadow SLIs at 13s: 484 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:06:50Z, action: "read shadow SLIs at 18s: 685 searches, 2 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:06:50Z, action: "end shadow phase and restore stable-only routing", autonomy: closed-loop}
    - {at: 2026-11-28T17:06:56Z, action: "read fresh canary counter baselines before 10% step", autonomy: read-only}
    - {at: 2026-11-28T17:06:56Z, action: "set weighted canary step to 10%", autonomy: closed-loop}
    - {at: 2026-11-28T17:07:01Z, action: "read 10% canary SLIs at 3s: 0 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:07:06Z, action: "read 10% canary SLIs at 8s: 20 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:07:11Z, action: "read 10% canary SLIs at 13s: 40 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:07:16Z, action: "read 10% canary SLIs at 18s: 60 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:07:21Z, action: "read 10% canary SLIs at 23s: 80 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:07:27Z, action: "read 10% canary SLIs at 28s: 100 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:07:32Z, action: "read 10% canary SLIs at 34s: 120 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:07:37Z, action: "read 10% canary SLIs at 39s: 140 searches, 2 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:07:42Z, action: "read 10% canary SLIs at 44s: 160 searches, 2 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:07:47Z, action: "read 10% canary SLIs at 49s: 180 searches, 2 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:07:47Z, action: "pause candidate traffic and route all user requests to stable", autonomy: closed-loop}
    - {at: 2026-11-28T17:07:52Z, action: "read fresh canary counter baselines before 50% step", autonomy: read-only}
    - {at: 2026-11-28T17:07:52Z, action: "set weighted canary step to 50%", autonomy: closed-loop}
    - {at: 2026-11-28T17:07:58Z, action: "read 50% canary SLIs at 3s: 0 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:08:03Z, action: "read 50% canary SLIs at 9s: 69 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:08:08Z, action: "read 50% canary SLIs at 14s: 169 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:08:13Z, action: "read 50% canary SLIs at 19s: 269 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:08:18Z, action: "read 50% canary SLIs at 24s: 369 searches, 2 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:08:18Z, action: "set Caddy weights 0/100/0 to promote the candidate", autonomy: closed-loop}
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
