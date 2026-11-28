# ai-generated: 100% - deterministic fault-injection tests for deployment telemetry helpers

from __future__ import annotations

import subprocess
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[1]


def run_bash(body: str) -> subprocess.CompletedProcess[str]:
    script = f"""
set -euo pipefail
source "{ROOT.as_posix()}/deploy-telemetry.sh"
check() {{ awk "BEGIN {{ exit !($1) }}"; }}
log() {{ LOGS+=("$*"); }}
LOGS=()
LAST_TELEMETRY_REJECTION=
FRESHNESS_LIMIT_S=12
CANARY_READY_S=100
TARGET_LAST_SAMPLE_S=-1
TARGET_DOWN_COUNT=0
UP_METRIC='up{{job="svcdesk",track="canary"}}'
TOTAL_METRIC=total_metric
ERROR_METRIC=error_metric
GOOD_BUCKET_METRIC=good_bucket_metric
GATE_TOTAL=previous
GATE_ERRORS=previous
GATE_GOOD=previous
MOCK_INDEX=0
MOCK_RESULTS=()
MOCK_QUERIES=()
read_metric() {{
  local variable=$1 query=$2 result rc value
  MOCK_QUERIES+=("$query")
  result=${{MOCK_RESULTS[$MOCK_INDEX]}}
  MOCK_INDEX=$(( MOCK_INDEX + 1 ))
  rc=${{result%%:*}}
  value=${{result#*:}}
  if (( rc == 0 )); then
    printf -v "$variable" '%s' "$value"
  fi
  return "$rc"
}}
{body}
"""
    return subprocess.run(
        ["bash", "-c", script],
        capture_output=True,
        text=True,
        cwd=ROOT,
        check=False,
    )


def test_target_up_zero_then_fresh_one_is_retried_then_accepted():
    result = run_bash(
        """
MOCK_RESULTS=(0:101 0:0 0:106 0:1)
if telemetry_target_observation 103; then exit 10; else rc=$?; fi
[[ $rc == 2 && $TARGET_DOWN_COUNT == 1 ]]
telemetry_target_observation 108
[[ $TARGET_DOWN_COUNT == 0 && $TARGET_LAST_SAMPLE_S == 106 ]]
"""
    )
    assert result.returncode == 0, result.stderr


@pytest.mark.parametrize(
    ("sample_result", "expected_reason"),
    [
        ("0:80", "predates candidate startup"),
        ("1:api-error", "timestamp query returned status 1"),
        ("2:empty-series", "timestamp query returned status 2"),
    ],
)
def test_target_sample_requires_fresh_post_start_evidence(sample_result, expected_reason):
    result = run_bash(
        f"""
MOCK_RESULTS=({sample_result})
if telemetry_target_observation 103; then exit 10; else rc=$?; fi
[[ $rc == 2 ]]
[[ $LAST_TELEMETRY_REJECTION == *"{expected_reason}"* ]]
"""
    )
    assert result.returncode == 0, result.stderr


@pytest.mark.parametrize(
    ("result_set", "expected_reason", "expected_status"),
    [
        ("0:50 0:0 2:missing-bucket", "required latency bucket returned status 2", 2),
        ("0:-1 0:0 0:0", "total-request counter", 1),
        ("0:50 0:-1 0:0", "error counter", 1),
        ("0:50 0:0 0:NaN", "latency-bucket counter", 1),
        ("0:50 0:51 0:49", "counter domain violation", 1),
        ("0:50 0:0 0:51", "counter domain violation", 1),
        ("1:malformed-response", "total-request metric returned status 1", 1),
        ("2:NaN", "total-request metric returned status 2", 2),
    ],
)
def test_invalid_or_incomplete_metrics_never_replace_snapshot(result_set, expected_reason, expected_status):
    result = run_bash(
        f"""
MOCK_RESULTS=({result_set})
if telemetry_collect_gate_metrics 103 100; then exit 10; else rc=$?; fi
[[ $rc == {expected_status} ]]
[[ $GATE_TOTAL == previous && $GATE_ERRORS == previous && $GATE_GOOD == previous ]]
[[ $LAST_TELEMETRY_REJECTION == *"{expected_reason}"* ]]
"""
    )
    assert result.returncode == 0, result.stderr


