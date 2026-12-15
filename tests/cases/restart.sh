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

test_interrupted_rollback_resumes_restart() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  prev=$(commit_sha refs/tags/v1.0.0)
  install_git_wrapper

  # The target restart fails and the process dies right after the rollback
  # switch, before the previous revision was restarted.
  run_update FAKE_RESTART_FAIL=first CRASH_GIT_SWITCH_TO="$prev"
  assert_status 137
  assert_head_tag v1.0.0
  assert_restart_count 1

  # The rollback restart is still owed: the next run must not treat the
  # previous revision as applied without restarting it.
  run_update
  assert_status 0
  assert_log_contains "rollback recovered"
  assert_restart_count 3
}

test_failed_rollback_restart_stays_pending() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0

  run_update FAKE_RESTART_FAIL=always
  assert_status 5
  assert_head_tag v1.0.0
  assert_restart_count 2

  # The rollback restart failed, so it is retried before anything else.
  run_update
  assert_status 0
  assert_log_contains "rollback recovered"
  assert_restart_count 4
}

test_rollback_restarts_inactive_unit_that_was_active() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0

  # The failed target restart leaves the unit inactive. It was active before
  # the update, so the rollback must still attempt to restore it.
  run_update FAKE_RESTART_FAIL=always FAKE_UNIT_STATE_AFTER_FAIL=inactive
  assert_status 5
  assert_head_tag v1.0.0
  assert_restart_count 2

  # Not an intentionally stopped unit: the retry happens even though
  # systemctl reports it inactive.
  run_update
  assert_status 0
  assert_log_contains "rollback recovered"
  assert_restart_count 4
}

test_pending_recovery_refuses_dirty_checkout() {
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

  printf 'dirty\n' >>"$DEPLOY/app.txt"
  run_update
  assert_status 4
  assert_log_contains "staged or unstaged"
  assert_restart_count 0

  git -C "$DEPLOY" checkout -- app.txt
  run_update
  assert_status 0
  assert_restart_count 1
}

test_rollback_recovery_refuses_dirty_checkout() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  prev=$(commit_sha refs/tags/v1.0.0)
  install_git_wrapper

  run_update FAKE_RESTART_FAIL=first CRASH_GIT_SWITCH_TO="$prev"
  assert_status 137
  assert_head_tag v1.0.0
  assert_restart_count 1

  printf 'dirty\n' >>"$DEPLOY/app.txt"
  run_update
  assert_status 4
  assert_log_contains "staged or unstaged"
  assert_restart_count 1

  git -C "$DEPLOY" checkout -- app.txt
  run_update
  assert_status 0
  assert_log_contains "rollback recovered"
  assert_restart_count 3
}

test_rollback_recovery_rejects_unexpected_head() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  prev=$(commit_sha refs/tags/v1.0.0)
  install_git_wrapper

  run_update FAKE_RESTART_FAIL=first CRASH_GIT_SWITCH_TO="$prev"
  assert_status 137
  assert_head_tag v1.0.0
  assert_restart_count 1

  git -C "$DEPLOY" commit -q --allow-empty -m "unexpected local commit"
  run_update
  assert_status 4
  assert_log_contains "manual intervention"
  assert_restart_count 1
}

test_pending_recovery_rejects_unexpected_head() {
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

  git -C "$DEPLOY" commit -q --allow-empty -m "unexpected local commit"
  run_update
  assert_status 4
  assert_log_contains "manual intervention"
  assert_restart_count 0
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
