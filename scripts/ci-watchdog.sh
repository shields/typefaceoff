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

# CI runs only on pushes and Renovate rebases only on conflict, so a Renovate pull request whose
# head commit got no CI run, as when Actions creates no runs, waits forever. Renovate rebases a
# pull request that carries its rebase label, and the push runs CI. A push updates the pull
# request, so its update time bounds the head commit's age. Adding a label through the issues API
# creates the label if the repository lacks it.

repo=${GITHUB_REPOSITORY:?repository required}
min_age_minutes=${MIN_AGE_MINUTES:-180}

pulls=$(gh pr list --repo "$repo" --state open --limit 1000 \
    --json number,headRefName,isCrossRepository,autoMergeRequest,labels,updatedAt,statusCheckRollup)
numbers=$(printf '%s\n' "$pulls" | jq -r --argjson age "$min_age_minutes" '.[]
    | select((.headRefName | startswith("renovate/")) and .isCrossRepository == false
        and .autoMergeRequest != null
        and (.labels | map(.name) | index("rebase") | not)
        and (.updatedAt | fromdateiso8601) <= now - $age * 60
        and all((.statusCheckRollup // [])[]; .__typename != "CheckRun"))
    | .number')
for number in $numbers; do
    gh api --method POST "repos/$repo/issues/$number/labels" -f "labels[]=rebase" >/dev/null
    echo "Asked Renovate to rebase #$number, whose head commit has no CI checks."
done
