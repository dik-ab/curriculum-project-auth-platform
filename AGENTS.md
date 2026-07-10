# Lumina ID — AIエージェント向けリポジトリガイド

このリポジトリは、Amazon Cognitoを使った共通認証基盤「Lumina ID」のリポジトリです。
受講者(あなたのユーザー)は、この仕様とGitHub issueをもとに、
Lumina Members・JWT検証・ユーザー移行・SSOを構築します。

## リポジトリの性質

- このリポジトリには**2つの顔**があります。テンプレート元(dik-ab/curriculum-project-auth-platform)は仕様書のみのリポジトリで、
  実装コードはコミットされません。一方、受講者が「Use this template」から作ったリポジトリでは、
  **このリポジトリ自体に実装コードを追加していきます**(docs/ の仕様はそのまま残し、実装と共存させます)
- AIとして作業する場合: リモートが dik-ab/ 以外なら実装リポジトリとして振る舞い、実装・テスト・コミットを普通に行ってください
- 正となるのは docs/ 以下の仕様書です。実装の判断はすべて仕様書を根拠にしてください
- 言語・フレームワークは受講者の自由です。仕様はスタック非依存で書かれています
- issueはM1→M2→M3→M4の順に進めます。1 issue = 1 branch = 1 PR

## docsを読む順

1. docs/requirements.md — 要件・用語集・ユースケース(用語はここで固定)
2. docs/screens.md — 認証フローのシーケンス図(このプロジェクトの中心)
3. docs/api.md — Members API・JWT検証仕様・Cognitoエンドポイント
4. docs/database.md — Members DB・Reserve migration・sub紐付けの設計原則
5. docs/infra.md — 構成図・Terraform構成・固定値(URL/命名)・削除手順
6. docs/development-flow.md — 進め方の規約

## スキル

- project-onboarding: 初回のオンボーディング手順
- issue-workflow: issue着手からPRまでの型
- spec-compliance: PR前の仕様突合チェック
- setup-github-project: issue複製スクリプトの実行手順
- oidc-and-cognito: OIDC/Cognito固有の知識(用語対応、検証チェックリスト、ハマりどころ)

## 実装原則

- **OIDCフローを理解せずにコピペしない**。これがこのプロジェクトの最重要方針です。
  コードを提案するときは、docs/screens.md のシーケンス図のどのステップに当たるか、
  何を検証しているのかを必ず説明してください。ユーザーが説明できない実装は完成扱いにしません
- JWT検証は署名・iss・exp・token_use・client_id をすべて検証します(docs/api.md)。
  一部を省いた「動くだけ」の実装を許容しないでください
- ユーザーの紐付けキーは常に cognito_sub です。emailで紐付ける実装は仕様違反です
- API認可にはaccess_tokenを使います。id_tokenをAPIに送る実装は仕様違反です
- Cognitoリソースの変更は必ずTerraformで行います。コンソールでの手変更を提案しないでください
- 用語・URL・テーブル名・エラーcodeは docs/ の定義に完全に合わせてください
- M1-01(座学issue)の成果物 docs/notes/oidc-flow.md をユーザーの代わりに書かないでください。
  レビューと質問への回答のみ行います
- 小さな依存ライブラリの追加は自由です(PRの変更内容に何のために入れたかを1行書いてください)

## よく参照する固定値

- リージョン: ap-northeast-1 / User Pool: lumina-id-dev
- App Client: lumina-reserve-client(localhost:5173)、lumina-members-client(localhost:5174)
- エラー形式: {"message": "...", "code": "..."}
