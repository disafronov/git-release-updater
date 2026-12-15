#!/usr/bin/env bash
#
# Remote and fetch failures must leave the checkout untouched.

test_remote_failure_no_change() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  deploy_clone
  deploy_tag v1.0.0
  git -C "$DEPLOY" remote set-url origin "$CASE_DIR/missing.git"

  run_update
  assert_status 3
  assert_head_tag v1.0.0
  assert_restart_count 0
}

test_fetch_failure_no_change() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  install_git_wrapper

  run_update FAIL_GIT_FETCH=1
  assert_status 3
  assert_head_tag v1.0.0
  assert_restart_count 0
}

test_switch_failure_no_change() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  install_git_wrapper
  target=$(commit_sha refs/tags/v1.1.0)

  run_update FAIL_GIT_SWITCH_TO="$target"
  assert_status 4
  assert_head_tag v1.0.0
  assert_restart_count 0
}
