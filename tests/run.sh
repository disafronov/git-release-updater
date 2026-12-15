#!/usr/bin/env bash
#
# Runs every registered regression test and reports a summary.
#
# Usage:
#   bash tests/run.sh                    # all tests
#   TEST_FILTER=rollback bash tests/run.sh
#   TEST_KEEP=1 bash tests/run.sh         # keep artifacts even on success

set -u -o pipefail

TEST_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tests/lib.sh
source "$TEST_DIR/lib.sh"

shopt -s nullglob
for case_file in "$TEST_DIR"/cases/*.sh; do
  # shellcheck source=/dev/null
  source "$case_file"
done

# Every test_* function is a test; the display name is the function name
# without the prefix, with dashes instead of underscores.
TEST_NAMES=()
TEST_FUNCS=()
while IFS= read -r fn; do
  TEST_FUNCS+=("$fn")
  TEST_NAMES+=("${fn#test_}")
done < <(compgen -A function | grep '^test_' | sort)

passed=0
failed=0
skipped=0

for i in "${!TEST_NAMES[@]}"; do
  name=${TEST_NAMES[i]}
  fn=${TEST_FUNCS[i]}
  if [[ -n ${TEST_FILTER:-} && $name != *"$TEST_FILTER"* ]]; then
    skipped=$((skipped + 1))
    continue
  fi
  printf '== %s\n' "$name"
  if ( set -e; "$fn" ); then
    printf '   ok\n'
    passed=$((passed + 1))
  else
    printf '   FAILED\n'
    failed=$((failed + 1))
  fi
done

printf '\n%d passed, %d failed, %d skipped\n' "$passed" "$failed" "$skipped"

if (( failed > 0 || ${TEST_KEEP:-0} == 1 )); then
  printf 'artifacts: %s\n' "$TEST_TMP"
else
  rm -rf "$TEST_TMP"
fi

(( failed == 0 ))
