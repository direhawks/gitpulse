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
visibility=$(gh api "$repo" --jq .visibility)
case "$visibility" in
  public) required='["Swift og GitHub API","macOS og lokal opdatering"]' ;;
  private) required='["Swift og GitHub API"]' ;;
  *) exit 1 ;;
esac
gh api "$repo/actions/runs/$run/jobs" | jq -e --argjson required "$required" '
  [.jobs[] | select(.conclusion == "success") | .name] | sort == ($required | sort)' >/dev/null
number=$(git log -1 --format=%s | sed -nE 's/.* [(]#([0-9]+)[)]$/\1/p')
[[ "$number" =~ ^[0-9]+$ ]]
gh api "$repo/pulls/$number" | jq -e --arg head "$head" --arg commit "$GITHUB_SHA" --arg repo "$GITHUB_REPOSITORY" '
  .merged and .merge_commit_sha == $commit and .head.sha == $head and
  .head.repo.full_name == $repo and .base.ref == "main"' >/dev/null
echo "$run"
