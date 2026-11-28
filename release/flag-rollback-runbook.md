<!-- ai-generated: 100% - Written from the Lab 4 ITSM-4-02 action and the implemented Lab 6 flagd workflow. -->

# Feature-flag rollback runbook

## Scope and flag identity

This runbook covers only the Lab 6 release flag `svcdesk-2-1` served by flagd v0.17.0. It does not change or
describe changes to the Lab 4 shop flags `adFailure` or `intlShippingSlowdown`. The Lab 4 recording identified
those flags from service telemetry but did not preserve individual switch-off calls or their order.

## Automated rollback during a release

1. Leave `svcdesk-stable` running. Do not restart Caddy, the stable service, or `kb-index`.
2. On any failed SLO, stale/empty telemetry, missing throughput, counter reset, or flag read-back, stop increasing
   the flag and set `svcdesk-2-1` to 0%. The release script applies the fractional rule through `docker compose cp`,
   sets the file mode to `0644`, and advances its modification time strictly beyond the preceding update.
3. Before reporting rollback, query flagd's OFREP evaluation endpoint with 100 unique targeting keys. All 100
   results must contain boolean `value: false`; a failed request, wrong value, or partial result is not success.
   The deploy script records the applied percentage and this read-only verification in `CHANGE.md` and `run.log`.
   It exits with status 3 only after that verification succeeds. If the rollback cannot be verified, it exits as an
   error without claiming an outcome; keep stable serving and escalate for operator intervention.
4. Preserve the run directory and review every `actions` entry in `CHANGE.md`: `at` is the UTC time the copy
   completed, and the action text states the exact flag, previous and new percentage, and reason.

## Manual recovery if the controller cannot complete

Run from the Compose project directory. Keep the stable service available and use a new file for every update:

```bash
previous=$(mktemp)
next=$(mktemp)
docker compose cp flagd:/etc/flagd/flags.json "$previous"
previous_mtime=$(stat -c %Y "$previous")
jq -n '{flags: {"svcdesk-2-1": {state: "ENABLED", variants: {on: true, off: false},
  defaultVariant: "off", targeting: {fractional: [["on", 0], ["off", 100]]}}}}' >"$next"
chmod 644 "$next"
now=$(date -u +%s)
next_mtime=$((now + 2))
if (( next_mtime <= previous_mtime )); then next_mtime=$((previous_mtime + 1)); fi
touch -m -d "@$next_mtime" "$next"
docker compose cp "$next" flagd:/etc/flagd/flags.json
applied_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
rm -f "$previous" "$next"
```

Then verify 100 fresh OFREP evaluations for `svcdesk-2-1`, each with a distinct `context.targetingKey`; every response
must have boolean `value: false`. Record the UTC copy time, previous and new percentages, reason, probe result, and
operator in the incident/change record before closing the event. If any evaluation is on, malformed, or unavailable,
do not claim a rollback: keep the stable service running and escalate. The automated release gate uses the same
read-back rule and writes its verified event directly into its generated change record.

## Lab 4 action distinction

ITSM-4-02 asks for a flag rollback runbook that records each flag and change timestamp. The Lab 4 incident involved
shop flags `adFailure` and `intlShippingSlowdown`; its postmortem specifically says individual rollback requests and
their ordering were absent from the recording. Lab 6's `svcdesk-2-1` is a separate release-safety flag and is not
one of those shop flags. This runbook implements timestamped rollback practice for the Lab 6 flag without asserting
that either Lab 4 flag was switched.
