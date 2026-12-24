#!/usr/bin/env bash
# 发布 issue 评论：先做文本卫生检查，再发表，最后回读核对正文。
# 用法：bash tools/post-issue-comment.sh <issue-number> <comment-file>

set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ "$#" -lt 2 ]; then
  echo "usage: post-issue-comment.sh <issue-number> <comment-file>" >&2
  exit 2
fi

issue="$1"
file="$2"

if [ ! -f "$file" ]; then
  echo "post-issue-comment: not a file: $file" >&2
  exit 2
fi

if ! bash "$ROOT/tools/check-text.sh" "$file" >&2; then
  echo "post-issue-comment: refusing to post; fix garbled text first" >&2
  exit 1
fi

url="$(gh issue comment "$issue" --body-file "$file")" || exit 1
echo "$url"

# Compare body text with trailing newlines normalized (jq/gh adds one).
remote_body="$(gh api "repos/{owner}/{repo}/issues/$issue/comments" --jq '.[-1].body')" || exit 1
local_body="$(cat "$file")"
if [ "$remote_body" != "$local_body" ]; then
  echo "post-issue-comment: posted body differs from $file (please inspect)" >&2
  exit 1
fi
echo "post-issue-comment: verified body matches $file"
