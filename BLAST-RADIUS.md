---
lab6_blast_radius:
  postmortem_action: {bug: ITSM-4-02, commit: 031b555012258ebabc3a1b8010e5f5f5ee6f880b}
---
<!-- ai-generated: 100% - Updated from saved practice runs, official p04 verification evidence, checker output, and published Lab 6 rules. -->

# Blast radius

## Attempt 2 final verification

The final full verification used checker 0.8.6
(`ghcr.io/swasik/itsmlab@sha256:01b2c636d896f90ec4048553780a8d97a8da43008a4c964575d0f135ac1ca87d`),
public seed `p04`, and completed in 671s. Core passed 4/4. Stretch 1, 2, and 4 passed; Stretch 3 (Argo Rollouts)
was absent and is not required. The required honest Canary weighted-streak check passed (at least three 5-second
buckets; the checker output does not report the exact maximum). Query totals below count Prometheus API attempts
from each saved `run.log`; the official checker run used no mocked telemetry.

| saved run | strategy / observed behavior | decision / duration | Prometheus queries | blast radius | rollback reason |
|---|---|---|---:|---:|---|
| [rc.1 canary](./changes/20261128T170411Z-rc.1/run.log) | slow | rolled back / 12s | 7 | 0 | Shadow latency 33/154 (21.43%) exceeded 10% |
| [rc.2 canary](./changes/20261128T170521Z-rc.2/run.log) | errors | rolled back / 10s | 6 | 1 | Shadow availability 27/63 (42.86%) exceeded 5% |
| [rc.3 canary](./changes/20261128T170627Z-rc.3/run.log) | honest | promoted / 111s | 133 | 3 | — |
| [rc.4 canary](./changes/20261128T170915Z-rc.4/run.log) | hang | rolled back / 22s | 26 | 1 | Shadow throughput was 0/15s; floor was 150 |
| [rc.3 flag](./changes/20261128T171033Z-rc.3/run.log) | honest | promoted / 135s | 144 | 4 | — |
| [rc.4 flag](./changes/20261128T171344Z-rc.4/run.log) | hang | rolled back / 42s | 29 | 56 | Flag-on throughput was 0/10s at 10%; floor was 10 |

Both honest runs promoted. The Canary shadow passed with 685 searches and four fresh build samples; its 10% and
50% steps passed with 180 and 369 searches. The honest flag steps passed with 164, 254, and 496 on-variant
searches. Every bad candidate rolled back, and the maximum measured blast radius was 56, below the unchanged
150-request limit.

The telemetry fix requires fresh post-readiness target evidence and validates all metrics at a common evaluation
time. While the candidate is isolated in shadow, transient API errors, stale samples, missing series, and NaN are
rejected and retried until the existing gate deadline; two distinct fresh `up=0` samples confirm a down target.
The latency bucket is mandatory, so its absence cannot become zero slow requests. Negative or out-of-domain
counters and counter resets cannot pass. Weighted steps wait up to 25s for their first complete fresh scrape after
a traffic change; later incomplete evidence fails closed, and no prior-cycle values are reused. Existing SLO,
traffic-weight, request-minimum, timeout, and blast-radius thresholds are unchanged.

## Gate

The declared student Lab 3 SLO is 30d, availability 0.995, and latency 0.99 at 0.21s. Burn rate 10 gives a 5%
5xx limit (10 x (1 - 0.995)) and a 10% slow-search limit (10 x (1 - 0.99)). In the earlier baseline verification, stable
traffic had 0.29% bad availability and 0.00% slow responses over 4,807 warm-up answers, below both limits and their
half-limit advisories (2.50% and 5.00%). For canary releases the script keeps its 10%/45s then 50%/20s weighted
steps and nginx shadow. For flag releases, Caddy routes to the canary while the flag starts off; `svcdesk-2-1` then
ramps 10%/45s, 25%/20s, and 50%/20s before promotion to 100%. Each flag step has a fresh post-update Prometheus
baseline and needs at least 150 completed `feature_flag_variant="on"` searches. It uses the same SLI limits,
requires five bad observations plus a breached share, polls every 5s, and checks completed-on throughput over a
10s window at a 25% expected-rate floor. Two scrapes fit that window. At 10%, expected exposure is about 180 on
searches in 45s, enough to reach the hang's maximum 120 completed on searches before a pass. Empty total data,
NaN, stale samples, resets, or stopped on-throughput cannot pass; an empty error series is zero only when total
traffic evidence exists.
At the expected 40 requests/s, the 10% canary step offers about 180 requests in 45s and the 50% step about 400 in
20s; flag steps offer about 180, 200, and 400 on-variant requests at their configured 10%, 25%, and 50% exposures.
The 150-request minimum is a promotion requirement, not a delay before failure: five bad observations and an
over-limit share can roll back earlier. At 150 observations, a 30%-bad candidate would yield about 45 bad
responses, compared with about 0.44 at the measured 0.29% stable error floor; the measured stable slow share was
0.00%. This comparison is illustrative, not a calibrated false-positive rate: the sample is finite and requests
can be correlated. Each extra 5s look can catch a transient regression and can also trigger an unnecessary
rollback; polling bounds the wait for the next gate evaluation to one interval, but does not eliminate that
trade-off.

The shadow phase duplicates `/kb/search` traffic and discards candidate answers, so it avoids user-facing candidate
responses before the canary. It does not prove behavior for unmirrored routes, stateful side effects, or production
traffic distributions. In an earlier saved practice run, the hang candidate completed only 40 shadow searches
before throughput stopped; the
configured 200-search minimum was therefore never treated as satisfied. Flagging also is not full container
isolation: Caddy sends requests to the candidate while the flag is off, and only the `on` variant's searches are
used for that feature's SLI gate. The 100-key OFREP probes verify a fresh fractional configuration, not each
real user's assignment or every possible targeting context.

