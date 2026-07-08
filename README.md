# Lumina ID — 共通認証基盤(Amazon Cognito)仕様リポジトリ

架空のビューティーテック企業「株式会社Lumina(ルミナ)」の実務プロジェクト応用編 Project 02 です。
このリポジトリは**仕様書とissueだけが入ったテンプレートリポジトリ**です。コードは含まれません。あなたはこの仕様をもとに、Amazon Cognitoを使った共通認証基盤「Lumina ID」を自分の手で構築します。

- 実務プロジェクト応用編 Project 01: [Lumina Reserve(美容室予約管理)](https://github.com/dik-ab/curriculum-project-salon-reservation)
- カリキュラム本体: [dik-ab/school-curriculum-platform](https://github.com/dik-ab/school-curriculum-platform)

## ストーリー

あなたが開発した美容室予約システム「Lumina Reserve」が軌道に乗り、会社は会員向けポータル「**Lumina Members**」(予約履歴+ポイント確認)を追加することにしました。

ここで問題が起きます。ReserveとMembersがそれぞれ独自にユーザーテーブルとログイン画面を持つと、次のような破綻が待っています。

- ユーザーはアプリごとに登録・ログインが必要になる
- パスワード変更や退会処理をアプリの数だけ実装・運用することになる
- 「どのメールアドレスが同一人物か」を誰も保証できなくなる

そこで、認証を1か所に集約した共通認証基盤「**Lumina ID**」をAmazon Cognitoで構築します。Reserveの既存ユーザーはパスワードを変えずにCognitoへ移行し、ReserveとMembersはSSO(シングルサインオン)で繋がります。一度Reserveでログインすれば、Membersは再ログインなしで使える状態がゴールです。

## このプロジェクトで学ぶこと

| テーマ | 内容 |
|---|---|
| OAuth 2.0 / OIDC | Authorization Code + PKCE フローをコードレベルで理解する |
| Amazon Cognito | User Pool / App Client / Hosted UI / トリガーLambda |
| JWT検証 | JWKS取得、署名・iss・exp・token_use・client_id検証をmiddlewareとして自作する |
| ユーザー移行 | User Migration Lambdaで既存DB認証からIdPへ移行する(実務頻出) |
| IaC | TerraformでUser Pool・App Client・ドメインをコード管理する |

## 前提

- **Lumina Reserveの完成が理想**ですが、必須ではありません。未完成の場合は「Reserve相当の最小認証アプリ」で代替できます。手順は [docs/requirements.md の「Reserveが未完成の場合の代替手順」](docs/requirements.md#reserveが未完成の場合の代替手順) に明記しています。
- **AWSアカウント**が必要です(カリキュラムの [AWSデプロイ編](https://github.com/dik-ab/school-curriculum-platform) で作成済みのものを使えます)。
- Terraform CLI、AWS CLI、`gh` CLI、`jq` をローカルにインストールしてください。`gh` と `jq` が未導入の場合、macOSは `brew install gh jq`、Windowsは `winget install GitHub.cli jqlang.jq`(またはWSLで `sudo apt install gh jq`)で入ります。初回は `gh auth login`(GitHub.com / HTTPS / ブラウザ認証でOK)を済ませてください。

### 費用について

このプロジェクトは**ほぼ無料枠内で完結**します。

| リソース | 費用 |
|---|---|
| Cognito User Pool | 50,000 MAUまで無料 |
| Lambda(User Migrationトリガー) | 月100万リクエストまで無料。学習用途では実質無料 |
| Hosted UIドメイン(Cognitoプレフィックスドメイン) | 無料 |

ただし、**発展課題でMFA(SMS)や独自ドメインに手を出すと課金対象**になります。また、AWSは「作ったものを忘れる」ことが一番の事故のもとです。学習を終えたら [docs/infra.md の「リソース削除手順」](docs/infra.md#リソース削除手順) に従って `terraform destroy` を必ず実行してください。予算アラート(AWS Budgets)の設定も推奨します。

## 使い方

1. **テンプレートから自分のリポジトリを作る**
   このリポジトリ右上の「**Use this template**」→「Create a new repository」で、自分のアカウントにリポジトリを作ります(リポジトリ名は自由です。例: `lumina-id`)。Publicにするとポートフォリオとして見せられます。
2. **cloneする**

   ```bash
   git clone https://github.com/<your-account>/<your-repo>.git
   cd <your-repo>
   gh auth login          # 未認証の場合
   ```

3. **Claude Codeを起動してオンボーディングする**
   リポジトリ直下で `claude` を起動し、`project-onboarding` スキルを使います。プロジェクトの前提とdocsの読み順をここで押さえます。
4. **issueを複製する**
   `setup-github-project` スキルの手順に従うか、`scripts/setup_issues.sh` を直接実行すると、ラベル・マイルストーン・全issueが自分のリポジトリに複製されます。

   ```bash
   ./scripts/setup_issues.sh <your-account>/<your-repo>
   ```

5. **docsを読み、M1から順に進める**
   [docs/development-flow.md](docs/development-flow.md) の進め方に従い、1 issue = 1 branch = 1 PR で進めます。最初のissueは座学(M1-01: OIDCフローの読解)です。

AIエージェント(Claude Code / Codex)と一緒に進める前提で、`CLAUDE.md` / `AGENTS.md` と `.claude/skills/` を整備しています。

## ドキュメント一覧

| ドキュメント | 内容 |
|---|---|
| [docs/requirements.md](docs/requirements.md) | 要件定義書(用語集、機能要件、ユースケース、スコープ外) |
| [docs/database.md](docs/database.md) | DB設計書(Members側ER図、Reserve側migration仕様) |
| [docs/api.md](docs/api.md) | API設計書(Members API、JWT検証仕様、Cognitoエンドポイント一覧) |
| [docs/screens.md](docs/screens.md) | 画面定義書(Members SPA、**認証フローのシーケンス図**) |
| [docs/infra.md](docs/infra.md) | インフラ設計書(構成図、Terraform構成、削除手順) |
| [docs/development-flow.md](docs/development-flow.md) | 開発の進め方(issue駆動、ブランチ、PR、DoD、AI活用) |

## 目安期間

**4〜5週間**(週10時間想定)。マイルストーンはM1(OIDC理解+IaC)→ M2(認証統合)→ M3(Reserve移行)→ M4(SSOとMembers)の順に進めます。

## 関連リンク

- [Lumina Reserve 仕様リポジトリ](https://github.com/dik-ab/curriculum-project-salon-reservation) — 本プロジェクトの移行元アプリ
- [カリキュラム本体(school-curriculum-platform)](https://github.com/dik-ab/school-curriculum-platform) — 実務プロジェクト応用編の全体像はカリキュラムサイトの応用編セクションを参照
- 次のプロジェクト: Lumina Notify(メッセージ配信基盤) `curriculum-project-notification-platform`

## ライセンス

MIT License — [LICENSE](LICENSE)
