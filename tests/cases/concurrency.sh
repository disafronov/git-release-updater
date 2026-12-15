#!/usr/bin/env bash
#
# Per-checkout serialization, including different paths to the same checkout.

test_concurrent_runs_serialized() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  marker=$CASE_DIR/restart.started

  # Hold the lock while the first run is restarting the unit.
  RUN_LOG_PATH=$CASE_DIR/first.log run_update \
    FAKE_RESTART_SLEEP=3 FAKE_RESTART_MARKER="$marker" &
  first_pid=$!

  for _ in {1..60}; do
    [[ -e $marker ]] && break
    sleep 0.1
  done
  [[ -e $marker ]] || fail "first run did not reach the restart"

  # The same checkout reached through a symlink must use the same lock.
  ln -s "$DEPLOY" "$CASE_DIR/deploy-link"
  GRU_CHECKOUT=$CASE_DIR/deploy-link run_update
  assert_status 2
  assert_log_contains "another instance"

  wait "$first_pid"
  assert_restart_count 1
  assert_head_tag v1.1.0
}
