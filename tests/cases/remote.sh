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

test_ssh_default_is_noninteractive() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  deploy_clone
  deploy_tag v1.0.0
  use_ssh_remote
  install_fake_ssh

  run_update
  assert_status 3
  assert_ssh_log_contains "BatchMode=yes"
  assert_ssh_log_not_contains "StrictHostKeyChecking=no"
}

test_ssh_core_sshcommand_preserved() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  deploy_clone
  deploy_tag v1.0.0
  # A per-repository deploy key is commonly configured through core.sshCommand.
  git -C "$DEPLOY" config core.sshCommand "ssh -o IdentityFile=/keys/deploy"
  use_ssh_remote
  install_fake_ssh

  run_update
  assert_status 3
  assert_ssh_log_contains "IdentityFile=/keys/deploy"
  assert_ssh_log_not_contains "BatchMode=yes"
}

test_ssh_environment_command_preserved() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  deploy_clone
  deploy_tag v1.0.0
  use_ssh_remote
  install_fake_ssh

  run_update GIT_SSH_COMMAND="ssh -o IdentityFile=/keys/from-env"
  assert_status 3
  assert_ssh_log_contains "IdentityFile=/keys/from-env"
  assert_ssh_log_not_contains "BatchMode=yes"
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

test_explicit_ssh_identity() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  deploy_clone
  deploy_tag v1.0.0
  use_ssh_remote
  install_fake_ssh
  local key="$CASE_DIR/key with spaces"
  touch "$key"
  git -C "$DEPLOY" config core.sshCommand "ssh -o IdentityFile=/keys/ignored"

  run_update GRU_SSH_IDENTITY_FILE="$key" GIT_SSH_COMMAND="ssh -o IdentityFile=/keys/env"
  assert_status 3
  assert_ssh_log_contains "BatchMode=yes"
  assert_ssh_log_contains "IdentitiesOnly=yes"
  assert_ssh_log_contains "IdentityAgent=none"
  assert_ssh_log_contains "$key"
  assert_ssh_log_not_contains "/keys/ignored"
  assert_ssh_log_not_contains "/keys/env"
  assert_restart_count 0
}

test_missing_explicit_ssh_identity() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  deploy_clone
  deploy_tag v1.0.0
  use_ssh_remote
  install_fake_ssh

  run_update GRU_SSH_IDENTITY_FILE="$CASE_DIR/missing"
  assert_status 1
  assert_log_contains "GRU_SSH_IDENTITY_FILE"
  [[ ! -s $FAKE_SSH_LOG ]] || fail "unexpected SSH invocation"
  assert_restart_count 0
}
