---
lab6_change:
  id: CHG-20261128T133812Z
  candidate: "itsmlab.local/lab6-candidate:7688bb1483f4"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: canary
  change_type: standard
  risk: low
  rollback_plan: "Set Caddy to 100/0/0 through its admin API; stable keeps running throughout."
  started: 2026-11-28T13:38:12Z
  finished: 2026-11-28T13:40:08Z
  outcome: promoted
  reason: "shadow and all weighted canary steps passed; final canary served 350 requests at 50%"
  actions:
    - {at: 2026-11-28T13:38:13Z, action: "keep stable serving while preparing the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T13:38:15Z, action: "start svcdesk-canary with the candidate; health is readiness only", autonomy: closed-loop}
    - {at: 2026-11-28T13:38:15Z, action: "route user requests through nginx shadow; candidate answers are discarded", autonomy: closed-loop}
    - {at: 2026-11-28T13:38:20Z, action: "query Prometheus for canary target health before shadow evaluation", autonomy: read-only}
    - {at: 2026-11-28T13:38:20Z, action: "read shadow SLIs at 3s: 9 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:38:25Z, action: "read shadow SLIs at 8s: 209 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:38:30Z, action: "read shadow SLIs at 13s: 409 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:38:35Z, action: "read shadow SLIs at 18s: 608 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:38:35Z, action: "end shadow phase and restore stable-only routing", autonomy: closed-loop}
    - {at: 2026-11-28T13:38:41Z, action: "read fresh canary counter baselines before 10% step", autonomy: read-only}
    - {at: 2026-11-28T13:38:41Z, action: "set weighted canary step to 10%", autonomy: closed-loop}
    - {at: 2026-11-28T13:38:46Z, action: "read 10% canary SLIs at 3s: 16 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:38:51Z, action: "read 10% canary SLIs at 8s: 26 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:38:56Z, action: "read 10% canary SLIs at 13s: 46 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:39:01Z, action: "read 10% canary SLIs at 18s: 66 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:39:06Z, action: "read 10% canary SLIs at 23s: 86 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:39:11Z, action: "read 10% canary SLIs at 28s: 106 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:39:16Z, action: "read 10% canary SLIs at 33s: 126 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:39:22Z, action: "read 10% canary SLIs at 38s: 146 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:39:27Z, action: "read 10% canary SLIs at 44s: 166 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:39:32Z, action: "read 10% canary SLIs at 49s: 186 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:39:32Z, action: "pause candidate traffic and route all user requests to stable", autonomy: closed-loop}
    - {at: 2026-11-28T13:39:42Z, action: "read fresh canary counter baselines before 50% step", autonomy: read-only}
    - {at: 2026-11-28T13:39:42Z, action: "set weighted canary step to 50%", autonomy: closed-loop}
    - {at: 2026-11-28T13:39:47Z, action: "read 50% canary SLIs at 3s: 0 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:39:52Z, action: "read 50% canary SLIs at 8s: 50 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:39:57Z, action: "read 50% canary SLIs at 13s: 150 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:40:02Z, action: "read 50% canary SLIs at 18s: 250 searches, 2 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:40:08Z, action: "read 50% canary SLIs at 23s: 350 searches, 2 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:40:08Z, action: "set Caddy weights 0/100/0 to promote the candidate", autonomy: closed-loop}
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
