---
lab6_change:
  id: CHG-20261128T171033Z
  candidate: "itsmlab.local/lab6-candidate:3b62d5ffdf6b"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: flag
  change_type: standard
  risk: low
  rollback_plan: "Set flag svcdesk-2-1 to 0%; verify flagd serves off; stable keeps running throughout."
  started: 2026-11-28T17:10:33Z
  finished: 2026-11-28T17:12:48Z
  outcome: promoted
  reason: "all feature-flag steps passed; svcdesk-2-1 verified on for 100/100 probes"
  actions:
    - {at: 2026-11-28T17:10:33Z, action: "keep stable serving while preparing the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T17:10:34Z, action: "start svcdesk-canary with the candidate; health is readiness only", autonomy: closed-loop}
    - {at: 2026-11-28T17:10:34Z, action: "applied flag svcdesk-2-1 at 2026-11-28T17:10:34Z: 100% -> 0%; reason: dark deployment before routing users to the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T17:10:38Z, action: "verified flag svcdesk-2-1 at 0%: 0/100 OFREP evaluations on", autonomy: read-only}
    - {at: 2026-11-28T17:10:38Z, action: "route users through the candidate with svcdesk-2-1 verified off", autonomy: closed-loop}
    - {at: 2026-11-28T17:10:39Z, action: "applied flag svcdesk-2-1 at 2026-11-28T17:10:39Z: 0% -> 10%; reason: flag ramp step 1; evaluate only feature_flag_variant=on requests", autonomy: closed-loop}
    - {at: 2026-11-28T17:10:40Z, action: "verified flag svcdesk-2-1 at 10%: 6/100 OFREP evaluations on", autonomy: read-only}
    - {at: 2026-11-28T17:10:45Z, action: "read fresh flag-on counter baselines before 10% step", autonomy: read-only}
    - {at: 2026-11-28T17:10:51Z, action: "read 10% flag-on SLIs at 3s: 16 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:10:56Z, action: "read 10% flag-on SLIs at 9s: 31 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:11:01Z, action: "read 10% flag-on SLIs at 14s: 50 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:11:06Z, action: "read 10% flag-on SLIs at 19s: 62 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:11:11Z, action: "read 10% flag-on SLIs at 24s: 77 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:11:16Z, action: "read 10% flag-on SLIs at 29s: 91 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:11:21Z, action: "read 10% flag-on SLIs at 34s: 109 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:11:27Z, action: "read 10% flag-on SLIs at 39s: 129 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:11:32Z, action: "read 10% flag-on SLIs at 45s: 148 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:11:37Z, action: "read 10% flag-on SLIs at 50s: 164 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:11:37Z, action: "applied flag svcdesk-2-1 at 2026-11-28T17:11:37Z: 10% -> 25%; reason: flag ramp step 2; evaluate only feature_flag_variant=on requests", autonomy: closed-loop}
    - {at: 2026-11-28T17:11:41Z, action: "verified flag svcdesk-2-1 at 25%: 28/100 OFREP evaluations on", autonomy: read-only}
    - {at: 2026-11-28T17:11:46Z, action: "read fresh flag-on counter baselines before 25% step", autonomy: read-only}
    - {at: 2026-11-28T17:11:56Z, action: "read 25% flag-on SLIs at 8s: 96 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:12:01Z, action: "read 25% flag-on SLIs at 13s: 146 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:12:06Z, action: "read 25% flag-on SLIs at 18s: 198 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:12:12Z, action: "read 25% flag-on SLIs at 23s: 254 searches, 1 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:12:12Z, action: "applied flag svcdesk-2-1 at 2026-11-28T17:12:12Z: 25% -> 50%; reason: flag ramp step 3; evaluate only feature_flag_variant=on requests", autonomy: closed-loop}
    - {at: 2026-11-28T17:12:13Z, action: "verified flag svcdesk-2-1 at 50%: 37/100 OFREP evaluations on", autonomy: read-only}
    - {at: 2026-11-28T17:12:18Z, action: "read fresh flag-on counter baselines before 50% step", autonomy: read-only}
    - {at: 2026-11-28T17:12:23Z, action: "read 50% flag-on SLIs at 3s: 98 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:12:28Z, action: "read 50% flag-on SLIs at 8s: 203 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:12:34Z, action: "read 50% flag-on SLIs at 13s: 295 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:12:39Z, action: "read 50% flag-on SLIs at 19s: 399 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:12:44Z, action: "read 50% flag-on SLIs at 24s: 496 searches, 0 errors, 0 slow", autonomy: read-only}
    - {at: 2026-11-28T17:12:44Z, action: "applied flag svcdesk-2-1 at 2026-11-28T17:12:44Z: 50% -> 100%; reason: all configured flag steps passed; promote the candidate", autonomy: closed-loop}
    - {at: 2026-11-28T17:12:48Z, action: "verified flag svcdesk-2-1 at 100%: 100/100 OFREP evaluations on", autonomy: read-only}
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
