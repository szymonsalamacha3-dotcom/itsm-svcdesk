---
lab6_change:
  id: CHG-20261128T170915Z
  candidate: "itsmlab.local/lab6-candidate:2d64593ffa22"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: canary
  change_type: standard
  risk: low
  rollback_plan: "Set Caddy to 100/0/0 through its admin API; stable keeps running throughout."
  started: 2026-11-28T17:09:15Z
  finished: 2026-11-28T17:09:37Z
  outcome: rolled-back
  reason: "shadow candidate throughput stopped: 0 completed in 15s, expected at least 150"
  actions:
    - {at: 2026-11-28T17:09:15Z, action: "keep stable serving while preparing the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T17:09:16Z, action: "start svcdesk-canary with the candidate; health is readiness only", autonomy: closed-loop}
    - {at: 2026-11-28T17:09:16Z, action: "route user requests through nginx shadow; candidate answers are discarded", autonomy: closed-loop}
    - {at: 2026-11-28T17:09:21Z, action: "query Prometheus for canary target health before shadow evaluation", autonomy: read-only}
    - {at: 2026-11-28T17:09:22Z, action: "read shadow SLIs at 3s: 55 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:09:27Z, action: "read shadow SLIs at 9s: 66 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:09:32Z, action: "read shadow SLIs at 14s: 66 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:09:37Z, action: "read shadow SLIs at 19s: 66 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:09:37Z, action: "set Caddy weights 100/0/0 to roll back", autonomy: closed-loop}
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
