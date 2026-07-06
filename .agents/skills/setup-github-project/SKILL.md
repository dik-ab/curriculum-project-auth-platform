---
name: setup-github-project
description: scripts/setup_issues.sh を使って、受講者自身のリポジトリにラベル・マイルストーン・issueを複製する手順。テンプレートからリポジトリを作った直後に一度使う。
---

# setup-github-project

テンプレートから作った自分のリポジトリに、Lumina IDの全issue(M1〜M4の16件+advanced 2件)、ラベル5種、マイルストーン4件を複製します。

## 前提確認

1. `gh auth status` — 未認証なら `gh auth login` を実行してもらう
2. `jq --version` — 未インストールならインストールしてもらう(macOS: `brew install jq`)
3. カレントディレクトリが、テンプレートから作った**自分の**リポジトリのcloneであること
   (`git remote get-url origin` で確認。`dik-ab/curriculum-project-auth-platform` が表示される場合は本家なので実行しない)

## 実行

```bash
./scripts/setup_issues.sh
```

- 引数なしの場合はカレントリポジトリ(`gh repo view` で解決)に作成します
- 明示する場合: `./scripts/setup_issues.sh <owner>/<repo>`

## スクリプトの挙動

- `scripts/issues.json` を読み、ラベル → マイルストーン → issueの順に作成する
- **冪等**です。ラベルは `--force` で上書き、マイルストーン・issueは同名/同タイトルが存在すればスキップするため、途中で失敗しても再実行できます
- issueは各マイルストーンに紐付き、タイトルは `M1-01: ...` 形式です

## 実行後の確認

1. `gh issue list --limit 30` で18件のissueが見えること
2. `gh label list` に feature / chore / docs / test / advanced の5つがあること
3. リポジトリのMilestonesにM1〜M4があり、issueが振り分けられていること

確認できたら、`issue-workflow` スキルでM1-01から着手します。
