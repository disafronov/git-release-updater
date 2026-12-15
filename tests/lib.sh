#!/usr/bin/env bash
#
# Shared harness for the git-release-update regression tests.
#
# Every test runs against throwaway repositories and a fake systemctl, so no
# credentials, network access or real systemd services are required.

set -u -o pipefail

LIB_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT_DIR=$(cd "$LIB_DIR/.." && pwd)
UPDATE_CMD="$ROOT_DIR/git-release-update"
ORIG_PATH=$PATH

TEST_TMP=$(mktemp -d "${TMPDIR:-/tmp}/git-release-update-tests.XXXXXX")
export XDG_RUNTIME_DIR="$TEST_TMP/runtime"
export TMPDIR="$TEST_TMP/tmp"
mkdir -p "$XDG_RUNTIME_DIR" "$TMPDIR"

# Keep tests independent from the invoking user's Git configuration.
export GIT_CONFIG_GLOBAL="$TEST_TMP/gitconfig"
export GIT_CONFIG_SYSTEM=/dev/null
: > "$GIT_CONFIG_GLOBAL"
export GIT_AUTHOR_NAME="Test User"
export GIT_AUTHOR_EMAIL="test@example.invalid"
export GIT_COMMITTER_NAME="Test User"
export GIT_COMMITTER_EMAIL="test@example.invalid"

# fail aborts the current test. Tests run in their own subshell, so exiting
# here does not terminate the whole runner.
fail() {
  printf '  FAIL: %s\n' "$*" >&2
  printf '  case dir: %s\n' "${CASE_DIR:-<none>}" >&2
  if [[ -n ${RUN_LOG:-} && -f ${RUN_LOG:-} ]]; then
    printf '  --- updater log ---\n' >&2
    sed 's/^/  | /' "$RUN_LOG" >&2
  fi
  if [[ -d ${DEPLOY:-} ]]; then
    printf '  HEAD: %s\n' "$(git -C "$DEPLOY" rev-parse HEAD 2>/dev/null || echo none)" >&2
    printf '  refs: %s\n' "$(git -C "$DEPLOY" for-each-ref --format='%(refname:short)' refs/tags refs/heads 2>/dev/null | tr '\n' ' ')" >&2
  fi
  exit 1
}

# new_case creates an isolated bare remote, a seed repository and a fake
# systemctl for one test.
new_case() {
  CASE_DIR=$(mktemp -d "$TMPDIR/case.XXXXXX")
  REMOTE=$CASE_DIR/remote.git
  SEED=$CASE_DIR/seed
  DEPLOY=$CASE_DIR/deploy
  BIN=$CASE_DIR/bin
  mkdir -p "$BIN"

  git init -q --bare -b main "$REMOTE"
  git init -q -b main "$SEED"
  git -C "$SEED" remote add origin "$REMOTE"

  write_fake_systemctl "$BIN/systemctl"
  export PATH="$BIN:$ORIG_PATH"
  export FAKE_SYSTEMCTL_LOG="$CASE_DIR/systemctl.log"
  export FAKE_SYSTEMCTL_COUNTER="$CASE_DIR/systemctl.count"
  export FAKE_UNIT_STATE_FILE="$CASE_DIR/unit.state"
  : > "$FAKE_SYSTEMCTL_LOG"
  rm -f "$FAKE_UNIT_STATE_FILE"
  export FAKE_UNIT_STATE=active
  export FAKE_UNIT_STATE_AFTER_FAIL=
  export FAKE_UNIT_LOAD_STATE=loaded
  export FAKE_RESTART_FAIL=never
  export FAKE_RESTART_SLEEP=0
  export FAKE_RESTART_MARKER=
  RUN_LOG=$CASE_DIR/update.log
  RUN_STATUS=
}