def test_valid_metric_cycle_requires_the_latency_bucket_and_uses_fresh_selectors():
    result = run_bash(
        """
MOCK_RESULTS=(0:50 0:2 0:47)
telemetry_collect_gate_metrics 103 100
[[ $GATE_TOTAL == 50 && $GATE_ERRORS == 2 && $GATE_GOOD == 47 ]]
[[ ${MOCK_INDEX} == 3 ]]
[[ ${MOCK_QUERIES[0]} == *"timestamp(total_metric)"* ]]
[[ ${MOCK_QUERIES[0]} == *">= 100"* && ${MOCK_QUERIES[0]} == *">= 91"* ]]
[[ ${MOCK_QUERIES[2]} != *"or vector(0)"* ]]
"""
    )
    assert result.returncode == 0, result.stderr


def test_stale_target_sample_is_unavailable_not_healthy():
    result = run_bash(
        """
MOCK_RESULTS=(0:90)
if telemetry_target_observation 103; then exit 10; else rc=$?; fi
[[ $rc == 2 && $TARGET_DOWN_COUNT == 0 ]]
"""
    )
    assert result.returncode == 0, result.stderr


def test_two_distinct_fresh_down_samples_confirm_unhealthy_candidate():
    result = run_bash(
        """
MOCK_RESULTS=(0:101 0:0 0:106 0:0)
if telemetry_target_observation 103; then exit 10; else rc=$?; fi
[[ $rc == 2 ]]
if telemetry_target_observation 108; then exit 10; else rc=$?; fi
[[ $rc == 1 && $TARGET_DOWN_COUNT == 2 ]]
"""
    )
    assert result.returncode == 0, result.stderr


def test_repeated_timestamp_does_not_confirm_a_second_down_scrape():
    result = run_bash(
        """
MOCK_RESULTS=(0:101 0:0 0:101 0:0)
if telemetry_target_observation 103; then exit 10; else rc=$?; fi
if telemetry_target_observation 104; then exit 10; else rc=$?; fi
[[ $rc == 2 && $TARGET_DOWN_COUNT == 1 ]]
"""
    )
    assert result.returncode == 0, result.stderr


def test_counter_reset_and_stopped_throughput_are_rejected():
    result = run_bash(
        """
if telemetry_counters_monotonic 10 1 9 11 1 9; then exit 10; fi
if telemetry_throughput_state 0 20; then exit 11; else rc=$?; fi
[[ $rc == 1 ]]
"""
    )
    assert result.returncode == 0, result.stderr


def test_persistent_unavailable_telemetry_expires_at_deadline():
    result = run_bash(
        """
telemetry_retry_allowed 150 155
if telemetry_retry_allowed 155 155; then exit 10; fi
"""
    )
    assert result.returncode == 0, result.stderr


def test_weighted_step_retries_only_initial_missing_telemetry():
    result = run_bash(
        """
telemetry_weighted_metrics_retryable 2 0 5 25
if telemetry_weighted_metrics_retryable 2 1 5 25; then exit 10; fi
if telemetry_weighted_metrics_retryable 2 0 25 25; then exit 11; fi
if telemetry_weighted_metrics_retryable 1 0 5 25; then exit 12; fi
"""
    )
    assert result.returncode == 0, result.stderr


@pytest.mark.parametrize(
    ("body", "expected_status", "expected_value"),
    [
        (
            '{"status":"success","data":{"resultType":"vector","result":[{"metric":{},"value":[103,"NaN"]}]}}',
            2,
            "",
        ),
        ("not-json", 1, ""),
        (
            '{"status":"success","data":{"resultType":"vector","result":[]}}',
            2,
            "",
        ),
        (
            '{"status":"success","data":{"resultType":"vector","result":[{"metric":{},"value":[103,"-1"]}]}}',
            1,
            "",
        ),
        (
            '{"status":"success","data":{"resultType":"vector","result":[{"metric":{},"value":[103,"12.5"]}]}}',
            0,
            "12.5",
        ),
    ],
)
def test_prometheus_response_parser_classifies_malformed_and_non_numeric_evidence(
    body, expected_status, expected_value
):
    result = run_bash(
        f"""
if value=$(telemetry_parse_prometheus_response '{body}' test_query); then rc=0; else rc=$?; fi
[[ $rc == {expected_status} ]]
[[ $value == '{expected_value}' ]]
"""
    )
    assert result.returncode == 0, result.stderr


def test_invalid_weighted_step_snapshot_fails_closed():
    result = run_bash(
        """
MOCK_RESULTS=(0:100 0:0 2:missing-bucket)
if telemetry_collect_gate_metrics 203 200; then exit 10; else rc=$?; fi
[[ $rc == 2 ]]
[[ $GATE_TOTAL == previous && $GATE_ERRORS == previous && $GATE_GOOD == previous ]]
"""
    )
    assert result.returncode == 0, result.stderr
