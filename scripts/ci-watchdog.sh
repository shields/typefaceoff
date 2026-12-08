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

# CI runs only on pushes and Renovate rebases only on conflict, so a Renovate pull request waits
# forever when its head commit got no CI run, as when Actions creates no runs, or when its CI
# failed on a base branch that has since changed, as when the base branch itself was broken.
# Renovate rebases a pull request that carries its rebase label, and the push runs CI. A failed
# pull request is retried only when its base branch has moved, so each base branch commit retries
# it at most once. A push updates the pull request, so its update time bounds the head commit's
# age. Adding a label through the issues API creates the label if the repository lacks it.

repo=${GITHUB_REPOSITORY:?repository required}
min_age_minutes=${MIN_AGE_MINUTES:-180}

pulls=$(gh pr list --repo "$repo" --state open --limit 1000 \
    --json number,baseRefName,headRefName,headRefOid,isCrossRepository,autoMergeRequest,labels,updatedAt,statusCheckRollup)
renovate='.[]
    | select((.headRefName | startswith("renovate/")) and .isCrossRepository == false
        and .autoMergeRequest != null
        and (.labels | map(.name) | index("rebase") | not))
    | .runs = [(.statusCheckRollup // [])[] | select(.__typename == "CheckRun")]'
unchecked=$(printf '%s\n' "$pulls" | jq -r --argjson age "$min_age_minutes" "$renovate"'
    | select(.runs == [] and (.updatedAt | fromdateiso8601) <= now - $age * 60)
    | .number')
failed=$(printf '%s\n' "$pulls" | jq -r "$renovate"'
    | select(all(.runs[]; .status == "COMPLETED")
        and any(.runs[]; .conclusion | IN("FAILURE", "CANCELLED", "TIMED_OUT", "STARTUP_FAILURE")))
    | .number')

rebase() {
    gh api --method POST "repos/$repo/issues/$1/labels" -f "labels[]=rebase" >/dev/null
    echo "Asked Renovate to rebase #$1, $2"
}

for number in $unchecked; do
    rebase "$number" "whose head commit has no CI checks."
done
for number in $failed; do
    range=$(printf '%s\n' "$pulls" | jq -r --argjson number "$number" \
        '.[] | select(.number == $number) | "\(.baseRefName)...\(.headRefOid)"')
    behind=$(gh api "repos/$repo/compare/$range" --jq '.behind_by | tonumber')
    if [ "$behind" -gt 0 ]; then
        rebase "$number" "whose CI failed and which is behind its base branch by $behind commit(s)."
    fi
done
