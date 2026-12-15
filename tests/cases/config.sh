#!/usr/bin/env bash
#
# Configuration validation.

test_missing_required_config() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  deploy_clone
  deploy_tag v1.0.0

  run_update GRU_SYSTEMD_UNIT=
  assert_status 1
  assert_log_contains "GRU_SYSTEMD_UNIT"
}

test_not_a_git_checkout() {
  new_case
  mkdir -p "$CASE_DIR/not-a-repo"

  run_update GRU_CHECKOUT="$CASE_DIR/not-a-repo"
  assert_status 4
  assert_log_contains "not a Git work tree"
}

test_insecure_config_file_rejected() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  deploy_clone
  deploy_tag v1.0.0
  config=$CASE_DIR/instance.env
  printf 'GRU_CHECKOUT=%s\n' "$DEPLOY" > "$config"
  chmod 666 "$config"

  run_update GRU_CONFIG_FILE="$config"
  assert_status 1
  assert_log_contains "writable by group or others"
}

test_secure_config_file_accepted() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  deploy_clone
  deploy_tag v1.0.0
  config=$CASE_DIR/instance.env
  printf 'GRU_CHECKOUT=%s\n' "$DEPLOY" > "$config"
  chmod 600 "$config"

  run_update GRU_CONFIG_FILE="$config"
  assert_status 0
}