write_fake_systemctl() {
  cat > "$1" <<'EOF'
#!/usr/bin/env bash
# Minimal systemctl stand-in used by the regression tests.
set -u
printf '%s\n' "$*" >> "${FAKE_SYSTEMCTL_LOG:?}"
command=${1:-}
shift || true
case $command in
  show)
    printf '%s\n' "${FAKE_UNIT_LOAD_STATE:-loaded}"
    ;;
  is-active)
    state=${FAKE_UNIT_STATE:-active}
    if [[ -f ${FAKE_UNIT_STATE_FILE:-} ]]; then
      state=$(cat "$FAKE_UNIT_STATE_FILE")
    fi
    printf '%s\n' "$state"
    [[ $state == active ]]
    ;;
  restart)
    count=0
    if [[ -f ${FAKE_SYSTEMCTL_COUNTER:?} ]]; then
      count=$(cat "$FAKE_SYSTEMCTL_COUNTER")
    fi
    count=$((count + 1))
    printf '%s' "$count" > "$FAKE_SYSTEMCTL_COUNTER"
    if [[ -n ${FAKE_RESTART_MARKER:-} ]]; then
      touch "$FAKE_RESTART_MARKER"
    fi
    if [[ ${FAKE_RESTART_SLEEP:-0} != 0 ]]; then
      sleep "$FAKE_RESTART_SLEEP"
    fi
    failed=0
    case ${FAKE_RESTART_FAIL:-never} in
      always) failed=1 ;;
      first) [[ $count -eq 1 ]] && failed=1 ;;
      second) [[ $count -eq 2 ]] && failed=1 ;;
    esac
    if [[ $failed == 1 ]]; then
      # A failed restart may leave the unit inactive; the updater must not
      # mistake that for an intentionally stopped unit.
      if [[ -n ${FAKE_UNIT_STATE_AFTER_FAIL:-} ]]; then
        printf '%s' "$FAKE_UNIT_STATE_AFTER_FAIL" > "${FAKE_UNIT_STATE_FILE:?}"
      fi
      exit 1
    fi
    printf 'active' > "${FAKE_UNIT_STATE_FILE:?}"
    ;;
esac
exit 0
EOF
  chmod +x "$1"
}

# install_git_wrapper puts a git shim first in PATH. It can inject failures
# and simulate a crash of the updater at a given Git command.
install_git_wrapper() {
  local real_git
  real_git=$(PATH=$ORIG_PATH command -v git)
  cat > "$BIN/git" <<EOF
#!/usr/bin/env bash
# Test shim around the real git binary.
set -u
real_git=$real_git
contains() {
  local needle=\$1 item
  shift
  for item in "\$@"; do
    [[ \$item == "\$needle" ]] && return 0
  done
  return 1
}
if [[ \${FAIL_GIT_FETCH:-0} == 1 ]] && contains fetch "\$@"; then
  echo "injected: git fetch failure" >&2
  exit 128
fi
if [[ -n \${FAIL_GIT_SWITCH_TO:-} ]] && contains switch "\$@"; then
  if contains "\${FAIL_GIT_SWITCH_TO}" "\$@"; then
    echo "injected: git switch failure" >&2
    exit 1
  fi
fi
if [[ -n \${CRASH_GIT_COMMAND:-} && -e \${CRASH_MARKER:-/nonexistent} ]] && contains "\${CRASH_GIT_COMMAND}" "\$@"; then
  "\$real_git" "\$@" || exit \$?
  rm -f "\$CRASH_MARKER"
  kill -9 \$PPID
  exit 0
fi
if [[ -n \${CRASH_GIT_SWITCH_TO:-} ]] && contains switch "\$@" && contains "\${CRASH_GIT_SWITCH_TO}" "\$@"; then
  "\$real_git" "\$@" || exit \$?
  kill -9 \$PPID
  exit 0
fi
exec "\$real_git" "\$@"
EOF
  chmod +x "$BIN/git"
}

# install_fake_ssh puts an ssh stand-in first in PATH. It records how Git
# invoked it and behaves like an unreachable host.
install_fake_ssh() {
  cat > "$BIN/ssh" <<'EOF'
#!/usr/bin/env bash
# Test stand-in for ssh: record the invocation, then fail the connection.
set -u
printf '%s\n' "$*" >> "${FAKE_SSH_LOG:?}"
exit 255
EOF
  chmod +x "$BIN/ssh"
  export FAKE_SSH_LOG="$CASE_DIR/ssh.log"
  : > "$FAKE_SSH_LOG"
}

