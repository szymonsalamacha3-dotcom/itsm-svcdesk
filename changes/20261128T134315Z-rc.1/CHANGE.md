---
lab6_change:
  id: CHG-20261128T134315Z
  candidate: "itsmlab.local/lab6-candidate:c32922f9af82"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: flag
  change_type: standard
  risk: low
  rollback_plan: "Set flag svcdesk-2-1 to 0%; verify flagd serves off; stable keeps running throughout."
  started: 2026-11-28T13:43:15Z
  finished: 2026-11-28T13:43:48Z
  outcome: rolled-back
  reason: "flag-on throughput stopped at 10%: 0 completed in 10s, expected at least 10"
  actions:
    - {at: 2026-11-28T13:43:15Z, action: "keep stable serving while preparing the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T13:43:16Z, action: "start svcdesk-canary with the candidate; health is readiness only", autonomy: closed-loop}
    - {at: 2026-11-28T13:43:16Z, action: "applied flag svcdesk-2-1 at 2026-11-28T13:43:16Z: 100% -> 0%; reason: dark deployment before routing users to the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T13:43:20Z, action: "verified flag svcdesk-2-1 at 0%: 0/100 OFREP evaluations on", autonomy: read-only}
    - {at: 2026-11-28T13:43:20Z, action: "route users through the candidate with svcdesk-2-1 verified off", autonomy: closed-loop}
    - {at: 2026-11-28T13:43:20Z, action: "applied flag svcdesk-2-1 at 2026-11-28T13:43:20Z: 0% -> 10%; reason: flag ramp step 1; evaluate only feature_flag_variant=on requests", autonomy: closed-loop}
    - {at: 2026-11-28T13:43:24Z, action: "verified flag svcdesk-2-1 at 10%: 13/100 OFREP evaluations on", autonomy: read-only}
    - {at: 2026-11-28T13:43:29Z, action: "read fresh flag-on counter baselines before 10% step", autonomy: read-only}
    - {at: 2026-11-28T13:43:34Z, action: "read 10% flag-on SLIs at 3s: 14 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:43:39Z, action: "read 10% flag-on SLIs at 8s: 32 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:43:44Z, action: "read 10% flag-on SLIs at 13s: 32 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:43:44Z, action: "applied flag svcdesk-2-1 at 2026-11-28T13:43:44Z: 10% -> 0%; reason: rollback: flag-on throughput stopped at 10%: 0 completed in 10s, expected at least 10", autonomy: closed-loop}
    - {at: 2026-11-28T13:43:47Z, action: "verified flag svcdesk-2-1 at 0%: 0/100 OFREP evaluations on", autonomy: read-only}
---
# Change record

## Why this change type

This is a standard change in the documented Lab 6 procedure. The stable container remains running; the candidate is
put in place with the feature off, then receives bounded 10%, 25%, and 50% exposure before promotion to 100%.
Every flag update records the name, UTC copy timestamp, previous and new percentage, reason, and an OFREP read-back
in this record. The release rollback runbook is release/flag-rollback-runbook.md.

## Risk and what bounds it

The risk is a candidate regression, flagd failing to reload, or shared dependency behavior changing. Each step gates
only candidate searches whose feature_flag_variant is on, using aligned Prometheus counters, fresh baselines, SLO
shares, and an on-search throughput floor. Empty, stale, NaN, reset, or inadequate evidence cannot pass. A rollback
sets svcdesk-2-1 to 0%, checks 100 fresh OFREP evaluations are off, and leaves the stable service running. The
checker observes user answers independently; no candidate-specific identity is used by the gate.

## The actions and their autonomy

Starting the candidate, applying the predeclared flag percentages, promoting, and rolling back are closed-loop
actions. The flagd OFREP evaluations and Prometheus reads are read-only verification. No approval or operator action
during a run is claimed.
