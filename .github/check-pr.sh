#!/bin/bash
# Print the successful run for this exact release head, or stop.
set -euo pipefail
head=$1
version=$2
repo="repos/$GITHUB_REPOSITORY"
run=$(gh api "$repo/actions/workflows/pr.yml/runs?event=pull_request&head_sha=$head&per_page=1" |
  jq -er --arg head "$head" --arg branch "build/gitpulse-$version" --arg repo "$GITHUB_REPOSITORY" '
    .workflow_runs[0] | select(.head_sha == $head and .head_branch == $branch and
    .head_repository.full_name == $repo and .conclusion == "success") | .id')
gh api "$repo/actions/runs/$run/jobs" | jq -e '
  [.jobs[] | select(.conclusion == "success") | .name] | sort ==
  (["Regression og GitHub API","macOS og ZIP-opdatering","Testsignering"] | sort)' >/dev/null
echo "$run"
