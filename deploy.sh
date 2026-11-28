#!/usr/bin/env bash
# ai-generated: 85% - assistant adapted the official skeleton with fail-closed canary, shadow, and flag gates
#
# deploy.sh - shadow/canary and fractional-flag releases with fail-closed SLO and throughput gates.
#
# The script reads deploy.config.yaml, validates the candidate in nginx shadow traffic before any user exposure,
# and then evaluates both SLOs and request progress using timestamp-aligned Prometheus samples.
#
#   ./deploy.sh <candidate image reference>          # e.g. ghcr.io/swasik/svcdesk-v2-seeded:2.1.0-rc.1
#
# Exit status (R-15): 0 = promoted, 3 = rolled back; 1 = the script failed (a run without an outcome).
#
# Run by the course (itsmlab release 6, itsmlab verify 6, the grader): inside the checker image, on your stack's
# network, with stdin at end-of-file and every variable of R-13 set. Run by hand: on your machine against the stack
# you started with `docker compose -f release/compose.yml up -d --wait`, with the defaults below. By hand it needs
# bash 4 or newer, curl, jq, yq v4 (https://github.com/mikefarah/yq) and docker with Compose v2, as the checker
# image has; nothing else. It never reads stdin: nobody is there to answer (R-12).
set -euo pipefail

if [ -z "${BASH_VERSINFO:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
  echo "deploy.sh: needs bash 4 or newer (macOS ships 3.2: brew install bash, or run it with itsmlab release 6)" >&2
  exit 1
fi

# --- arguments ----------------------------------------------------------------------------------------------------
if [[ $# -ne 1 || -z ${1:-} || $1 == -* ]]; then
  echo "usage: ./deploy.sh <candidate image reference>" >&2
  exit 1
fi
CANDIDATE=$1                               # the reference exactly as given: it goes into CHANGE.md verbatim (R-25)

# --- environment (R-13); the defaults are for running by hand -----------------------------------------------------
# COMPOSE_FILE: the course sets your stack plus its override; use `docker compose` without -f and -p.
export COMPOSE_FILE=${COMPOSE_FILE:-release/compose.yml}
# COMPOSE_PROJECT_NAME: the course sets it. Unset, Compose takes `name:` from release/compose.yml (svcdesk-release
# in the template), which is the project `docker compose -f release/compose.yml up` started. Leave it unset by hand
# unless you started the stack with -p.
# PROMETHEUS_URL: the course sets http://prometheus:9090. By hand: the port release/compose.yml publishes.
PROMETHEUS_URL=${PROMETHEUS_URL:-http://127.0.0.1:${PROMETHEUS_PORT:-9090}}
# CADDY_ADMIN_URL: the course sets http://edge:2019. By hand it is unset, because the template does not publish the
# admin API on your machine (and should not: it can reconfigure the proxy). Unset, every admin call runs curl
# INSIDE the edge container, `docker compose exec -T edge curl http://127.0.0.1:2019/...`: the same API, reached
# from where it listens. Set it yourself only if you publish the port on loopback and point it there.
CADDY_ADMIN_URL=${CADDY_ADMIN_URL:-}
CADDY_SERVICE=${CADDY_SERVICE:-edge}       # the compose service that runs caddy:2.11.4 (exec mode only)
# RELEASE_RECORD_DIR: the course gives an empty directory per run. By hand: a new temporary directory, printed at
# the end (never under changes/: that is for the four runs `itsmlab verify 6 --save` records, R-26).
if [[ -z ${RELEASE_RECORD_DIR:-} ]]; then
  RELEASE_RECORD_DIR=$(mktemp -d "${TMPDIR:-/tmp}/lab6-change.XXXXXX")
fi
RELEASE_STRATEGY=${RELEASE_STRATEGY:-canary}   # canary, or flag in Stretch 2's runs (R-31)
CONFIG_FILE=${CONFIG_FILE:-deploy.config.yaml}

# --- logging and time -----------------------------------------------------------------------------------------------
# Everything the script says goes to stderr, so that helpers can print values on stdout for $(...). The course keeps
# both streams as run.log (R-26): say what you read and what you decided, with the numbers.
log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

now_utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }        # ISO 8601 UTC with Z (R-23)
now_s() { date -u +%s; }
STARTED=$(now_utc)
STARTED_S=$(now_s)
elapsed_s() { echo $(( $(now_s) - STARTED_S )); }

# calc <expression>: floating-point arithmetic, which bash does not have.   calc '10 * (1 - 0.995)'  ->  0.05
calc() { awk "BEGIN { printf \"%.10g\n\", ($1) }"; }
# check <condition>: true when the awk condition holds.                     if check "$share > $threshold"; then ...
check() { awk "BEGIN { exit !($1) }"; }

# dur_seconds <Prometheus duration>: 45s -> 45, 1m30s -> 90, 500ms -> 0.5 (R-07: durations are Prometheus durations)
dur_seconds() {
  local d=$1 total=0 n u
  [[ $d =~ ^([0-9]+(ms|s|m|h|d|w|y))+$ ]] || die "not a Prometheus duration: '$d'"
  while [[ $d =~ ^([0-9]+)(ms|s|m|h|d|w|y)(.*)$ ]]; do
    n=${BASH_REMATCH[1]}; u=${BASH_REMATCH[2]}; d=${BASH_REMATCH[3]}
    case $u in
      ms) total=$(calc "$total + $n / 1000") ;;
      s) total=$(calc "$total + $n") ;;
      m) total=$(calc "$total + $n * 60") ;;
      h) total=$(calc "$total + $n * 3600") ;;
      d) total=$(calc "$total + $n * 86400") ;;
      w) total=$(calc "$total + $n * 604800") ;;
      y) total=$(calc "$total + $n * 31536000") ;;
    esac
  done
  echo "$total"
}

# --- tools ------------------------------------------------------------------------------------------------------------
for tool in curl jq yq docker awk; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is missing (R-12 lists what the checker image has; by hand, install it or use itsmlab release 6)"
done
yq --version 2>&1 | grep -q 'mikefarah' || die "yq is not mikefarah's yq v4 (https://github.com/mikefarah/yq): $(yq --version 2>&1 | head -n 1)"
docker compose version >/dev/null 2>&1 || die "docker compose (Compose v2) is missing"

# --- deploy.config.yaml (R-07, R-11) ----------------------------------------------------------------------------------
[[ -f $CONFIG_FILE ]] || die "$CONFIG_FILE not found: copy deploy.config.example.yaml to deploy.config.yaml and fill it in"

# cfg <path below lab6_deploy>: one value of the file, or an error when it is missing or null.
cfg() {
  local v
  v=$(yq -e ".lab6_deploy.$1" "$CONFIG_FILE" 2>/dev/null) || die "$CONFIG_FILE: lab6_deploy.$1 is missing or null (R-07)"
  printf '%s\n' "$v"
}