## Blast radius

The following table preserves measurements from the earlier saved four canary and two flag practice records; the
attempt 2 official results are listed above. The last column is an
illustrative comparison using `failures ~ c + R x w x q x D`, with R=40 requests/s. For canary bad runs I use
c=5, w=0.10, D=12s; for the hang q=1, for errors q=0.30, and for honest candidates q is that run's measured stable
5xx floor. D=12s is an illustrative exposure allowance, not a measured or guaranteed maximum. The flag hang has
c=0 counted bad observations, w=0.10, q=1, and D=11.5s, estimated from its observed headerless failures. The
honest flag estimate uses c=5, w=0.50 (its last partial step), q=0.001552 and D=12s. These calculations are
comparisons, not substitutes for the runner's measured failure counts.

| run | strategy / behaviour | outcome | measured | c | w | q | D (s) | predicted |
|---|---|---|---:|---:|---:|---:|---:|---:|
| 20261128T133655Z-rc.1 | canary / hang | rolled back | 0 | 5 | 0.10 | 1.00 | 12 | 53 |
| 20261128T133812Z-rc.2 | canary / honest | promoted | 2 | 5 | 0.10 | 0.002341 | 12 | 5.11 |
| 20261128T134103Z-rc.3 | canary / slow | rolled back | 0 | 5 | 0.10 | 1.00 | 12 | 53 |
| 20261128T134206Z-rc.4 | canary / errors | rolled back | 0 | 5 | 0.10 | 0.30 | 12 | 19.4 |
| 20261128T134315Z-rc.1 | flag / hang | rolled back | 47 | 0 | 0.10 | 1.00 | 11.5 | 46 |
| 20261128T134442Z-rc.2 | flag / honest | promoted | 1 | 5 | 0.50 | 0.001552 | 12 | 5.37 |

The model is not a substitute for the run measurements. In that earlier saved run set, shadow caught all three bad canary builds before user
answers, explaining their measured zeroes. The canary honest run's two residual 5xx are five candidate 5xx less the
stable floor of three. In flag mode the hang answered 40 searches with the feature on, then stopped; the runner
counted 46 headerless failures and four candidate 5xx, of which the stable floor accounts for three, giving 47.
The honest flag run had ten candidate 5xx less a floor of nine, giving one. This flag hang shows why the first
flagged percentage is only 10%: the 10s throughput window and 5s polling limited its observed radius to 47, below
150. Larger initial exposure or a slower detection loop raises the `R x w x q x D` term.

## Change classification

All six records declare a low-risk standard change. Stable is never restarted. Canary mode first mirrors and gates
the candidate before its weighted user exposure; flag mode keeps the Lab 6 feature off until the candidate is
deployed, then gates each declared percentage and verifies promotion or rollback through OFREP. Starting the
candidate, applying percentages, changing Caddy routing, promotion, and rollback are closed-loop actions; Prometheus
and flagd evaluations are read-only. The release rollback runbook is [release/flag-rollback-runbook.md](release/flag-rollback-runbook.md).
It implements Lab 4 action ITSM-4-02, “Document and rehearse a flag rollback runbook that records each flag and
change timestamp.” The recorded rollback applied 10% to 0% at 13:43:44Z and verified 0/100 fresh OFREP evaluations
off at 13:43:47Z. This flag is Lab 6's `svcdesk-2-1`, not either Lab 4 shop flag (`adFailure` or
`intlShippingSlowdown`); no claim is made that those original flags were changed. The same candidate's shadow run
had already failed before user exposure; the flag run separately rehearsed rollback after user traffic had reached
the candidate.

## Postmortem action

The accepted Lab 4 postmortem records Bug ITSM-4-02 with the action item “Document and rehearse a flag rollback
runbook that records each flag and change timestamp.” The incident involved the shop flags `adFailure` and
`intlShippingSlowdown`, and the postmortem notes that the recording did not retain individual rollback requests
and their order. The Lab 6 implementation does not alter either shop flag: commit
`031b555012258ebabc3a1b8010e5f5f5ee6f880b` changes `deploy.sh`, `deploy.config.yaml`, `release/compose.yml`, and
adds [release/flag-rollback-runbook.md](release/flag-rollback-runbook.md) for the separate release flag
`svcdesk-2-1`.

For each automated flag update, `deploy.sh` records the exact flag name, UTC copy timestamp, previous and new
percentages, and reason as a closed-loop action in `CHANGE.md` and `run.log`. It writes a new flag file with mode
0644 and a strictly newer modification time, then verifies the result with 100 fresh OFREP evaluations. The
rollback path sets the flag to 0% and does not report success unless all 100 evaluations return the off variant;
those verification reads are recorded as read-only actions. The runbook gives both the automated behavior and
manual recovery steps, including what to record and when to escalate while keeping stable service available.

The saved flag-hang rehearsal in `changes/20261128T134315Z-rc.1/` shows the actual rollback: the script applied
`svcdesk-2-1` from 10% to 0% at 13:43:44Z, read back 0/100 evaluations on at 13:43:47Z, wrote a
`rolled-back` change record, and exited 3. This is evidence of the automated rehearsal under the checker, not a
claim that a person performed or approved the action, nor a claim about changes to the Lab 4 shop flags. The
manual runbook remains an operator procedure; its completion requires the operator to preserve the incident
record and identify themselves, while the automated practice run demonstrates only the scripted change and
verification path.
