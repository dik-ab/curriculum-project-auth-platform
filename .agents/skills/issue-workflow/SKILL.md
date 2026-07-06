---
name: issue-workflow
description: issue着手からPR作成までの標準手順。issue読解、該当仕様の特定、実装計画のコメント、実装、テスト、PR作成の型。issueに着手するたびに使う。
---

# issue-workflow

1つのissueを完了させるまでの型です。Lumina IDの全issue(座学issue含む)で共通です。

## 手順

### 1. issueを読解する

- `gh issue view <番号>` で本文を読む(概要 / 仕様参照 / タスク / 受入条件 / ヒント)
- 受入条件を「どうやって確認するか」まで具体化する。曖昧な点があればユーザーと確認する

### 2. 該当仕様を特定する

- issueの「仕様参照」に挙がっているdocsのセクションを**必ず読む**
- 使う用語・URL・テーブル名・エラーcodeを仕様から抜き出す(自分の記憶で書かない)
- OIDC/Cognito関連のissueでは `oidc-and-cognito` スキルの該当セクションも確認する

### 3. 実装計画をissueコメントに書く

- 着手前に `gh issue comment <番号>` で計画を書く。内容は次の3点
  - 参照した仕様セクション(ファイル名+見出し)
  - 実装方針(作る/変えるファイル、選択肢がある場合はどちらを選んだかと理由)
  - テスト方針(何をどう検証するか)
- 計画に対してユーザーの合意を得てから実装に入る

### 4. 実装する

- ブランチを切る: `git switch -c feature/<issue番号>-<slug>`
- 仕様の固定値(docs/infra.md)から外れないこと。認証系の実装では、コードがシーケンス図(docs/screens.md)のどのステップに当たるかを説明しながら進める

### 5. テストする

- 受入条件を1つずつ実際に確認する。JWT検証・プロビジョニング等は自動テスト必須(docs/requirements.md 非機能要件)
- Terraform系issueは `terraform plan` の差分が意図どおりかを確認してから `apply` する

### 6. PRを作成する

- `spec-compliance` スキルでチェックリストを通す
- `.github/PULL_REQUEST_TEMPLATE.md` の全項目を埋め、`Closes #<番号>` を本文に入れる
- `gh pr create` で作成し、ユーザーにセルフレビュー(diff全行読み)を促す

## 座学issue(M1-01)の場合

手順は同じですが、成果物はコードではなく `docs/notes/oidc-flow.md` です。**本文を代筆しないでください**。できるのは、ユーザーの文章の誤り指摘・質問への回答・受入条件との突合だけです。
