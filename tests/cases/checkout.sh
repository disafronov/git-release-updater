#!/usr/bin/env bash
#
# Checkout safety: local changes, collisions, onboarding and no-op updates.

test_dirty_worktree_refused() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  printf 'dirty\n' >> "$DEPLOY/app.txt"

  run_update
  assert_status 4
  assert_log_contains "staged or unstaged"
  assert_head_tag v1.0.0
  assert_restart_count 0
}

test_staged_change_refused() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  printf 'staged\n' >> "$DEPLOY/app.txt"
  git -C "$DEPLOY" add app.txt

  run_update
  assert_status 4
  assert_head_tag v1.0.0
  assert_restart_count 0
}

test_untracked_collision_protected() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit secret.conf two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  printf 'LOCAL\n' > "$DEPLOY/secret.conf"

  run_update
  assert_status 4
  assert_head_tag v1.0.0
  assert_restart_count 0
  assert_file_content "$DEPLOY/secret.conf" "LOCAL"
}

test_ignored_collision_protected() {
  new_case
  seed_commit .gitignore "local.secret"
  tag_light v1.0.0
  seed_commit_forced local.secret "tracked now"
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  printf 'LOCAL IGNORED\n' > "$DEPLOY/local.secret"

  run_update
  assert_status 4
  assert_head_tag v1.0.0
  assert_restart_count 0
  assert_file_content "$DEPLOY/local.secret" "LOCAL IGNORED"
}

test_local_secret_file_preserved() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  printf 'SECRET=1\n' > "$DEPLOY/.env"
  printf '.env\n' > "$DEPLOY/.git/info/exclude"

  run_update
  assert_status 0
  assert_head_tag v1.1.0
  assert_restart_count 1
  assert_file_content "$DEPLOY/.env" "SECRET=1"
}

test_same_commit_no_restart() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0

  run_update
  assert_status 0
  assert_head_tag v1.1.0
  assert_restart_count 0
}

test_diverged_head_requires_initialize() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  printf 'local work\n' > "$DEPLOY/local.txt"
  git -C "$DEPLOY" add local.txt
  git -C "$DEPLOY" commit -q -m "local deployment work"
  local_head=$(git -C "$DEPLOY" rev-parse HEAD)

  run_update
  assert_status 4
  assert_log_contains "GRU_INITIALIZE"
  assert_head "$local_head"
  assert_restart_count 0

  run_update GRU_INITIALIZE=1
  assert_status 0
  assert_head_tag v1.1.0
  assert_restart_count 1
}

test_branch_head_fast_forward_allowed() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  deploy_clone
  seed_commit app.txt three
  tag_light v1.1.0

  run_update
  assert_status 0
  assert_head_remote_tag v1.1.0
  assert_restart_count 1
}