# use_ssh_remote points the deployment remote at an SSH URL so that the
# effective SSH command can be observed.
use_ssh_remote() {
  git -C "$DEPLOY" remote set-url origin ssh://git@example.invalid/repo.git
}

# --- repository helpers ----------------------------------------------------

seed_commit() {
  local file=$1 content=$2 message=${3:-"update $1"}
  printf '%s\n' "$content" > "$SEED/$file"
  git -C "$SEED" add -- "$file"
  git -C "$SEED" commit -q -m "$message"
  git -C "$SEED" push -q origin main
}

seed_commit_forced() {
  local file=$1 content=$2 message=${3:-"add $1"}
  printf '%s\n' "$content" > "$SEED/$file"
  git -C "$SEED" add -f -- "$file"
  git -C "$SEED" commit -q -m "$message"
  git -C "$SEED" push -q origin main
}

tag_light() {
  git -C "$SEED" tag "$1"
  git -C "$SEED" push -q origin "refs/tags/$1"
}

tag_annotated() {
  git -C "$SEED" tag -a "$1" -m "release $1"
  git -C "$SEED" push -q origin "refs/tags/$1"
}

deploy_clone() {
  git clone -q "$REMOTE" "$DEPLOY"
}

deploy_tag() {
  git -C "$DEPLOY" switch -q --detach "refs/tags/$1"
}

commit_sha() {
  git -C "$DEPLOY" rev-parse "$1^{commit}"
}

# remote_tag_commit resolves a tag in the seed repository; use it for tags
# created after the deployment checkout was cloned.
remote_tag_commit() {
  git -C "$SEED" rev-parse "refs/tags/$1^{commit}"
}

# --- running the updater ---------------------------------------------------

run_update() {
  local -a extra=("$@")
  local log=${RUN_LOG_PATH:-$CASE_DIR/update.log}
  RUN_LOG=$log
  set +e
  (
    cd "$CASE_DIR" || exit 99
    env \
      GRU_CHECKOUT="${GRU_CHECKOUT:-$DEPLOY}" \
      GRU_GIT_USER="$(id -un)" \
      GRU_REMOTE=origin \
      GRU_SYSTEMD_UNIT=test-app.service \
      "${extra[@]}" \
      bash "$UPDATE_CMD"
  ) >"$log" 2>&1
  RUN_STATUS=$?
  set -e
  return 0
}

# --- assertions ------------------------------------------------------------

assert_status() {
  [[ $RUN_STATUS == "$1" ]] || fail "expected exit status $1, got $RUN_STATUS"
}

assert_log_contains() {
  grep -q -- "$1" "$RUN_LOG" || fail "log does not contain: $1"
}

assert_log_not_contains() {
  grep -q -- "$1" "$RUN_LOG" && fail "log unexpectedly contains: $1"
  return 0
}

assert_head() {
  local got
  got=$(git -C "$DEPLOY" rev-parse HEAD)
  [[ $got == "$1" ]] || fail "expected HEAD $1, got $got"
}

assert_head_tag() {
  assert_head "$(commit_sha "refs/tags/$1")"
}

assert_head_remote_tag() {
  assert_head "$(remote_tag_commit "$1")"
}

assert_restart_count() {
  local got
  got=$(grep -c '^restart ' "$FAKE_SYSTEMCTL_LOG" || true)
  [[ $got == "$1" ]] || fail "expected $1 restart(s), got $got"
}

assert_ssh_log_contains() {
  grep -q -- "$1" "$FAKE_SSH_LOG" || fail "ssh log does not contain: $1"
}

assert_ssh_log_not_contains() {
  grep -q -- "$1" "$FAKE_SSH_LOG" && fail "ssh log unexpectedly contains: $1"
  return 0
}

assert_file_content() {
  [[ -f $1 && $(cat "$1") == "$2" ]] || fail "file $1 does not contain the expected content"
}
