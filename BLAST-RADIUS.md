<!-- ai-generated: 100% - Drafted with AI from the saved practice evidence and official release rules. -->

# Blast radius

## Gate

This release uses the declared student Lab 3 baseline: a 30d window, availability objective 0.995, and latency objective 0.99 at 0.21 seconds. The configured burn-rate limits produce a 5% 5xx ceiling (10 x (1 - 0.995)) and a 10% slow-search ceiling (10 x (1 - 0.99)). The measured stable traffic was better: 0.27% bad availability and 0.02% over-threshold latency across 4,804 warm-up answers. These are below both the limits and their half-limit advisory values (2.50% and 5.00%), so there was no stable-vs-gate warning. A step cannot pass without 150 canary searches; at 40 searches/s, the 10% step sees about 180 in 45 seconds and the 50% step about 400 in 20 seconds. The gate checks every 5 seconds and requires five bad observations as well as a breached share before failing on errors or latency. Shadow must first collect 200 completed searches and fresh build samples; its throughput check catches a green-health hang that stops serving searches. Empty error data is zero errors only when total-request data is present; absent total data, NaN, resets, stale samples, or insufficient requests fail closed. This favors a safe rollback over promoting on missing evidence.

## Blast radius

The four saved run records report measured blast radii of 0, 1, 0, and 0. The comparison below applies the lecture's approximate formula, failures ~ c + R x w x q x D, with c=5 observations, R=40 searches/s, the first user-facing weight w=0.10, and a common illustrative reaction interval D=12s. q is the user-failure share: 1 for a hang or a slow request timing out, 0.30 for the errors behavior, and 0.0027 for the observed stable 5xx floor. These estimates (not additional measured failures) are 53, 53, 19.4, and 5.13 respectively.

| run | behaviour | outcome | measured blast radius | c | w | q | D (s) | predicted |
|---|---|---|---:|---:|---:|---:|---:|---:|
| 20261128T130248Z-rc.1 | hang | rolled back | 0 | 5 | 0.10 | 1.00 | 12 | 53 |
| 20261128T130406Z-rc.2 | honest | promoted | 1 | 5 | 0.10 | 0.0027 | 12 | 5.13 |
| 20261128T130655Z-rc.3 | slow | rolled back | 0 | 5 | 0.10 | 1.00 | 12 | 53 |
| 20261128T130802Z-rc.4 | errors | rolled back | 0 | 5 | 0.10 | 0.30 | 12 | 19.4 |

The model describes exposure if a bad build receives user traffic while the gate accumulates evidence; the zeroes for bad candidates are lower because nginx shadow caught them before user answers. Shadow counted 40 searches for the hang, 411 for slow, and 209 for errors, while none of those candidates answered a user request. The honest run accumulated 825 shadow searches before user exposure, then promoted through weighted steps; its one residual failure is the candidate 5xx count after subtracting the stable floor. A larger first weight, longer query window, or slower 5-second loop raises the R x w x q x D term, potentially toward the 150 ceiling. The measured evidence, rather than the approximate formula, is authoritative for these runs.

## Change classification

All four generated records classify this as a low-risk standard change: it follows the same documented, bounded process, preserves the stable service, begins with discarded shadow answers, and has a direct Caddy-admin rollback to 100/0/0. Starting the candidate, changing routing weights, promotion, and rollback are closed-loop actions because the script takes them from the predeclared plan and gate results. Prometheus reads are read-only; no human approval occurred or is claimed. In a production release I would require a person to approve the initial user-facing weight and final promotion when dependency health, traffic representativeness, or telemetry quality was uncertain, and would page an operator on a rollback or stale metrics. The practice verifies this course traffic and stack, not production behavior; the checker also reports no accepted Lab 3 submission receipt in this checkout, despite the declared student baseline matching the working tree.
