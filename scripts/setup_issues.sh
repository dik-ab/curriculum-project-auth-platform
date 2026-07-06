#!/usr/bin/env bash
#
# setup_issues.sh — ラベル・マイルストーン・issueを自分のリポジトリに複製する
#
# 使い方:
#   ./scripts/setup_issues.sh                # カレントリポジトリに作成
#   ./scripts/setup_issues.sh owner/repo     # リポジトリを明示して作成
#
# 前提: gh(認証済み)と jq がインストールされていること。
# 冪等: ラベルは上書き、マイルストーン・issueは同名が存在すればスキップします。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ISSUES_JSON="${SCRIPT_DIR}/issues.json"

# ---- 前提チェック ----------------------------------------------------------
command -v gh >/dev/null 2>&1 || { echo "ERROR: gh が見つかりません。https://cli.github.com/ からインストールしてください" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq が見つかりません。(macOS: brew install jq)" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "ERROR: gh が未認証です。gh auth login を実行してください" >&2; exit 1; }
[ -f "${ISSUES_JSON}" ] || { echo "ERROR: ${ISSUES_JSON} が見つかりません" >&2; exit 1; }

# ---- 対象リポジトリの決定 --------------------------------------------------
REPO="${1:-}"
if [ -z "${REPO}" ]; then
  REPO="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
fi

if [ "${REPO}" = "dik-ab/curriculum-project-auth-platform" ]; then
  echo "ERROR: テンプレート本体(${REPO})には実行できません。Use this template で作った自分のリポジトリを指定してください" >&2
  exit 1
fi

echo "対象リポジトリ: ${REPO}"

# ---- ラベル(--force で冪等に上書き)--------------------------------------
echo "--- ラベルを作成しています ---"
jq -c '.labels[]' "${ISSUES_JSON}" | while read -r label; do
  name=$(echo "${label}" | jq -r '.name')
  color=$(echo "${label}" | jq -r '.color')
  desc=$(echo "${label}" | jq -r '.description')
  gh label create "${name}" --repo "${REPO}" --color "${color}" --description "${desc}" --force
  echo "label: ${name}"
done

# ---- マイルストーン(存在チェックして作成)--------------------------------
echo "--- マイルストーンを作成しています ---"
existing_milestones=$(gh api "repos/${REPO}/milestones?state=all&per_page=100" --paginate | jq -r '.[].title')
jq -c '.milestones[]' "${ISSUES_JSON}" | while read -r ms; do
  title=$(echo "${ms}" | jq -r '.title')
  desc=$(echo "${ms}" | jq -r '.description')
  if echo "${existing_milestones}" | grep -Fxq "${title}"; then
    echo "milestone: ${title}(存在するためスキップ)"
  else
    gh api -X POST "repos/${REPO}/milestones" -f title="${title}" -f description="${desc}" >/dev/null
    echo "milestone: ${title}(作成)"
  fi
done

# ---- issue(タイトル一致で存在チェックして作成)----------------------------
echo "--- issueを作成しています ---"
existing_issues=$(gh issue list --repo "${REPO}" --state all --limit 200 --json title -q '.[].title')
issue_count=$(jq '.issues | length' "${ISSUES_JSON}")
for i in $(seq 0 $((issue_count - 1))); do
  title=$(jq -r ".issues[${i}].title" "${ISSUES_JSON}")
  if echo "${existing_issues}" | grep -Fxq "${title}"; then
    echo "issue: ${title}(存在するためスキップ)"
    continue
  fi
  body=$(jq -r ".issues[${i}].body" "${ISSUES_JSON}")
  milestone=$(jq -r ".issues[${i}].milestone // empty" "${ISSUES_JSON}")
  labels=$(jq -r ".issues[${i}].labels | join(\",\")" "${ISSUES_JSON}")

  args=(--repo "${REPO}" --title "${title}" --body "${body}")
  [ -n "${labels}" ] && args+=(--label "${labels}")
  [ -n "${milestone}" ] && args+=(--milestone "${milestone}")

  gh issue create "${args[@]}" >/dev/null
  echo "issue: ${title}(作成)"
done

echo ""
echo "完了しました。以下で確認してください:"
echo "  gh issue list --repo ${REPO} --limit 30"
echo "  gh label list --repo ${REPO}"
