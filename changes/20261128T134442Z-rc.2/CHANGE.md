---
lab6_change:
  id: CHG-20261128T134443Z
  candidate: "itsmlab.local/lab6-candidate:7688bb1483f4"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: flag
  change_type: standard
  risk: low
  rollback_plan: "Set flag svcdesk-2-1 to 0%; verify flagd serves off; stable keeps running throughout."
  started: 2026-11-28T13:44:43Z
  finished: 2026-11-28T13:46:53Z
  outcome: promoted
  reason: "all feature-flag steps passed; svcdesk-2-1 verified on for 100/100 probes"
  actions:
    - {at: 2026-11-28T13:44:43Z, action: "keep stable serving while preparing the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T13:44:44Z, action: "start svcdesk-canary with the candidate; health is readiness only", autonomy: closed-loop}
    - {at: 2026-11-28T13:44:44Z, action: "applied flag svcdesk-2-1 at 2026-11-28T13:44:44Z: 100% -> 0%; reason: dark deployment before routing users to the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T13:44:47Z, action: "verified flag svcdesk-2-1 at 0%: 0/100 OFREP evaluations on", autonomy: read-only}
    - {at: 2026-11-28T13:44:47Z, action: "route users through the candidate with svcdesk-2-1 verified off", autonomy: closed-loop}
    - {at: 2026-11-28T13:44:47Z, action: "applied flag svcdesk-2-1 at 2026-11-28T13:44:47Z: 0% -> 10%; reason: flag ramp step 1; evaluate only feature_flag_variant=on requests", autonomy: closed-loop}
    - {at: 2026-11-28T13:44:51Z, action: "verified flag svcdesk-2-1 at 10%: 6/100 OFREP evaluations on", autonomy: read-only}
    - {at: 2026-11-28T13:44:57Z, action: "read fresh flag-on counter baselines before 10% step", autonomy: read-only}
    - {at: 2026-11-28T13:45:02Z, action: "read 10% flag-on SLIs at 3s: 22 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:45:07Z, action: "read 10% flag-on SLIs at 8s: 46 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:45:12Z, action: "read 10% flag-on SLIs at 13s: 69 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:45:17Z, action: "read 10% flag-on SLIs at 18s: 89 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:45:22Z, action: "read 10% flag-on SLIs at 23s: 113 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:45:27Z, action: "read 10% flag-on SLIs at 28s: 131 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:45:32Z, action: "read 10% flag-on SLIs at 33s: 151 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:45:38Z, action: "read 10% flag-on SLIs at 38s: 172 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:45:43Z, action: "read 10% flag-on SLIs at 44s: 210 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:45:48Z, action: "read 10% flag-on SLIs at 49s: 229 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:45:48Z, action: "applied flag svcdesk-2-1 at 2026-11-28T13:45:48Z: 10% -> 25%; reason: flag ramp step 2; evaluate only feature_flag_variant=on requests", autonomy: closed-loop}
    - {at: 2026-11-28T13:45:49Z, action: "verified flag svcdesk-2-1 at 25%: 19/100 OFREP evaluations on", autonomy: read-only}
    - {at: 2026-11-28T13:45:54Z, action: "read fresh flag-on counter baselines before 25% step", autonomy: read-only}
    - {at: 2026-11-28T13:45:59Z, action: "read 25% flag-on SLIs at 3s: 49 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:46:04Z, action: "read 25% flag-on SLIs at 8s: 99 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:46:10Z, action: "read 25% flag-on SLIs at 13s: 145 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:46:15Z, action: "read 25% flag-on SLIs at 19s: 201 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:46:20Z, action: "read 25% flag-on SLIs at 24s: 253 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:46:20Z, action: "applied flag svcdesk-2-1 at 2026-11-28T13:46:20Z: 25% -> 50%; reason: flag ramp step 3; evaluate only feature_flag_variant=on requests", autonomy: closed-loop}
    - {at: 2026-11-28T13:46:21Z, action: "verified flag svcdesk-2-1 at 50%: 53/100 OFREP evaluations on", autonomy: read-only}
    - {at: 2026-11-28T13:46:26Z, action: "read fresh flag-on counter baselines before 50% step", autonomy: read-only}
    - {at: 2026-11-28T13:46:31Z, action: "read 50% flag-on SLIs at 3s: 100 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:46:37Z, action: "read 50% flag-on SLIs at 8s: 206 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:46:42Z, action: "read 50% flag-on SLIs at 14s: 321 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:46:47Z, action: "read 50% flag-on SLIs at 19s: 422 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:46:52Z, action: "read 50% flag-on SLIs at 24s: 524 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T13:46:52Z, action: "applied flag svcdesk-2-1 at 2026-11-28T13:46:52Z: 50% -> 100%; reason: all configured flag steps passed; promote the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T13:46:53Z, action: "verified flag svcdesk-2-1 at 100%: 100/100 OFREP evaluations on", autonomy: read-only}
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
