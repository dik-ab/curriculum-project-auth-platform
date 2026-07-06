---
name: project-onboarding
description: Lumina IDプロジェクトの初回オンボーディング。リポジトリの前提とdocsの読む順を把握し、開発を始められる状態にする。プロジェクト開始時に一度使う。
---

# project-onboarding

Lumina ID(Cognito共通認証基盤)プロジェクトを始めるときに、最初に一度実行する手順です。

## このリポジトリの前提

- ここは**仕様リポジトリ**です。コードはありません。ユーザーは「Use this template」で作った自分のリポジトリで実装を進めます
- 実装スタック(言語・フレームワーク)はユーザーの自由です。まだ決まっていなければ、Reserveで使ったスタックを推奨してください
- 前提プロジェクト: [Lumina Reserve](https://github.com/dik-ab/curriculum-project-salon-reservation)。未完成でも進められます(docs/requirements.md の「Reserveが未完成の場合の代替手順」)
- AWSアカウントとTerraform / AWS CLI / gh / jqが必要です

## 手順

1. 次の順でdocsを読み、全体像を把握する
   1. `docs/requirements.md` — 要件・**用語集**・ユースケース3本。用語集は以後の共通言語になるため必ず読む
   2. `docs/screens.md` — 認証フロー(PKCE)のシーケンス図。**このプロジェクトの中心**
   3. `docs/api.md` — Members API・JWT検証仕様・Cognitoエンドポイント
   4. `docs/database.md` — DB設計とsub紐付けの原則
   5. `docs/infra.md` — 構成図・Terraform構成・固定値
   6. `docs/development-flow.md` — 進め方の規約
2. ユーザーに次を確認する
   - Reserveは完成しているか(→ M3の進め方と `/api/reservations` の案A/案Bの選択に影響)
   - 実装スタックは何にするか
   - AWSアカウントとCLI認証(`aws sts get-caller-identity`)は準備できているか
   - `gh auth status` が通るか
3. `setup-github-project` スキルの手順でissueを複製する
4. マイルストーンM1の最初のissue(M1-01: 座学)から `issue-workflow` スキルで着手する

## オンボーディング時に必ず伝える方針

- このプロジェクトの目的は「Cognitoを動かすこと」ではなく「**OIDCフローを理解した状態でCognitoを使えるようになること**」です
- 認証コードのコピペ実装は事故のもとです。実装のたびに「シーケンス図のどのステップか」「何を検証しているか」を言語化してもらいます
- 学習終了時は `terraform destroy` でリソースを削除します(docs/infra.md の削除手順)
