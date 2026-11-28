#!/usr/bin/env bash
# ai-generated: 100% - shared telemetry validation helpers for the deployment gate

telemetry_reject() {
  LAST_TELEMETRY_REJECTION=$1
  log "telemetry unavailable: $1"
}

telemetry_parse_prometheus_response() {
  local body=$1 query=$2 status result_type n value
  if ! status=$(jq -r '.status' <<<"$body" 2>/dev/null); then
    status=
  fi
  [[ $status == success ]] || { log "prom_query: ${body:0:300}"; return 1; }
  if ! result_type=$(jq -r '.data.resultType' <<<"$body" 2>/dev/null); then
    log "prom_query: malformed result for $query"
    return 1
  fi

  case $result_type in
    scalar)
      if ! value=$(jq -r '.data.result[1]' <<<"$body" 2>/dev/null); then
        log "prom_query: malformed scalar result for $query"
        return 1
      fi
      ;;
    vector)
      if ! n=$(jq -r '.data.result | length' <<<"$body" 2>/dev/null) || [[ ! $n =~ ^[0-9]+$ ]]; then
        log "prom_query: malformed vector result for $query"
        return 1
      fi
      (( n == 0 )) && return 2
      (( n == 1 )) || { log "prom_query: $n series, expected one (aggregate with sum): $query"; return 1; }
      if ! value=$(jq -r '.data.result[0].value[1]' <<<"$body" 2>/dev/null); then
        log "prom_query: malformed vector sample for $query"
        return 1
      fi
      ;;
    *)
      log "prom_query: a range or string result, expected one number: $query"
      return 1
      ;;
  esac

  case $value in
    NaN) return 2 ;;
    Inf|+Inf|-Inf) log "prom_query: non-finite result for $query"; return 1 ;;
  esac
  [[ $value =~ ^\+?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][-+]?[0-9]+)?$ ]] \
    || { log "prom_query: invalid or negative numeric result '$value' for $query"; return 1; }
  printf '%s\n' "$value"
}

telemetry_is_nonnegative() {
  [[ $1 =~ ^\+?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][-+]?[0-9]+)?$ ]] \
    && awk "BEGIN { exit !($1 >= 0) }"
}

telemetry_fresh_timestamp() {
  local sample=$1 at=$2 since=$3
  telemetry_is_nonnegative "$sample" \
    && check "$sample >= $since && $sample <= $at && $at - $sample <= $FRESHNESS_LIMIT_S"
}

telemetry_fresh_selector() {
  local metric=$1 at=$2 since=$3 oldest
  oldest=$(( at - FRESHNESS_LIMIT_S ))
  printf '%s and (timestamp(%s) >= %s) and (timestamp(%s) >= %s) and (timestamp(%s) <= %s)' \
    "$metric" "$metric" "$since" "$metric" "$oldest" "$metric" "$at"
}

telemetry_target_observation() {
  local at=$1 sample selector up rc
  if read_metric sample "min(timestamp($UP_METRIC))" "$at"; then
    :
  else
    rc=$?
    telemetry_reject "target sample timestamp query returned status $rc"
    return 2
  fi
  if ! telemetry_fresh_timestamp "$sample" "$at" "$CANARY_READY_S"; then
    telemetry_reject "target sample timestamp '$sample' is stale or predates candidate startup"
    return 2
  fi

  selector=$(telemetry_fresh_selector "$UP_METRIC" "$at" "$CANARY_READY_S")
  if read_metric up "min($selector)" "$at"; then
    :
  else
    rc=$?
    telemetry_reject "fresh target up query returned status $rc"
    return 2
  fi
  if ! telemetry_is_nonnegative "$up" || ! check "$up == 0 || $up == 1"; then
    telemetry_reject "target up value '$up' is outside the valid domain {0,1}"
    return 2
  fi

  if check "$up == 1"; then
    TARGET_LAST_SAMPLE_S=$sample
    TARGET_DOWN_COUNT=0
    LAST_TELEMETRY_REJECTION=
    return 0
  fi

  if check "$sample > $TARGET_LAST_SAMPLE_S"; then
    TARGET_LAST_SAMPLE_S=$sample
    TARGET_DOWN_COUNT=$(( TARGET_DOWN_COUNT + 1 ))
  fi
  if (( TARGET_DOWN_COUNT >= 2 )); then
    log "telemetry confirms the candidate target is down in $TARGET_DOWN_COUNT distinct fresh scrapes"
    return 1
  fi
  telemetry_reject "candidate target is down in one fresh scrape; awaiting confirmation"
  return 2
}

telemetry_collect_gate_metrics() {
  local at=$1 since=$2 total_selector error_selector good_selector
  local total errors good rc
  total_selector=$(telemetry_fresh_selector "$TOTAL_METRIC" "$at" "$since")
  error_selector=$(telemetry_fresh_selector "$ERROR_METRIC" "$at" "$since")
  good_selector=$(telemetry_fresh_selector "$GOOD_BUCKET_METRIC" "$at" "$since")

  if read_metric total "sum($total_selector)" "$at"; then
    :
  else
    rc=$?
    telemetry_reject "total-request metric returned status $rc"
    return "$rc"
  fi
  if read_metric errors "sum($error_selector) or vector(0)" "$at"; then
    :
  else
    rc=$?
    telemetry_reject "error metric returned status $rc"
    return "$rc"
  fi
  if read_metric good "sum($good_selector)" "$at"; then
    :
  else
    rc=$?
    telemetry_reject "required latency bucket returned status $rc"
    return "$rc"
  fi

  if ! telemetry_is_nonnegative "$total"; then
    telemetry_reject "total-request counter '$total' is negative or invalid"
    return 1
  fi
  if ! telemetry_is_nonnegative "$errors"; then
    telemetry_reject "error counter '$errors' is negative or invalid"
    return 1
  fi
  if ! telemetry_is_nonnegative "$good"; then
    telemetry_reject "latency-bucket counter '$good' is negative or invalid"
    return 1
  fi
  if ! check "$errors <= $total && $good <= $total"; then
    telemetry_reject "counter domain violation: errors=$errors, good=$good, total=$total"
    return 1
  fi

  GATE_TOTAL=$total
  GATE_ERRORS=$errors
  GATE_GOOD=$good
  LAST_TELEMETRY_REJECTION=
  return 0
}

telemetry_counters_monotonic() {
  check "$1 >= $4 && $2 >= $5 && $3 >= $6"
}

telemetry_retry_allowed() {
  local elapsed=$1 deadline=$2
  (( elapsed < deadline ))
}

telemetry_weighted_metrics_retryable() {
  local status=$1 has_valid_metrics=$2 elapsed=$3 initial_wait=$4
  (( status == 2 && has_valid_metrics == 0 && elapsed < initial_wait ))
}

telemetry_throughput_state() {
  local recent=$1 floor=$2
  if ! telemetry_is_nonnegative "$recent"; then
    telemetry_reject "throughput sample '$recent' is negative or invalid"
    return 2
  fi
  if check "$recent < $floor"; then
    return 1
  fi
  return 0
}
