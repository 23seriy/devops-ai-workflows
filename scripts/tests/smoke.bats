#!/usr/bin/env bats
# Smoke tests for the parsing scripts that workflows call. These lock in the
# output shape so a refactor can't silently break a report.

setup() {
  REPO_ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
  FIX="$REPO_ROOT/scripts/tests/fixtures"
}

@test "kafka: flags exactly one under-replicated and one offline partition" {
  run "$REPO_ROOT/scripts/kafka-partition-report.sh" < "$FIX/kafka-describe.txt"
  [ "$status" -eq 0 ]
  [[ "$output" == *"UNDER-REP orders-1 (replicas=3 isr=2)"* ]]
  [[ "$output" == *"OFFLINE   orders-2"* ]]
  [[ "$output" == *"offline: 1  under-replicated: 1"* ]]
  # healthy partitions and RF=1 topic must not be reported as problems
  [[ "$output" != *"orders-0"* ]]
  [[ "$output" != *"events-0"* ]]
}

@test "kafka: all-healthy input reports zero problems" {
  local f="$BATS_TMPDIR/kafka-healthy.txt"
  printf 'Topic: t  PartitionCount: 1\tReplicationFactor: 2\tConfigs:\n\tTopic: t\tPartition: 0\tLeader: 1\tReplicas: 1,2\tIsr: 1,2\n' > "$f"
  run "$REPO_ROOT/scripts/kafka-partition-report.sh" < "$f"
  [ "$status" -eq 0 ]
  [[ "$output" == *"offline: 0  under-replicated: 0"* ]]
}

@test "slo: attainment and budget consumed" {
  run "$REPO_ROOT/scripts/slo-report.py" "$FIX/sli.csv" --target 99.9
  [ "$status" -eq 0 ]
  [[ "$output" == *"attainment=98.5000%"* ]]
  [[ "$output" == *"budget_used=1500.0%"* ]]
}

@test "slo: fast/slow burn rates" {
  run "$REPO_ROOT/scripts/slo-report.py" "$FIX/sli.csv" --target 99.9 --mode burn
  [ "$status" -eq 0 ]
  [[ "$output" == *"fast(1h)_burn=0.00"* ]]
  [[ "$output" == *"slow(6h)_burn=15.00"* ]]
}

@test "slo: budget breakdown by endpoint" {
  run "$REPO_ROOT/scripts/slo-report.py" "$FIX/sli.csv" --mode breakdown
  [ "$status" -eq 0 ]
  [[ "$output" == *"/checkout	bad_events=600"* ]]
}

@test "log: clusters identical shapes and masks volatile values" {
  run "$REPO_ROOT/scripts/log-pattern-extract.sh" "$FIX/app.log" 10 error
  [ "$status" -eq 0 ]
  # the two timeout lines collapse to one shape with count 2
  [[ "$output" == *"2 ERROR upstream timeout: connect to <IP>:<N> failed after <N>ms"* ]]
  [[ "$output" == *"<UUID>"* ]]
  # INFO lines are excluded at level=error
  [[ "$output" != *"healthcheck ok"* ]]
  [[ "$output" != *"10.0.0.12"* ]]
}
