# 開発の進め方

このドキュメントは、Lumina IDプロジェクトの進め方の規約です。[Lumina Reserve(salon-reservation)](https://github.com/dik-ab/curriculum-project-salon-reservation) と同じ規約を採用しています。すでにReserveを完走した人は、差分である「[座学issueの進め方](#座学issueの進め方m1-01)」だけ読めば十分です。

## 全体の流れ

1. `scripts/setup_issues.sh` で自分のリポジトリにラベル・マイルストーン・issueを複製する(`setup-github-project` スキル参照)
2. **マイルストーン順(M1 → M2 → M3 → M4)に、issue番号順で進める**。認証基盤は積み上げ型なので、飛ばすと必ず詰まります
3. 1つのissueを「着手 → 実装 → テスト → PR → セルフレビュー → マージ」まで終えてから次へ進む

| マイルストーン | テーマ | 目安 |
|---|---|---|
| M1 | OIDCを理解する + IaC(座学、Terraform、Hosted UI疎通) | 1週 |
| M2 | 認証統合(PKCE実装、JWT検証、プロビジョニング、refresh) | 1〜1.5週 |
| M3 | Reserve移行(cognito_sub、Migration Lambda、切替、検証) | 1〜1.5週 |
| M4 | SSOとMembers(SPA、SSO確認、ログアウト、Google) | 1週 |

## issue駆動の基本ルール

- **1 issue = 1 branch = 1 PR**。複数issueをまとめたPRは作らない
- ブランチ名: `feature/<issue番号>-<slug>`(例: `feature/12-jwt-middleware`)。ラベルがchore/docsのissueでも接頭辞は `feature/` で統一して構いません
- コミットは意味の単位で分け、メッセージは英語・命令形(例: `add jwks cache to auth middleware`)
- PRは `.github/PULL_REQUEST_TEMPLATE.md` に従って書き、本文に `Closes #<issue番号>` を入れる
- PR作成前に `spec-compliance` スキルで仕様との突合チェックを行う

## Definition of Done(全issue共通)

issueを「完了」にしてよいのは、次をすべて満たしたときです。

- [ ] issueのタスクと受入条件がすべてチェックできる
- [ ] 実装にテストがある(テスト対象がある場合。特にJWT検証・プロビジョニングはテスト必須)
- [ ] `spec-compliance` スキルのチェックリストを通した
- [ ] セルフレビューをした(diffを自分で全行読み、説明できないコードがない)
- [ ] PRテンプレートの全項目を埋めた

## 座学issueの進め方(M1-01)

本プロジェクトには、Reserveにはなかった**座学issue**(M1-01: OIDCフローの読解)があります。コードを書かないissueですが、扱いは通常issueと同じです。

- 成果物は **`docs/notes/oidc-flow.md`**(あなたの実装リポジトリ内)。[docs/screens.md](screens.md) のシーケンス図を**自分の言葉で**説明し直したmarkdownを書きます
- 内容の要件はissue本文の受入条件に従います(各ステップの説明、3つの検証ポイント、id_tokenとaccess_tokenの違い、など)
- 通常どおりブランチを切り、`docs` ラベルのPRとして提出し、セルフレビューしてマージします
- **AIに下書きを書かせて貼るのは禁止**です。AIには「読んで質問に答えてもらう」「自分の説明の誤りを指摘してもらう」使い方をしてください。このノートは、M2以降で自分が書いたコードを説明する語彙になります

以後も理解の整理が必要な場面(トークン保存方針の検討、案A/案Bの比較など)では、`docs/notes/` に自分のメモを追加していくことを推奨します。

## AI駆動開発の型

Claude Code / Codexを使う場合の標準手順です。

1. **初回**: `project-onboarding` スキルでAIにリポジトリを把握させる
2. **issue着手時**: `issue-workflow` スキルに従い、AIと一緒に「該当仕様の特定 → 実装計画」をissueコメントに書いてから実装する
3. **実装中**: OIDC・Cognito固有の疑問(用語、検証項目、ハマりどころ)は `oidc-and-cognito` スキルを参照させる
4. **PR前**: `spec-compliance` スキルでチェックリストを出力させ、PRに貼る

AIとの向き合い方の原則は1つです。**フローを理解せずに生成コードを貼らない**。特に認証は「動いたけど何も検証していない」コードが簡単にできてしまう領域です。「このコードは図のどのステップで、何を検証しているのか」を必ず自分で答えられる状態を保ってください(CLAUDE.md参照)。

## 詰まったとき

- まずdocsの該当セクションと `.claude/skills/oidc-and-cognito/SKILL.md` の「よくあるハマりどころ」を確認する
- エラーメッセージ(`redirect_mismatch` 等)で検索する前に、[docs/infra.md](infra.md) の固定値と自分の設定を突き合わせる
- 30分悩んだらAIに「現状・期待・試したこと」を渡して相談する。それでも解けない場合はissueに経緯をコメントとして残しておく(質問力も成果物です)
