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
*) exit 64 ;;
esac
SH
chmod +x "$test_directory/bin/gh"

# pull number branch age_seconds checks [labels [auto_merge [cross_repository]]]
pull() {
    jq -n -c --argjson number "$1" --arg ref "$2" --argjson age "$3" --argjson checks "$4" \
        --argjson labels "${5-[]}" --argjson auto "${6-true}" --argjson cross "${7-false}" \
        '{number: $number, headRefName: $ref, isCrossRepository: $cross,
            autoMergeRequest: (if $auto then {} else null end),
            labels: ($labels | map({name: .})),
            updatedAt: (now - $age | todate),
            statusCheckRollup: $checks}'
}

old=36000
none='[]'
status='[{"__typename": "StatusContext", "context": "renovate/stability-days"}]'
run='[{"__typename": "StatusContext", "context": "renovate/stability-days"},
    {"__typename": "CheckRun", "name": "Build", "conclusion": "CANCELLED"}]'
{
    pull 1 renovate/a "$old" "$none"
    pull 2 renovate/b "$old" "$status"
    pull 3 renovate/c "$old" "$run"
    pull 4 renovate/d 600 "$none"
    pull 5 renovate/e "$old" "$none" '["rebase"]'
    pull 6 renovate/f "$old" "$none" '[]' false
    pull 7 renovate/g "$old" "$none" '[]' true true
    pull 8 feature "$old" "$none"
    pull 9 renovate/h "$old" null
} | jq -s . >"$test_directory/pulls.json"

run_watchdog() {
    : >"$test_directory/calls"
    PATH="$test_directory/bin:$PATH" FIXTURES="$test_directory" GH_FAIL=$1 \
        GITHUB_REPOSITORY=shields/typefaceoff sh "$script" >"$test_directory/stdout" 2>&1
}

run_watchdog none
expected='api --method POST repos/shields/typefaceoff/issues/1/labels -f labels[]=rebase
api --method POST repos/shields/typefaceoff/issues/2/labels -f labels[]=rebase
api --method POST repos/shields/typefaceoff/issues/9/labels -f labels[]=rebase'
if [ "$(cat "$test_directory/calls")" != "$expected" ]; then
    echo "labeled the wrong pull requests:" >&2
    cat "$test_directory/calls" >&2
    exit 1
fi
grep -q '^Asked Renovate to rebase #2,' "$test_directory/stdout"

for failure in list label; do
    if run_watchdog "$failure"; then
        echo "a failed gh $failure succeeded" >&2
        exit 1
    fi
done
