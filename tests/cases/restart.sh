#!/usr/bin/env bash
#
# Service restart, rollback and interruption recovery.

test_restart_failure_rolls_back() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0

  run_update FAKE_RESTART_FAIL=first
  assert_status 5
  assert_log_contains "rolling back"
  assert_log_contains "rolled back"
  assert_head_tag v1.0.0
  assert_restart_count 2
}

test_restart_and_recovery_failure() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0

  run_update FAKE_RESTART_FAIL=always
  assert_status 5
  assert_log_contains "not fully successful"
  assert_head_tag v1.0.0
  assert_restart_count 2
}

test_rollback_switch_failure() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  prev=$(commit_sha refs/tags/v1.0.0)
  install_git_wrapper

  run_update FAKE_RESTART_FAIL=always FAIL_GIT_SWITCH_TO="$prev"
  assert_status 5
  assert_log_contains "rollback"
  assert_head_tag v1.1.0
}

test_inactive_unit_not_started() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0

  run_update FAKE_UNIT_STATE=inactive
  assert_status 0
  assert_log_contains "inactive"
  assert_head_tag v1.1.0
  assert_restart_count 0
}

test_interruption_after_switch_recovers() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  install_git_wrapper
  marker=$CASE_DIR/crash.marker
  : > "$marker"

  # Simulate a crash between the checkout switch and the restart.
  run_update CRASH_GIT_COMMAND=switch CRASH_MARKER="$marker"
  assert_status 137
  assert_head_tag v1.1.0
  assert_restart_count 0

  # The next invocation must restart the already checked out revision instead
  # of treating it as a completed update.
  run_update
  assert_status 0
  assert_log_contains "interrupted"
  assert_head_tag v1.1.0
  assert_restart_count 1
}

test_pending_discarded_when_head_restored() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  install_git_wrapper
  marker=$CASE_DIR/crash.marker
  : > "$marker"

  run_update CRASH_GIT_COMMAND=switch CRASH_MARKER="$marker"
  assert_status 137
  assert_head_tag v1.1.0

  # An operator puts the checkout back while the pending state is still there.
  git -C "$DEPLOY" switch -q --detach refs/tags/v1.0.0

  run_update
  assert_status 0
  assert_log_contains "discarding pending"
  assert_head_tag v1.1.0
  assert_restart_count 1
}