SLO_WINDOW=$(cfg slo.window)
AVAILABILITY_OBJECTIVE=$(cfg slo.availability.objective)
LATENCY_OBJECTIVE=$(cfg slo.latency.objective)
LATENCY_THRESHOLD_S=$(cfg slo.latency.threshold_seconds)
AVAILABILITY_MAX_BURN=$(cfg gate.availability.max_burn_rate)
LATENCY_MAX_BURN=$(cfg gate.latency.max_burn_rate)
MIN_REQUESTS=$(cfg gate.min_requests)
interval=$(cfg gate.interval)
INTERVAL_S=$(dur_seconds "$interval")
timeout=$(cfg timeout)
TIMEOUT_S=$(dur_seconds "$timeout")
SHADOW_TOOL=$(cfg shadow.tool)
SHADOW_MIN_REQUESTS=$(cfg shadow.min_requests)
mapfile -t STEP_WEIGHTS < <(yq '.lab6_deploy.steps[].weight' "$CONFIG_FILE")
mapfile -t step_durations < <(yq '.lab6_deploy.steps[].min_duration' "$CONFIG_FILE")
(( ${#STEP_WEIGHTS[@]} > 0 )) || die "$CONFIG_FILE: lab6_deploy.steps is empty (R-10)"
STEP_MIN_S=()                              # STEP_WEIGHTS[i] per cent for at least STEP_MIN_S[i] seconds
for d in "${step_durations[@]}"; do
  STEP_MIN_S+=("$(dur_seconds "$d")")
done
[[ $SHADOW_TOOL == nginx ]] || die "unsupported shadow tool '$SHADOW_TOOL' (expected nginx)"
[[ $SHADOW_MIN_REQUESTS =~ ^[0-9]+$ ]] || die "shadow.min_requests must be an integer"
case $RELEASE_STRATEGY in
  canary) ;;
  flag)
    FLAG_NAME=$(cfg flag.name)
    mapfile -t FLAG_PERCENTS < <(yq -e '.lab6_deploy.flag.steps[].percent' "$CONFIG_FILE")
    mapfile -t flag_durations < <(yq -e '.lab6_deploy.flag.steps[].min_duration' "$CONFIG_FILE")
    (( ${#FLAG_PERCENTS[@]} > 0 && ${#FLAG_PERCENTS[@]} == ${#flag_durations[@]} )) \
      || die "$CONFIG_FILE: flag.steps must contain matching percent and min_duration entries"
    STEP_WEIGHTS=("${FLAG_PERCENTS[@]}")
    STEP_MIN_S=()
    previous_percent=0
    for i in "${!FLAG_PERCENTS[@]}"; do
      percent=${FLAG_PERCENTS[$i]}
      [[ $percent =~ ^[0-9]+$ ]] && (( percent > previous_percent && percent < 100 )) \
        || die "$CONFIG_FILE: flag step percentages must be increasing integers from 1 to 99"
      previous_percent=$percent
      STEP_MIN_S+=("$(dur_seconds "${flag_durations[$i]}")")
    done
    ;;
  *) die "RELEASE_STRATEGY must be canary or flag, not '$RELEASE_STRATEGY'" ;;
esac

# time_left_s: seconds until your own deadline (lab6_deploy.timeout). The course kills the script at 180 s, and a
# killed run has no outcome (R-15): leave yourself the time to roll back and write the record.
time_left_s() { calc "$TIMEOUT_S - $(elapsed_s)"; }

# --- the stack ----------------------------------------------------------------------------------------------------------
# stack_curl <curl arguments...>: curl as seen from inside the stack's network. Run by the course the script is on
# that network already; by hand (CADDY_ADMIN_URL unset) it runs inside the edge container, which has curl.
stack_curl() {
  if [[ -n $CADDY_ADMIN_URL ]]; then
    curl "$@"
  else
    docker compose exec -T "$CADDY_SERVICE" curl "$@"
  fi
}

# caddy_admin <METHOD> <path> [<content type> <body>]: one call of Caddy's admin API; prints the answer.
caddy_admin() {
  local method=$1 path=$2 base=${CADDY_ADMIN_URL:-http://127.0.0.1:2019}
  local args=(-sS --fail-with-body --max-time 10 -X "$method")
  if [[ $# -ge 4 ]]; then
    args+=(-H "Content-Type: $3" --data-binary "$4")
  fi
  stack_curl "${args[@]}" "${base%/}$path"
}

# The stack as Compose resolves it (with the course's override, when the course runs the script).
STACK_JSON=$(docker compose config --format json) || die "docker compose config failed for COMPOSE_FILE=$COMPOSE_FILE"

# The Caddyfile is the one in release/compose.yml (the config named $CADDYFILE_CONFIG, as `docker compose config`
# resolves it); set_weights changes the numbers after weighted_round_robin and nothing else, so the stack's file
# and what the script loads never drift apart. Keep `admin 0.0.0.0:2019` in it: POST /load replaces the WHOLE
# configuration, the admin listener included, and without that line the admin API moves to the container's own
# localhost, where the course's runner no longer reaches it.
CADDYFILE_CONFIG=${CADDYFILE_CONFIG:-caddyfile}
CADDYFILE_TEMPLATE=$(jq -er --arg c "$CADDYFILE_CONFIG" '.configs[$c].content' <<<"$STACK_JSON") \
  || die "no config '$CADDYFILE_CONFIG' with inline content in the stack (R-01: configuration goes in through configs: content:)"
n=$(grep -cE 'weighted_round_robin([[:space:]]+[0-9]+)+' <<<"$CADDYFILE_TEMPLATE" || true)
[[ $n == 1 ]] || die "the Caddyfile must have exactly one 'lb_policy weighted_round_robin <weights>' line (it has $n)"

# caddyfile_with_weights <w1> <w2> ...: the stack's Caddyfile with these weights.
caddyfile_with_weights() {
  sed -E "s/weighted_round_robin([[:space:]]+[0-9]+)+/weighted_round_robin $*/" <<<"$CADDYFILE_TEMPLATE"
}

# get_weights: the weights Caddy runs now, space-separated in upstream order, e.g. "90 10".
# weights_by_upstream: the same as lines "<upstream> <weight>", e.g. "svcdesk-canary:8080 10".
WRR='[.. | objects | select(.handler? == "reverse_proxy" and .load_balancing.selection_policy.policy? == "weighted_round_robin")] | first // empty'
get_weights() {
  caddy_admin GET /config/ | jq -r "$WRR"' | .load_balancing.selection_policy.weights | map(tostring) | join(" ")'
}
weights_by_upstream() {
  caddy_admin GET /config/ \
    | jq -r "$WRR"' | [.upstreams, .load_balancing.selection_policy.weights] | transpose[] | "\(.[0].dial) \(.[1])"'
}

# set_weights <stable> <canary>: load the Caddyfile with these weights (whole numbers, in upstream order; a stack
# with a third upstream, such as Stretch 1's recipe, passes three). Refuses all-zero weights (R-06: Caddy 2.11.4
# then answers no request at all), then reads the weights back and fails unless Caddy runs exactly these.
set_weights() {
  local w sum=0 got body
  (( $# >= 2 )) || die "set_weights needs one weight per upstream, e.g. set_weights 90 10"
  for w in "$@"; do
    [[ $w =~ ^[0-9]+$ ]] || die "set_weights: '$w' is not a whole number"
    sum=$(( sum + w ))
  done
  (( sum > 0 )) || die "set_weights $*: refused - with every weight at 0 Caddy 2.11.4 answers no request at all (R-06)"
  body=$(caddyfile_with_weights "$@")
  [[ -n $body ]] || die "set_weights: empty Caddyfile"
  caddy_admin POST /load text/caddyfile "$body" >/dev/null \
    || { log "set_weights $*: Caddy refused the configuration"; return 1; }
  got=$(get_weights) || { log "set_weights $*: could not read the weights back"; return 1; }
  [[ $got == "$*" ]] || { log "set_weights $*: Caddy runs '$got'"; return 1; }
  log "weights now $*"
}

# start_canary <image>: put an image into svcdesk-canary, the one command R-14 allows for it. Only svcdesk-canary is
# recreated; it keeps whatever weight Caddy gives it (put it at 0 first). Waits until the new container answers
# /health. Your own requests to svcdesk-canary are not the users' (R-14), but a search you send counts towards the
# hang's onset like any other (RELEASE-SPEC.md R-30).
start_canary() {
  local image=$1 i
  CANARY_IMAGE=$image docker compose up -d --no-deps --wait svcdesk-canary >&2 \
    || { log "start_canary: compose could not start svcdesk-canary with $image"; return 1; }
  for i in $(seq 1 30); do
    if stack_curl -fsS --max-time 2 http://svcdesk-canary:8080/health >/dev/null 2>&1; then
      log "svcdesk-canary runs $image"
      return 0
    fi
    sleep 1
  done
  log "start_canary: svcdesk-canary did not answer /health within 30 s"
  return 1
}

# --- Prometheus -----------------------------------------------------------------------------------------------------
# prom_query <PromQL> [<time>]: one instant query against your Prometheus, evaluated now or at <time> (Unix seconds).
# The query must return exactly one number (use sum(...) around a vector). Prints it and returns:
#   0  a number (possibly +Inf);
#   1  Prometheus did not answer, refused the query, or returned more than one series;
#   2  NO DATA: an empty result, or NaN (0 divided by 0: nothing to count yet).
# 2 is not a pass and not a failure: what it means for your gate is your decision (the empty-data case, R-28).
# Under set -e, call it inside `if` or with `||`, never bare:
#   if share=$(prom_query "$q"); then ...; else rc=$?; ...; fi
# Two numbers that belong together - a count and its 5xx or its le bucket - must come from the same scrape: read them
# in one query, or give every query of one look the same <time>, a second or two in the past (trap 4):
#   at=$(( $(now_s) - 2 )); n=$(prom_query "$q_all" "$at") && bad=$(prom_query "$q_5xx" "$at") || ...
prom_query() {
  local body n value
  local -a at=()
  [[ -n ${2:-} ]] && at=(--data-urlencode "time=$2")
  body=$(curl -sS --fail-with-body --max-time 5 "${PROMETHEUS_URL%/}/api/v1/query" --data-urlencode "query=$1" \
    ${at[@]+"${at[@]}"} 2>&1) \
    || { log "prom_query: no answer from $PROMETHEUS_URL, or an error: ${body:0:300}"; return 1; }
  [[ $(jq -r '.status' <<<"$body" 2>/dev/null) == success ]] \
    || { log "prom_query: ${body:0:300}"; return 1; }
  case $(jq -r '.data.resultType' <<<"$body") in
    scalar) value=$(jq -r '.data.result[1]' <<<"$body") ;;
    vector)
      n=$(jq '.data.result | length' <<<"$body")
      (( n == 0 )) && return 2
      (( n == 1 )) || { log "prom_query: $n series, expected one (aggregate with sum): $1"; return 1; }
      value=$(jq -r '.data.result[0].value[1]' <<<"$body") ;;
    *) log "prom_query: a range or string result, expected one number: $1"; return 1 ;;
  esac
  case $value in
    NaN) return 2 ;;
    Inf|+Inf|-Inf) log "prom_query: non-finite result for $1"; return 1 ;;
  esac
  [[ $value =~ ^[-+]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][-+]?[0-9]+)?$ ]] \
    || { log "prom_query: invalid numeric result '$value' for $1"; return 1; }
  printf '%s\n' "$value"
}

# --- the change record (R-23, R-24, R-27) ---------------------------------------------------------------------------
# Your decisions about this change, the same for every run. The record check accepts only the values listed.
CHANGE_TYPE=standard
RISK=low
if [[ $RELEASE_STRATEGY == flag ]]; then
  ROLLBACK_PLAN="Set flag svcdesk-2-1 to 0%; verify flagd serves off; stable keeps running throughout."
else
  ROLLBACK_PLAN="Set Caddy to 100/0/0 through its admin API; stable keeps running throughout."
fi

STABLE_IMAGE=$(jq -r '.services["svcdesk-stable"].image // empty' <<<"$STACK_JSON")
[[ -n $STABLE_IMAGE ]] || die "the stack has no service svcdesk-stable (R-01)"

ACTIONS=()
RECORD_WRITTEN=0

# yaml_str <text>: a quoted YAML string (a JSON string is one).
yaml_str() { jq -Rn --arg s "$1" '$s'; }

# record_action_at <autonomy> <UTC timestamp> <what the script did> [<approval>]: one entry in `actions`.
record_action_at() {
  local autonomy=$1 at=$2 text=$3 approval=${4:-} entry
  case $autonomy in
    read-only|suggest|approve-then-act|closed-loop) ;;
    *) die "record_action: autonomy '$autonomy' is not one of read-only, suggest, approve-then-act, closed-loop" ;;
  esac
  entry="{at: $at, action: $(yaml_str "$text"), autonomy: $autonomy"
  if [[ $autonomy == approve-then-act ]]; then
    [[ ${#approval} -ge 5 ]] || die "record_action: approve-then-act needs the approval it acts on (R-24)"
    entry+=", approval: $(yaml_str "$approval")"
  fi
  ACTIONS+=("$entry}")
  log "action [$autonomy] $text"
}

record_action() { record_action_at "$1" "$(now_utc)" "$2" "${3:-}"; }

FLAG_CURRENT_PERCENT=100
FLAG_LAST_MTIME=$STARTED_S

verify_flag_percent() {
  local percent=$1 i response value on_count total=100 expected tolerance lower upper key attempt=0 valid
  while (( attempt < 5 )); do
    on_count=0
    for (( i = 1; i <= total; i++ )); do
      key="lab6-${STARTED_S}-${percent}-${attempt}-${i}"
      response=$(curl -sS --fail-with-body --max-time 2 \
        "${FLAGD_URL:-http://flagd:8016}/ofrep/v1/evaluate/flags/${FLAG_NAME}" \
        -H 'Content-Type: application/json' \
        --data-binary "$(jq -nc --arg key "$key" '{context:{targetingKey:$key}}')" 2>&1) \
        || { log "flag verification failed for $FLAG_NAME at ${percent}%: ${response:0:200}"; return 1; }
      value=$(jq -er 'if (.value | type) == "boolean" then (.value | tostring) else error("OFREP value is not boolean") end' \
        <<<"$response" 2>/dev/null) \
        || { log "flag verification returned no boolean value for $FLAG_NAME at ${percent}%"; return 1; }
      [[ $value == true ]] && on_count=$((on_count + 1))
    done
    valid=1
    if (( percent == 0 )); then
      (( on_count == 0 )) || valid=0
    elif (( percent == 100 )); then
      (( on_count == total )) || valid=0
    else
      expected=$percent
      tolerance=$(awk -v p="$percent" 'BEGIN { x=4*sqrt(p*(p/100)*(1-p/100)); printf "%d", int(x+0.999999) }')
      lower=$(( expected - tolerance ))
      upper=$(( expected + tolerance ))
      (( lower < 1 )) && lower=1
      (( upper > 99 )) && upper=99
      if (( on_count < lower || on_count > upper )); then valid=0; fi
    fi
    if (( valid == 1 )); then
      FLAG_LAST_VERIFIED_ON=$on_count
      log "verified flag $FLAG_NAME at ${percent}%: $on_count/$total fresh OFREP evaluations on"
      return 0
    fi
    log "flag $FLAG_NAME at ${percent}% currently returned $on_count/$total on probes; waiting for flagd reload (attempt $((attempt + 1))/5)"
    attempt=$((attempt + 1))
    sleep 1
  done
  return 1
}

set_flag_percent() {
  local percent=$1 reason=$2 temp next_mtime applied_at previous_percent=$FLAG_CURRENT_PERCENT
  [[ $percent =~ ^[0-9]+$ ]] && (( percent <= 100 )) \
    || die "set_flag_percent: '$percent' is not an integer from 0 to 100"
  temp=$(mktemp) || { log "set_flag_percent: could not create a temporary flag file"; return 1; }
  if ! jq -n --arg name "$FLAG_NAME" --argjson p "$percent" \
    '{flags:{($name):{state:"ENABLED",variants:{on:true,off:false},defaultVariant:"off",
    targeting:{fractional:[["on",$p],["off",(100-$p)]]}}}}' >"$temp"; then
    rm -f "$temp"
    log "set_flag_percent: could not encode the flag file"
    return 1
  fi
  next_mtime=$(( $(now_s) + 2 ))
  (( next_mtime > FLAG_LAST_MTIME )) || next_mtime=$(( FLAG_LAST_MTIME + 1 ))
  if ! chmod 644 "$temp" || ! touch -m -d "@$next_mtime" "$temp"; then
    rm -f "$temp"
    log "set_flag_percent: could not set readable mode and a strictly newer timestamp"
    return 1
  fi
  if ! docker compose cp "$temp" "flagd:/etc/flagd/flags.json" >/dev/null 2>&1; then
    rm -f "$temp"
    log "set_flag_percent: docker compose cp into flagd failed"
    return 1
  fi
  rm -f "$temp"
  applied_at=$(now_utc)
  FLAG_LAST_MTIME=$next_mtime
  FLAG_CURRENT_PERCENT=$percent
  FLAG_CHANGE_S=$(now_s)
  record_action_at closed-loop "$applied_at" \
    "applied flag $FLAG_NAME at $applied_at: ${previous_percent}% -> ${percent}%; reason: $reason"
  log "copied flag $FLAG_NAME at ${percent}% with mode 0644 and increasing mtime $next_mtime"
  if ! verify_flag_percent "$percent"; then
    return 1
  fi
  record_action read-only "verified flag $FLAG_NAME at ${percent}%: $FLAG_LAST_VERIFIED_ON/100 OFREP evaluations on"
}

