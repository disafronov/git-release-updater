#!/usr/bin/env bash
#
# Tag discovery, SemVer ordering and tag integrity.

test_numeric_version_ordering() {
  new_case
  seed_commit app.txt one
  tag_light v1.9.0
  seed_commit app.txt two
  tag_light v1.10.0
  deploy_clone
  deploy_tag v1.9.0

  run_update
  assert_status 0
  assert_head_tag v1.10.0
  assert_restart_count 1
}

test_prerelease_and_invalid_tags_excluded() {
  new_case
  seed_commit app.txt one
  tag_light v0.9.0
  seed_commit app.txt two
  tag_light v1.0.0
  seed_commit app.txt three
  tag_light v1.1.0-rc.1
  tag_light v1.2
  tag_light v01.3.0
  tag_light release-2.0.0
  deploy_clone
  deploy_tag v0.9.0

  run_update
  assert_status 0
  assert_head_tag v1.0.0
  assert_restart_count 1
}

test_annotated_and_lightweight_tags() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_annotated v1.1.0
  deploy_clone
  deploy_tag v1.0.0

  run_update
  assert_status 0
  assert_head_tag v1.1.0
  assert_restart_count 1

  seed_commit app.txt three
  tag_light v1.2.0
  run_update
  assert_status 0
  assert_head_remote_tag v1.2.0
  assert_restart_count 2
}

test_ambiguous_equivalent_tags_rejected() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  tag_light 1.1.0
  deploy_clone
  deploy_tag v1.0.0

  run_update
  assert_status 3
  assert_log_contains "ambiguous"
  assert_head_tag v1.0.0
  assert_restart_count 0
}

test_no_eligible_tags() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0-rc.1
  deploy_clone

  run_update
  assert_status 0
  assert_log_contains "no stable"
  assert_restart_count 0
}

test_no_downgrade() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v2.0.0
  deploy_clone
  deploy_tag v2.0.0

  # First run records the deployed revision.
  run_update
  assert_status 0
  assert_restart_count 0

  # The newer tag disappears from the remote: the old tag must not be
  # applied over the newer deployed revision.
  git -C "$SEED" tag -d v2.0.0 >/dev/null
  git -C "$SEED" push -q origin :refs/tags/v2.0.0

  run_update
  assert_status 0
  assert_log_contains "downgrade"
  assert_head_tag v2.0.0
  assert_restart_count 0
}

test_moved_stable_tag_rejected() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  deploy_clone
  deploy_tag v1.0.0

  # First run records the deployed revision.
  run_update
  assert_status 0

  seed_commit app.txt two
  git -C "$SEED" tag -f v1.0.0 >/dev/null
  git -C "$SEED" push -q -f origin refs/tags/v1.0.0

  run_update
  assert_status 4
  assert_log_contains "must not move"
  assert_head_tag v1.0.0
  assert_restart_count 0
}

test_stale_local_tag_ignored() {
  new_case
  seed_commit app.txt one
  tag_light v1.0.0
  seed_commit app.txt two
  tag_light v1.1.0
  deploy_clone
  deploy_tag v1.0.0
  # Local-only tag that the remote knows nothing about.
  git -C "$DEPLOY" tag v9.9.9

  run_update
  assert_status 0
  assert_log_contains "ignoring local tag"
  assert_head_tag v1.1.0
  assert_restart_count 1
}
