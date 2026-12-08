#!/bin/sh
# Copyright © 2026 Michael Shields
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

set -eu

script="$(cd "$(dirname "$0")" && pwd)/ci-watchdog.sh"
test_directory=$(mktemp -d "${TMPDIR:-/tmp}/typefaceoff-ci-watchdog.XXXXXX")
trap 'rm -rf "$test_directory"' EXIT
mkdir "$test_directory/bin"
cat >"$test_directory/bin/gh" <<'SH'
#!/bin/sh
case "$1 $2" in
"pr list")
    cat "$FIXTURES/pulls.json"
    [ "$GH_FAIL" != list ]
    ;;
"api --method")
    printf '%s\n' "$*" >>"$FIXTURES/calls"
    [ "$GH_FAIL" != label ]
    ;;
"api repos/"*)
    printf '%s\n' "$2" >>"$FIXTURES/compares"
    case "$2" in
    *...behind) echo 2 ;;
    *) echo 0 ;;
    esac
    [ "$GH_FAIL" != compare ]
    ;;
*) exit 64 ;;
esac
SH
chmod +x "$test_directory/bin/gh"

# pull number branch age_seconds head checks [labels [auto_merge [cross_repository]]]
pull() {
    jq -n -c --argjson number "$1" --arg ref "$2" --argjson age "$3" --arg head "$4" \
        --argjson checks "$5" --argjson labels "${6-[]}" --argjson auto "${7-true}" \
        --argjson cross "${8-false}" \
        '{number: $number, baseRefName: "main", headRefName: $ref, headRefOid: $head,
            isCrossRepository: $cross,
            autoMergeRequest: (if $auto then {} else null end),
            labels: ($labels | map({name: .})),
            updatedAt: (now - $age | todate),
            statusCheckRollup: $checks}'
}

old=36000
none='[]'
status='[{"__typename": "StatusContext", "context": "renovate/stability-days"}]'
cancelled='[{"__typename": "StatusContext", "context": "renovate/stability-days"},
    {"__typename": "CheckRun", "name": "Build", "status": "COMPLETED", "conclusion": "CANCELLED"}]'
failed='[{"__typename": "CheckRun", "name": "Lint", "status": "COMPLETED", "conclusion": "SUCCESS"},
    {"__typename": "CheckRun", "name": "Build", "status": "COMPLETED", "conclusion": "FAILURE"}]'
timed_out='[{"__typename": "CheckRun", "name": "Build", "status": "COMPLETED", "conclusion": "TIMED_OUT"}]'
startup_failure='[{"__typename": "CheckRun", "name": "Build", "status": "COMPLETED",
    "conclusion": "STARTUP_FAILURE"}]'
running='[{"__typename": "CheckRun", "name": "Lint", "status": "COMPLETED", "conclusion": "FAILURE"},
    {"__typename": "CheckRun", "name": "Build", "status": "IN_PROGRESS", "conclusion": ""}]'
passed='[{"__typename": "CheckRun", "name": "Lint", "status": "COMPLETED", "conclusion": "SUCCESS"},
    {"__typename": "CheckRun", "name": "Build", "status": "COMPLETED", "conclusion": "SKIPPED"}]'
{
    pull 1 renovate/a "$old" current "$none"
    pull 2 renovate/b "$old" current "$status"
    pull 3 renovate/c "$old" behind "$cancelled"
    pull 4 renovate/d 600 current "$none"
    pull 5 renovate/e "$old" behind "$failed" '["rebase"]'
    pull 6 renovate/f "$old" current "$none" '[]' false
    pull 7 renovate/g "$old" current "$none" '[]' true true
    pull 8 feature "$old" behind "$failed"
    pull 9 renovate/h "$old" current null
    pull 10 renovate/i 600 behind "$failed"
    pull 11 renovate/j "$old" current "$failed"
    pull 12 renovate/k "$old" behind "$running"
    pull 13 renovate/l "$old" behind "$passed"
    pull 14 renovate/m "$old" behind "$timed_out"
    pull 15 renovate/n "$old" behind "$startup_failure"
} | jq -s . >"$test_directory/pulls.json"

run_watchdog() {
    : >"$test_directory/calls"
    : >"$test_directory/compares"
    PATH="$test_directory/bin:$PATH" FIXTURES="$test_directory" GH_FAIL=$1 \
        GITHUB_REPOSITORY=shields/typefaceoff sh "$script" >"$test_directory/stdout" 2>&1
}

run_watchdog none
expected='api --method POST repos/shields/typefaceoff/issues/1/labels -f labels[]=rebase
api --method POST repos/shields/typefaceoff/issues/2/labels -f labels[]=rebase
api --method POST repos/shields/typefaceoff/issues/9/labels -f labels[]=rebase
api --method POST repos/shields/typefaceoff/issues/3/labels -f labels[]=rebase
api --method POST repos/shields/typefaceoff/issues/10/labels -f labels[]=rebase
api --method POST repos/shields/typefaceoff/issues/14/labels -f labels[]=rebase
api --method POST repos/shields/typefaceoff/issues/15/labels -f labels[]=rebase'
if [ "$(cat "$test_directory/calls")" != "$expected" ]; then
    echo "labeled the wrong pull requests:" >&2
    cat "$test_directory/calls" >&2
    exit 1
fi
expected='repos/shields/typefaceoff/compare/main...behind
repos/shields/typefaceoff/compare/main...behind
repos/shields/typefaceoff/compare/main...current
repos/shields/typefaceoff/compare/main...behind
repos/shields/typefaceoff/compare/main...behind'
if [ "$(cat "$test_directory/compares")" != "$expected" ]; then
    echo "compared the wrong pull requests:" >&2
    cat "$test_directory/compares" >&2
    exit 1
fi
grep -q '^Asked Renovate to rebase #2, whose head commit has no CI checks\.$' "$test_directory/stdout"
grep -q '^Asked Renovate to rebase #10, whose CI failed and which is behind its base branch by 2 commit' "$test_directory/stdout"

for failure in list label compare; do
    if run_watchdog "$failure"; then
        echo "a failed gh $failure succeeded" >&2
        exit 1
    fi
done