# record_body: the prose below the front matter, read by the lecturer (R-27). Write yours: it is the same reasoning
# for every run, and you may add what this run saw (the variables of the script are in scope).
record_body() {
  if [[ $RELEASE_STRATEGY == flag ]]; then
    cat <<'EOF'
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
EOF
    return
  fi
  cat <<'EOF'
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
EOF
}

# write_record <promoted|rolled-back> <reason>: $RELEASE_RECORD_DIR/CHANGE.md with R-23's front matter.
write_record() {
  local outcome=$1 reason=$2 finished a
  finished=$(now_utc)
  case $CHANGE_TYPE in standard|normal|emergency) ;; *) log "WARNING: change_type '$CHANGE_TYPE' is not standard, normal or emergency" ;; esac
  case $RISK in low|medium|high) ;; *) log "WARNING: risk '$RISK' is not low, medium or high" ;; esac
  (( ${#ROLLBACK_PLAN} >= 20 )) || log "WARNING: rollback_plan is shorter than 20 characters"
  (( ${#reason} >= 10 )) || log "WARNING: reason is shorter than 10 characters"
  (( ${#ACTIONS[@]} >= 3 )) || log "WARNING: ${#ACTIONS[@]} actions recorded; R-24 wants at least three"
  mkdir -p "$RELEASE_RECORD_DIR"
  {
    echo "---"
    echo "lab6_change:"
    echo "  id: CHG-${STARTED//[-:]/}"
    echo "  candidate: $(yaml_str "$CANDIDATE")"
    echo "  stable: $(yaml_str "$STABLE_IMAGE")"
    echo "  strategy: $RELEASE_STRATEGY"
    echo "  change_type: $CHANGE_TYPE"
    echo "  risk: $RISK"
    echo "  rollback_plan: $(yaml_str "$ROLLBACK_PLAN")"
    echo "  started: $STARTED"
    echo "  finished: $finished"
    echo "  outcome: $outcome"
    echo "  reason: $(yaml_str "$reason")"
    echo "  actions:"
    for a in "${ACTIONS[@]}"; do
      echo "    - $a"
    done
    echo "---"
    record_body
  } >"$RELEASE_RECORD_DIR/CHANGE.md"
  RECORD_WRITTEN=1
  log "record: $RELEASE_RECORD_DIR/CHANGE.md"
}

# finish <promoted|rolled-back> <reason>: write the record and exit 0 or 3 (R-15). Call it only once the routing it
# reports is in place. It verifies the strategy's terminal state before recording an outcome.
finish() {
  local outcome=$1 reason=$2 weights canary others expected_percent
  case $outcome in promoted|rolled-back) ;; *) die "finish: the outcome is promoted or rolled-back, not '$outcome'" ;; esac
  if [[ $RELEASE_STRATEGY == canary ]]; then
    weights=$(weights_by_upstream) || die "finish: could not read Caddy's weights"
    canary=$(awk '$1 == "svcdesk-canary:8080" { print $2 }' <<<"$weights")
    others=$(awk '$1 != "svcdesk-canary:8080" { s += $2 } END { print s + 0 }' <<<"$weights")
    if [[ $outcome == promoted ]] && ! (( ${canary:-0} > 0 && others == 0 )); then
      die "finish promoted, but Caddy's weights are: $(tr '\n' ' ' <<<"$weights")- the stable build still takes requests"
    fi
    if [[ $outcome == rolled-back ]] && (( ${canary:-0} != 0 )); then
      die "finish rolled-back, but Caddy's weights are: $(tr '\n' ' ' <<<"$weights")- the candidate still takes requests"
    fi
  else
    expected_percent=100
    [[ $outcome == rolled-back ]] && expected_percent=0
    (( FLAG_CURRENT_PERCENT == expected_percent )) \
      || die "finish $outcome, but flag $FLAG_NAME is ${FLAG_CURRENT_PERCENT}%, expected ${expected_percent}%"
  fi
  write_record "$outcome" "$reason"
  log "outcome: $outcome - $reason ($(elapsed_s) s)"
  if [[ $outcome == promoted ]]; then exit 0; else exit 3; fi
}

on_exit() {
  local rc=$?
  if (( RECORD_WRITTEN == 0 )); then
    log "exited with status $rc before finish: no record, no outcome (R-15, R-23)"
  fi
}
trap on_exit EXIT

log "candidate $CANDIDATE, stable $STABLE_IMAGE, strategy $RELEASE_STRATEGY"
log "config: SLO window $SLO_WINDOW; availability $AVAILABILITY_OBJECTIVE (max burn $AVAILABILITY_MAX_BURN);" \
    "latency $LATENCY_OBJECTIVE under ${LATENCY_THRESHOLD_S}s (max burn $LATENCY_MAX_BURN);" \
    "min_requests $MIN_REQUESTS; interval ${INTERVAL_S}s; timeout ${TIMEOUT_S}s;" \
    "steps ${STEP_WEIGHTS[*]} % for ${STEP_MIN_S[*]} s"
log "Prometheus $PROMETHEUS_URL; Caddy admin ${CADDY_ADMIN_URL:-via docker compose exec $CADDY_SERVICE}"

# The candidate is never routed to users until the mirror phase completes. In every evaluation all
# Prometheus queries share EVAL_AT; monotonic counter snapshots detect resets, and empty totals never become zero.
AVAILABILITY_THRESHOLD=$(calc "$AVAILABILITY_MAX_BURN * (1 - $AVAILABILITY_OBJECTIVE)")
LATENCY_THRESHOLD=$(calc "$LATENCY_MAX_BURN * (1 - $LATENCY_OBJECTIVE)")
EXPECTED_TRAFFIC_RPS=40
MIN_BAD_OBSERVATIONS=5
PROGRESS_WINDOW_S=15
if [[ $RELEASE_STRATEGY == flag ]]; then
  PROGRESS_WINDOW_S=10
fi
FRESHNESS_LIMIT_S=12
GATE_DEADLINE_S=$(( TIMEOUT_S - 15 ))
(( SHADOW_MIN_REQUESTS > 120 )) || die "shadow.min_requests must exceed the hang limit of 120"

rollback() {
  local reason=$1
  if [[ $RELEASE_STRATEGY == flag ]]; then
    set_flag_percent 0 "rollback: $reason" || die "could not verify flag $FLAG_NAME at 0%; refusing to claim rollback"
  else
    set_weights 100 0 0 || die "could not restore stable-only Caddy weights; refusing to claim rollback"
    record_action closed-loop "set Caddy weights 100/0/0 to roll back"
  fi
  finish rolled-back "$reason"
}

read_metric() {
  local variable=$1 query=$2 at=$3 value rc
  if value=$(prom_query "$query" "$at"); then
    printf -v "$variable" '%s' "$value"
  else
    rc=$?
    return "$rc"
  fi
}

query_failed() {
  local rc=$1 context=$2
  if (( rc != 2 )); then
    rollback "Prometheus query failed during $context; gate failed closed"
  fi
}

fresh_timestamp() {
  check "$1 <= $2 && $2 - $1 <= $FRESHNESS_LIMIT_S"
}

capture_step_baseline() {
  local stable_since=$1 at ts rc waited
  while true; do
    if check "$(elapsed_s) >= $GATE_DEADLINE_S"; then
      rollback "release deadline expired while waiting for a fresh step baseline"
    fi
    at=$(( $(now_s) - 2 ))
    if read_metric BASE_TS "max(timestamp($TOTAL_METRIC))" "$at"; then
      if fresh_timestamp "$BASE_TS" "$at" && check "$BASE_TS >= $stable_since"; then
        if read_metric STEP_BASE_TOTAL "sum($TOTAL_METRIC)" "$at"; then
          :
        else
          rc=$?
          query_failed "$rc" "step total-request baseline"
          rollback "total-request series is empty at the step boundary"
        fi
        if read_metric STEP_BASE_ERRORS "sum($ERROR_METRIC) or vector(0)" "$at"; then
          :
        else
          rc=$?
          query_failed "$rc" "step error baseline"
          rollback "cannot establish the error baseline"
        fi
        if read_metric STEP_BASE_GOOD "sum($GOOD_BUCKET_METRIC) or vector(0)" "$at"; then
          :
        else
          rc=$?
          query_failed "$rc" "step latency baseline"
          rollback "cannot establish the latency baseline"
        fi
        BASE_EVAL_AT=$at
        return 0
      fi
    else
      rc=$?
      query_failed "$rc" "step baseline timestamp"
    fi
    waited=$(( $(now_s) - stable_since ))
    if (( waited >= 25 )); then
      rollback "no fresh canary counter scrape after stable-only routing"
    fi
    log "step baseline: waiting for a scrape after stable-only routing"
    sleep "$INTERVAL_S"
  done
}

capture_flag_step_baseline() {
  local at rc waited
  while true; do
    if check "$(elapsed_s) >= $GATE_DEADLINE_S"; then
      rollback "release deadline expired while waiting for a fresh flag-on baseline"
    fi
    at=$(( $(now_s) - 2 ))
    if read_metric BASE_TS "max(timestamp($TOTAL_METRIC))" "$at"; then
      if fresh_timestamp "$BASE_TS" "$at" && check "$BASE_TS >= $FLAG_CHANGE_S"; then
        if read_metric STEP_BASE_TOTAL "sum($TOTAL_METRIC)" "$at"; then
          :
        else
          rc=$?
          query_failed "$rc" "flag-on total-request baseline"
          rollback "flag-on total-request series is empty at the step boundary"
        fi
        if read_metric STEP_BASE_ERRORS "sum($ERROR_METRIC) or vector(0)" "$at"; then
          :
        else
          rc=$?
          query_failed "$rc" "flag-on error baseline"
          rollback "cannot establish the flag-on error baseline"
        fi
        if read_metric STEP_BASE_GOOD "sum($GOOD_BUCKET_METRIC) or vector(0)" "$at"; then
          :
        else
          rc=$?
          query_failed "$rc" "flag-on latency baseline"
          rollback "cannot establish the flag-on latency baseline"
        fi
        BASE_EVAL_AT=$at
        return 0
      fi
    else
      rc=$?
      query_failed "$rc" "flag-on baseline timestamp"
    fi
    waited=$(( $(now_s) - FLAG_CHANGE_S ))
    if (( waited >= 25 )); then
      rollback "no fresh flag-on counter scrape after setting $FLAG_NAME to ${FLAG_CURRENT_PERCENT}%"
    fi
    log "flag step baseline: waiting for fresh feature_flag_variant=on samples"
    sleep "$INTERVAL_S"
  done
}

FLAG_VARIANT_MATCH=''
if [[ $RELEASE_STRATEGY == flag ]]; then
  FLAG_VARIANT_MATCH=',feature_flag_variant="on"'
fi
TOTAL_METRIC="http_server_request_duration_seconds_count{job=\"svcdesk\",track=\"canary\",http_route=\"/kb/search\"${FLAG_VARIANT_MATCH}}"
ERROR_METRIC="http_server_request_duration_seconds_count{job=\"svcdesk\",track=\"canary\",http_route=\"/kb/search\",http_response_status_code=~\"5..\"${FLAG_VARIANT_MATCH}}"
GOOD_BUCKET_METRIC="http_server_request_duration_seconds_bucket{job=\"svcdesk\",track=\"canary\",http_route=\"/kb/search\",le=\"$LATENCY_THRESHOLD_S\"${FLAG_VARIANT_MATCH}}"
BUILD_INFO_METRIC='svcdesk_build_info{job="svcdesk",track="canary"}'

set_weights 100 0 0 || die "could not establish stable-only routing"
record_action closed-loop "keep stable serving while preparing the candidate"
start_canary "$CANDIDATE" || die "the candidate did not start"
record_action closed-loop "start svcdesk-canary with the candidate; health is readiness only"

if [[ $RELEASE_STRATEGY == flag ]]; then
  set_flag_percent 0 "dark deployment before routing users to the candidate" \
    || rollback "could not establish the dark flag state before candidate exposure"
  set_weights 0 100 0 || die "could not route flag-mode traffic to the dark candidate"
  record_action closed-loop "route users through the candidate with $FLAG_NAME verified off"
else
set_weights 0 0 100 || die "could not activate nginx shadow routing"
record_action closed-loop "route user requests through nginx shadow; candidate answers are discarded"
SHADOW_STARTED_S=$(now_s)
SHADOW_PASSED=0
TARGET_READ_RECORDED=0
SHADOW_PREV_TOTAL=-1
SHADOW_PREV_ERRORS=-1
SHADOW_PREV_GOOD=-1

while (( SHADOW_PASSED == 0 )); do
  if check "$(elapsed_s) >= $GATE_DEADLINE_S"; then
    rollback "release deadline expired while validating shadow evidence"
  fi
  sleep "$INTERVAL_S"
  EVAL_AT=$(( $(now_s) - 2 ))
  SHADOW_ELAPSED=$(( EVAL_AT - SHADOW_STARTED_S ))
  (( SHADOW_ELAPSED > 0 )) || continue
  PERIOD="${SHADOW_ELAPSED}s"

  if (( TARGET_READ_RECORDED == 0 )); then
    record_action read-only "query Prometheus for canary target health before shadow evaluation"
    TARGET_READ_RECORDED=1
  fi
  if read_metric CANARY_UP 'min(up{job="svcdesk",track="canary"})' "$EVAL_AT"; then
    if ! check "$CANARY_UP == 1"; then
      rollback "canary scrape target is down during shadow validation"
    fi
  else
    rc=$?
    query_failed "$rc" "shadow target readiness"
    if (( SHADOW_ELAPSED >= 25 )); then
      rollback "shadow has no canary target evidence after ${SHADOW_ELAPSED}s"
    fi
    log "shadow: waiting for the first fresh canary scrape"
    continue
  fi

  if read_metric BUILD_TS "max(timestamp($BUILD_INFO_METRIC))" "$EVAL_AT"; then
    if ! fresh_timestamp "$BUILD_TS" "$EVAL_AT"; then
      if (( SHADOW_ELAPSED >= 25 )); then rollback "shadow build telemetry is stale"; fi
      log "shadow: waiting for fresh build telemetry"
      continue
    fi
  else
    rc=$?
    query_failed "$rc" "shadow build timestamp"
    if (( SHADOW_ELAPSED >= 25 )); then rollback "shadow has no fresh build telemetry"; fi
    continue
  fi

  if read_metric SHADOW_TOTAL "sum($TOTAL_METRIC)" "$EVAL_AT"; then
    :
  else
    rc=$?
    query_failed "$rc" "shadow total-request count"
    if (( SHADOW_ELAPSED >= 25 )); then rollback "shadow total-request series stayed empty"; fi
    log "shadow: no total-request evidence yet; an empty series is not zero errors"
    continue
  fi
  if read_metric SHADOW_ERRORS "sum($ERROR_METRIC) or vector(0)" "$EVAL_AT"; then
    :
  else
    rc=$?
    query_failed "$rc" "shadow error count"
    continue
  fi
  if read_metric SHADOW_GOOD "sum($GOOD_BUCKET_METRIC) or vector(0)" "$EVAL_AT"; then
    :
  else
    rc=$?
    query_failed "$rc" "shadow latency bucket"
    continue
  fi
  if (( SHADOW_PREV_TOTAL >= 0 )); then
    if check "$SHADOW_TOTAL < $SHADOW_PREV_TOTAL || $SHADOW_ERRORS < $SHADOW_PREV_ERRORS || $SHADOW_GOOD < $SHADOW_PREV_GOOD"; then
      rollback "canary counter reset during shadow; fresh evidence is required"
    fi
  fi
  SHADOW_PREV_TOTAL=$SHADOW_TOTAL
  SHADOW_PREV_ERRORS=$SHADOW_ERRORS
  SHADOW_PREV_GOOD=$SHADOW_GOOD
  SHADOW_SLOW=$(calc "$SHADOW_TOTAL - $SHADOW_GOOD")
  if check "$SHADOW_SLOW < 0"; then SHADOW_SLOW=0; fi
  if check "$SHADOW_TOTAL > 0"; then
    SHADOW_ERROR_SHARE=$(calc "$SHADOW_ERRORS / $SHADOW_TOTAL")
    SHADOW_SLOW_SHARE=$(calc "$SHADOW_SLOW / $SHADOW_TOTAL")
  else
    SHADOW_ERROR_SHARE=0
    SHADOW_SLOW_SHARE=0
  fi
  record_action read-only "read shadow SLIs at ${SHADOW_ELAPSED}s: ${SHADOW_TOTAL} searches, ${SHADOW_ERRORS} errors, ${SHADOW_SLOW} slow"

  if check "$SHADOW_ERRORS >= $MIN_BAD_OBSERVATIONS && $SHADOW_ERROR_SHARE > $AVAILABILITY_THRESHOLD"; then
    rollback "shadow availability ${SHADOW_ERRORS}/${SHADOW_TOTAL} (${SHADOW_ERROR_SHARE}) exceeds ${AVAILABILITY_THRESHOLD}"
  fi
  if check "$SHADOW_SLOW >= $MIN_BAD_OBSERVATIONS && $SHADOW_SLOW_SHARE > $LATENCY_THRESHOLD"; then
    rollback "shadow latency ${SHADOW_SLOW}/${SHADOW_TOTAL} (${SHADOW_SLOW_SHARE}) exceeds ${LATENCY_THRESHOLD}"
  fi

  if (( SHADOW_ELAPSED >= PROGRESS_WINDOW_S )); then
    if read_metric BUILD_SAMPLES "sum(count_over_time($BUILD_INFO_METRIC[$PERIOD]))" "$EVAL_AT"; then
      :
    else
      rc=$?
      query_failed "$rc" "shadow sample count"
      if (( SHADOW_ELAPSED >= 25 )); then rollback "shadow has too few fresh build samples"; fi
      continue
    fi
    if read_metric SHADOW_RECENT "sum(increase($TOTAL_METRIC[${PROGRESS_WINDOW_S}s])) or vector(0)" "$EVAL_AT"; then
      :
    else
      rc=$?
      query_failed "$rc" "shadow throughput"
      if (( SHADOW_ELAPSED >= 25 )); then rollback "shadow throughput evidence is empty"; fi
      continue
    fi
    SHADOW_PROGRESS_FLOOR=$(calc "$EXPECTED_TRAFFIC_RPS * $PROGRESS_WINDOW_S * 0.25")
    if check "$SHADOW_ELAPSED >= 25 && $BUILD_SAMPLES < 3"; then
      rollback "shadow lacks three fresh build scrapes; refusing to pass insufficient evidence"
    fi
    if check "$BUILD_SAMPLES >= 3 && $SHADOW_RECENT < $SHADOW_PROGRESS_FLOOR"; then
      rollback "shadow candidate throughput stopped: ${SHADOW_RECENT} completed in ${PROGRESS_WINDOW_S}s, expected at least ${SHADOW_PROGRESS_FLOOR}"
    fi
    if check "$SHADOW_TOTAL >= $SHADOW_MIN_REQUESTS && $BUILD_SAMPLES >= 3 && $SHADOW_RECENT >= $SHADOW_PROGRESS_FLOOR"; then
      log "shadow passed: ${SHADOW_TOTAL} completed candidate searches and ${BUILD_SAMPLES} fresh build samples"
      SHADOW_PASSED=1
    fi
  fi
done

set_weights 100 0 0 || die "could not disable shadow routing"
record_action closed-loop "end shadow phase and restore stable-only routing"
ROUTE_STABLE_S=$(now_s)
fi

for step_index in "${!STEP_WEIGHTS[@]}"; do
  STEP_WEIGHT=${STEP_WEIGHTS[$step_index]}
  STEP_STABLE_WEIGHT=$(( 100 - STEP_WEIGHT ))
  STEP_MINIMUM=${STEP_MIN_S[$step_index]}
  STEP_LABEL=canary
  if [[ $RELEASE_STRATEGY == flag ]]; then
    STEP_LABEL="flag-on"
    set_flag_percent "$STEP_WEIGHT" "flag ramp step $((step_index + 1)); evaluate only feature_flag_variant=on requests" \
      || rollback "could not apply or verify flag $FLAG_NAME at ${STEP_WEIGHT}%"
    capture_flag_step_baseline
  else
    if (( step_index > 0 )); then
      set_weights 100 0 0 || die "could not pause the canary between steps"
      record_action closed-loop "pause candidate traffic and route all user requests to stable"
      ROUTE_STABLE_S=$(now_s)
    fi
    capture_step_baseline "$ROUTE_STABLE_S"
  fi
  record_action read-only "read fresh ${STEP_LABEL} counter baselines before ${STEP_WEIGHT}% step"
  if [[ $RELEASE_STRATEGY == canary ]]; then
    set_weights "$STEP_STABLE_WEIGHT" "$STEP_WEIGHT" 0 || die "could not set canary weight ${STEP_WEIGHT}%"
    record_action closed-loop "set weighted canary step to ${STEP_WEIGHT}%"
  fi
  STEP_STARTED_S=$(now_s)
  STEP_PREV_TOTAL=$STEP_BASE_TOTAL
  STEP_PREV_ERRORS=$STEP_BASE_ERRORS
  STEP_PREV_GOOD=$STEP_BASE_GOOD
  STEP_PASSED=0

  while (( STEP_PASSED == 0 )); do
    if check "$(elapsed_s) >= $GATE_DEADLINE_S"; then
      rollback "release deadline expired during the ${STEP_WEIGHT}% canary step"
    fi
    sleep "$INTERVAL_S"
    EVAL_AT=$(( $(now_s) - 2 ))
    STEP_ELAPSED=$(( EVAL_AT - STEP_STARTED_S ))
    (( STEP_ELAPSED > 0 )) || continue
    PERIOD="${STEP_ELAPSED}s"

    if read_metric CANARY_UP 'min(up{job="svcdesk",track="canary"})' "$EVAL_AT"; then
      if ! check "$CANARY_UP == 1"; then
        rollback "canary scrape target is down at ${STEP_WEIGHT}%"
      fi
    else
      rc=$?
      query_failed "$rc" "canary target readiness"
      if (( STEP_ELAPSED >= 25 )); then rollback "no canary readiness evidence at ${STEP_WEIGHT}%"; fi
      continue
    fi
    if read_metric BUILD_TS "max(timestamp($BUILD_INFO_METRIC))" "$EVAL_AT"; then
      if ! fresh_timestamp "$BUILD_TS" "$EVAL_AT"; then
        rollback "canary build telemetry is stale at ${STEP_WEIGHT}%"
      fi
    else
      rc=$?
      query_failed "$rc" "canary build timestamp"
      if (( STEP_ELAPSED >= 15 )); then rollback "canary build telemetry is missing at ${STEP_WEIGHT}%"; fi
      continue
    fi

    if read_metric STEP_CURRENT_TOTAL "sum($TOTAL_METRIC)" "$EVAL_AT"; then
      :
    else
      rc=$?
      query_failed "$rc" "canary total-request count"
      if (( STEP_ELAPSED >= 25 )); then rollback "canary total-request series stayed empty at ${STEP_WEIGHT}%"; fi
      log "canary ${STEP_WEIGHT}%: waiting for total-request samples, not interpreting absence as zero errors"
      continue
    fi
    if read_metric STEP_CURRENT_ERRORS "sum($ERROR_METRIC) or vector(0)" "$EVAL_AT"; then
      :
    else
      rc=$?
      query_failed "$rc" "canary error count"
      continue
    fi
    if read_metric STEP_CURRENT_GOOD "sum($GOOD_BUCKET_METRIC) or vector(0)" "$EVAL_AT"; then
      :
    else
      rc=$?
      query_failed "$rc" "canary latency bucket"
      continue
    fi
    if check "$STEP_CURRENT_TOTAL < $STEP_PREV_TOTAL || $STEP_CURRENT_ERRORS < $STEP_PREV_ERRORS || $STEP_CURRENT_GOOD < $STEP_PREV_GOOD"; then
      rollback "canary counter reset during the ${STEP_WEIGHT}% step; evidence is insufficient"
    fi
    STEP_PREV_TOTAL=$STEP_CURRENT_TOTAL
    STEP_PREV_ERRORS=$STEP_CURRENT_ERRORS
    STEP_PREV_GOOD=$STEP_CURRENT_GOOD
    STEP_TOTAL=$(calc "$STEP_CURRENT_TOTAL - $STEP_BASE_TOTAL")
    STEP_ERRORS=$(calc "$STEP_CURRENT_ERRORS - $STEP_BASE_ERRORS")
    STEP_GOOD=$(calc "$STEP_CURRENT_GOOD - $STEP_BASE_GOOD")
    STEP_SLOW=$(calc "$STEP_TOTAL - $STEP_GOOD")
    if check "$STEP_SLOW < 0"; then STEP_SLOW=0; fi
    if check "$STEP_TOTAL > 0"; then
      STEP_ERROR_SHARE=$(calc "$STEP_ERRORS / $STEP_TOTAL")
      STEP_SLOW_SHARE=$(calc "$STEP_SLOW / $STEP_TOTAL")
    else
      STEP_ERROR_SHARE=0
      STEP_SLOW_SHARE=0
    fi
    record_action read-only "read ${STEP_WEIGHT}% ${STEP_LABEL} SLIs at ${STEP_ELAPSED}s: ${STEP_TOTAL} searches, ${STEP_ERRORS} errors, ${STEP_SLOW} slow"

    if check "$STEP_ERRORS >= $MIN_BAD_OBSERVATIONS && $STEP_ERROR_SHARE > $AVAILABILITY_THRESHOLD"; then
      rollback "${STEP_WEIGHT}% ${STEP_LABEL} availability ${STEP_ERRORS}/${STEP_TOTAL} (${STEP_ERROR_SHARE}) exceeds ${AVAILABILITY_THRESHOLD}"
    fi
    if check "$STEP_SLOW >= $MIN_BAD_OBSERVATIONS && $STEP_SLOW_SHARE > $LATENCY_THRESHOLD"; then
      rollback "${STEP_WEIGHT}% ${STEP_LABEL} latency ${STEP_SLOW}/${STEP_TOTAL} (${STEP_SLOW_SHARE}) exceeds ${LATENCY_THRESHOLD}"
    fi

    if (( STEP_ELAPSED >= PROGRESS_WINDOW_S )); then
      if read_metric STEP_RECENT "sum(increase($TOTAL_METRIC[${PROGRESS_WINDOW_S}s])) or vector(0)" "$EVAL_AT"; then
        :
      else
        rc=$?
        query_failed "$rc" "canary throughput"
        if (( STEP_ELAPSED >= 25 )); then rollback "${STEP_LABEL} throughput evidence is empty at ${STEP_WEIGHT}%"; fi
        continue
      fi
      STEP_PROGRESS_FLOOR=$(calc "$EXPECTED_TRAFFIC_RPS * $STEP_WEIGHT / 100 * $PROGRESS_WINDOW_S * 0.25")
      if check "$STEP_RECENT < $STEP_PROGRESS_FLOOR"; then
        rollback "${STEP_LABEL} throughput stopped at ${STEP_WEIGHT}%: ${STEP_RECENT} completed in ${PROGRESS_WINDOW_S}s, expected at least ${STEP_PROGRESS_FLOOR}"
      fi
    fi

    if check "$STEP_ELAPSED >= $STEP_MINIMUM && $STEP_TOTAL >= $MIN_REQUESTS"; then
      log "${STEP_LABEL} step ${STEP_WEIGHT}% passed: ${STEP_TOTAL} searches; availability ${STEP_ERROR_SHARE} <= ${AVAILABILITY_THRESHOLD}; latency ${STEP_SLOW_SHARE} <= ${LATENCY_THRESHOLD}"
      STEP_PASSED=1
    fi
  done
done

if [[ $RELEASE_STRATEGY == canary ]]; then
  set_weights 0 100 0 || die "could not promote the candidate"
  record_action closed-loop "set Caddy weights 0/100/0 to promote the candidate"
  PROMOTION_REASON="shadow and all weighted canary steps passed; final canary served ${STEP_TOTAL} requests at ${STEP_WEIGHT}%"
else
  set_flag_percent 100 "all configured flag steps passed; promote the candidate" \
    || rollback "could not apply or verify 100% promotion for $FLAG_NAME"
  PROMOTION_REASON="all feature-flag steps passed; $FLAG_NAME verified on for 100/100 probes"
fi
finish promoted "$PROMOTION_REASON"
