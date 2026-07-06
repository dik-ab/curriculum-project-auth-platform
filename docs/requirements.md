# Lumina ID 要件定義書

このドキュメントは、共通認証基盤「Lumina ID」の要件定義書です。実装言語・フレームワークに依存しない形で「何を作るか」を固定します。実装中に迷ったら、必ずここへ戻って判断の基準にしてください。

## 背景とストーリー

株式会社Luminaは美容室「Lumière」の予約システム **Lumina Reserve** を運用しています。このたび会員向けポータル **Lumina Members**(予約履歴+ポイント確認)を追加することになりました。

現状、Reserveは自前のusersテーブルとパスワード認証(メール+bcrypt)を持っています。Membersにも同じ仕組みを複製すると、ユーザー情報が二重管理になり、ログインもアプリごとに必要になります。そこで次の方針を採ります。

- 認証(ユーザーの本人確認とトークン発行)を **Amazon Cognito User Pool** に集約し、これを「Lumina ID」と呼ぶ
- 各アプリ(Reserve / Members)は **OIDCのRP(Relying Party)** として振る舞い、Cognitoが発行するトークンだけを信頼する
- Reserveの既存ユーザーは **User Migration Lambda** により、初回Cognitoログイン時にパスワードを変えずに自動移行する
- 一度どちらかのアプリでログインすれば、もう一方は再ログインなしで使える(**SSO**)

## ペルソナ

| ペルソナ | 説明 | 主な行動 |
|---|---|---|
| 佐藤さん(既存顧客) | Reserveで予約したことがある会員。パスワードを覚え直したくない | 移行後も今までのメール+パスワードでログインし、Membersでポイントを見る |
| 田中さん(新規ユーザー) | Membersのポイント制度を見て新規登録する | Hosted UIからサインアップし、メール検証を経てMembersを使い始める |
| あなた(Luminaのエンジニア) | 入社1人目のエンジニア。認証基盤の設計・構築・移行を担う | Terraformで基盤を構築し、両アプリをOIDCに統合し、移行完了率を監視する |

## 用語集

OIDC(OpenID Connect)まわりの用語は混同しやすいため、このプロジェクトで使う定義をここで固定します。以後、全ドキュメント・issue・PRでこの用語を使います。

| 用語 | 定義 |
|---|---|
| IdP(Identity Provider) | 認証を提供する側。本プロジェクトでは **Cognito User Pool = Lumina ID** |
| RP(Relying Party) | IdPを信頼して認証を委ねるアプリ。本プロジェクトでは Reserve と Members の2つ |
| Authorization Code | 認可エンドポイントがブラウザ経由でRPへ渡す一時的なコード。トークンと直接引き換える |
| PKCE(Proof Key for Code Exchange) | SPAのようにclient secretを持てないクライアント向けの拡張。`code_verifier`(乱数)と `code_challenge`(そのSHA-256ハッシュ)の対で、Authorization Codeの横取りを防ぐ |
| Hosted UI | Cognitoが提供するログイン・サインアップ画面。自前でログインフォームを作らず、これを使う |
| id_token | 「誰がログインしたか」を表すJWT。**ユーザー情報の表示に使い、API認可には使わない** |
| access_token | 「APIへのアクセス権」を表すJWT。**APIの `Authorization: Bearer` に載せるのはこちら** |
| refresh_token | 新しいid_token / access_tokenを取得するための長寿命トークン。JWTではない |
| sub | User Pool内でユーザーを一意に識別するUUID。**アプリDBとCognitoを紐付けるキー**。メールアドレスは変更されうるため、紐付けに使わない |
| JWKS(JSON Web Key Set) | JWTの署名を検証するための公開鍵セット。CognitoがURLで公開する |
| iss(issuer) | トークンの発行者。検証時にUser PoolのURLと一致することを確認する |
| aud(audience) / client_id | トークンの宛先。id_tokenは `aud`、Cognitoのaccess_tokenは `client_id` クレームで確認する(重要なハマりどころ。[docs/api.md](api.md) 参照) |
| SSO(シングルサインオン) | IdP側のセッションが生きている間、別のRPへは認証画面をスキップしてログインできること |
| User Migration Lambda | Cognitoにないユーザーがログインを試みたときに呼ばれるトリガー。既存DBで認証できれば、そのユーザーをUser Poolへ自動作成する |
| RP-Initiated Logout | RP側からIdPのログアウトエンドポイントを呼び、IdPセッションごと破棄するログアウト方式 |

## 機能要件

### Must(必須)

#### 1. TerraformによるCognito基盤構築

- User Poolを1つ作成する。設定は以下を満たすこと。
  - サインアップ時のメール検証(確認コード)を必須にする
  - パスワードポリシー: 8文字以上、英大文字・英小文字・数字を含む(Reserveの既存ポリシーと互換にするため記号は必須にしない)
  - サインインはメールアドレスで行う(`username_attributes = ["email"]`)
  - 削除保護は学習用途のため無効でよい
- App Clientを**2つ**作成する(Reserve用 `lumina-reserve-client` / Members用 `lumina-members-client`)。
  - どちらもSPA用のためclient secretなし、Authorization Code Grant + PKCEのみ許可
  - callback URL / logout URLは [docs/infra.md](infra.md) の一覧どおりに設定する
- Cognitoドメイン(プレフィックスドメイン)を作成し、Hosted UIを有効にする。
- すべてTerraformで管理する。構成は [docs/infra.md](infra.md) を参照。

#### 2. OIDCログイン(Authorization Code + PKCE)

- フロントエンド(SPA)からHosted UIへリダイレクトし、Authorization Code + PKCEフローでログインする。
  - `code_verifier` の生成、`code_challenge`(S256)の計算、`state` の生成・検証を自前で実装する(フロー理解が目的のため、**このロジックを丸ごと隠蔽するSDKに任せない**。詳細は [docs/screens.md](screens.md) のシーケンス図)
- `/callback` でAuthorization Codeを受け取り、トークンエンドポイントでid_token / access_token / refresh_tokenに交換する。
- トークンの保存方針を決めて実装し、READMEに理由を書く(推奨: access_token / id_tokenはメモリ保持、refresh_tokenの扱いはトレードオフを理解した上で選択)。
- access_tokenの期限切れ時、refresh_tokenで再取得する。

#### 3. バックエンドJWT検証middleware

- Members APIに、`Authorization: Bearer <access_token>` を検証するmiddlewareを**自作**する(検証仕様は [docs/api.md](api.md) に固定)。
  - JWKSを取得して署名(RS256)を検証する。JWKSはキャッシュする
  - `iss` / `exp` / `token_use` / `client_id` を検証する
- 検証済みの `sub` をリクエストコンテキストに載せ、後続処理でアプリ内ユーザーと紐付ける。

#### 4. ユーザープロファイルAPI(自動プロビジョニング)

- `GET /api/me` は、検証済み `sub` でMembersの `users` テーブルを検索し、**存在しなければその場でレコードを作成**して返す(初回ログイン時の自動プロビジョニング)。
- ユーザー属性(メール・名前)の正はCognito側とし、アプリDBは `sub` で紐付くプロファイルとして扱う(設計原則は [docs/database.md](database.md))。

#### 5. Reserveユーザーの移行

- Reserveの `users` テーブルに `cognito_sub` カラムを追加するmigrationを作成する([docs/database.md](database.md) に仕様)。
- User Migration Lambdaを実装・デプロイする(Terraform管理)。
  - Cognitoに存在しないメールアドレスでのログイン時、ReserveのDBに対してメール+パスワードを照合し、成功したらUser Poolへユーザーを自動作成する(**ユーザーはパスワードを変えずに移行される**)
  - Lambdaが行うのは認証情報の照合と移行のみとする。Lambda実行時点ではCognito側にユーザーがまだ作成されておらず `sub` を知りえないため、Reserve側への `cognito_sub` の書き込みは**Reserve APIの初回JWT検証時**にトークンのemailで該当ユーザーを特定して行う(Must-4の自動プロビジョニングと同じ仕組み。issue M3-03)
- 移行完了率を確認するSQLをリポジトリに含める(例: `cognito_sub IS NOT NULL` の件数 / 全顧客数)。

#### 6. Lumina Members(ミニSPA)

- 画面は3つ+コールバック: トップ(ログイン誘導)、予約履歴、ポイント([docs/screens.md](screens.md))。
- 予約履歴はReserveのデータを表示する(取得方式は2案から選択。[docs/api.md](api.md))。
- ポイントはMembers DBの `points` / `point_transactions` から表示する(残高の初期付与はシード等で用意してよい)。
- **SSO要件**: Reserveでログイン済みのブラウザでMembersの「ログイン」を押すと、Hosted UIの認証画面が表示されずにcallbackまで到達すること。

#### 7. ログアウト(RP-Initiated Logout)

- Cognitoの `/logout` エンドポイントを使い、IdPセッションを破棄する。
- ログアウト後、ローカルのトークンを破棄し、指定のlogout URLへ戻る。
- 片方のアプリでIdPログアウトした後、もう一方のアプリで「ログイン」を押すと**再び認証画面が表示される**こと(SSOセッションが切れたことの確認)。

### Should(推奨)

| # | 要件 | 内容 |
|---|---|---|
| S-1 | Googleソーシャルログイン | User PoolにGoogleをexternal providerとして追加し、Hosted UIに「Sign in with Google」を出す。Google Cloud側のOAuthクライアント作成を含む |
| S-2 | スコープ設計 | Resource Serverとカスタムスコープ(`reserve/api`、`members/api`)を定義し、access_tokenのscopeをAPI側で検証する |

### Could(発展 — advancedラベル)

| # | 要件 | 内容 |
|---|---|---|
| C-1 | MFA(TOTP) | 認証アプリ(Google Authenticator等)によるソフトウェアトークンMFAをオプトインで有効化 |
| C-2 | カスタムクレーム | Pre Token Generation Lambdaで、id_tokenに `custom:member_rank` 等のクレームを追加 |
| C-3 | ユーザー無効化 | 管理者がCognito上でユーザーを無効化し、アプリ側で拒否されるまでのフローを確認 |

## 非機能要件

| 分類 | 要件 |
|---|---|
| セキュリティ | PKCEの `code_verifier` は暗号論的に安全な乱数で生成し、`state` を必ず検証する(CSRF対策) |
| セキュリティ | API認可には必ずaccess_tokenを使う。id_tokenをAPIに送らない |
| セキュリティ | JWT検証は署名・`iss`・`exp`・`token_use`・`client_id` のすべてを検証する。1つでも欠けたらテストで落とす |
| 性能 | JWKSはリクエストごとに取得せず、キャッシュする(方針は [docs/api.md](api.md)) |
| テスト | JWT検証middlewareには自動テストを書く(改ざんトークン、期限切れ、iss不一致、他クライアント向けトークンの4ケース以上) |
| IaC | Cognito関連リソースはすべてTerraform管理とし、コンソールでの手変更をしない(確認のための閲覧は可) |
| 運用 | 学習終了後に `terraform destroy` で全リソースを削除できること |

## ユースケース

### UC-1: 新規ユーザーがMembersに登録する

1. 田中さんがMembersのトップで「ログイン / 新規登録」を押す
2. MembersはPKCEパラメータを生成し、Hosted UIの認可エンドポイントへリダイレクトする
3. 田中さんはHosted UIで「Sign up」を選び、メールアドレスとパスワードを入力する
4. Cognitoが確認コードをメール送信し、田中さんがコードを入力して検証を完了する
5. Hosted UIがAuthorization Codeを付けてMembersの `/callback` へリダイレクトする
6. Membersはコードをトークンに交換し、access_tokenで `GET /api/me` を呼ぶ
7. Members APIは `sub` に対応するユーザーがいないため、`users` レコードを自動作成して返す(`migrated_from_reserve = false`)
8. 田中さんはポイント画面(残高0)と空の予約履歴を見る

### UC-2: Reserve既存ユーザーが初回Cognitoログインで移行される

前提: 佐藤さんはReserveの旧認証で登録済み。Cognito User Poolには存在しない。

1. 佐藤さんがHosted UIのログイン画面で、**Reserveで使っていたメールアドレスとパスワード**を入力する
2. CognitoはUser Poolにユーザーが見つからないため、**User Migration Lambda**(`UserMigration_Authentication`)を呼び出す
3. LambdaはReserveのDB(またはReserveの認証API)でメール+パスワードを照合する
4. 照合成功。LambdaはCognitoへユーザー属性(email、email_verified=true、name)を返し、CognitoがUser Poolにユーザーを作成する。**パスワードはユーザーが入力したものがそのまま設定される**
5. この時点ではReserveの `users.cognito_sub` はまだNULLのまま(Lambdaは認証情報の照合と移行のみを行う)。移行後、佐藤さんが初めてReserve APIのJWT検証を通過したときに、トークンのemailで該当ユーザーが特定され `cognito_sub` が書き込まれる(M3-03の自動プロビジョニングと同じ仕組み)
6. ログインは通常どおり成功し、佐藤さんは移行に気づかない(これが理想の移行体験)
7. Members側では初回 `GET /api/me` 時に `migrated_from_reserve = true` でプロビジョニングされる

補足: 照合に失敗した場合、Lambdaはエラーを返し、Hosted UIには通常の「Incorrect username or password」が表示されます。

### UC-3: ReserveログインからMembersへSSO

前提: 佐藤さんはブラウザでReserveにログイン済み(= CognitoのIdPセッションCookieが同一ブラウザに存在する)。

1. 佐藤さんがMembersのトップで「ログイン」を押す
2. MembersはHosted UIの認可エンドポイントへリダイレクトする(client_idはMembers用)
3. CognitoはIdPセッションCookieが有効なため、**認証画面を表示せず**、即座にAuthorization Codeを発行してMembersの `/callback` へリダイレクトする
4. Membersはトークン交換を行い、ログイン完了。佐藤さんはパスワードを一度も入力していない
5. 佐藤さんがMembersで「すべてのアプリからログアウト」を押すと、RP-Initiated LogoutによりIdPセッションが破棄され、以後はReserve側でも再ログインが必要になる

## Reserveが未完成の場合の代替手順

Lumina Reserve(Project 01)が完成していなくても、本プロジェクトは進められます。M3(移行)で必要なのは「メール+bcryptパスワードのusersテーブルを持つ既存アプリ」だけです。次の**最小認証アプリ**を用意すれば代替できます。

1. 好きなフレームワークで、以下だけを持つミニAPIを作る(SNSカリキュラムM1相当。半日程度)。
   - `users` テーブル: `id`, `email` UNIQUE, `password_hash`(bcrypt), `name`, `created_at`
   - `POST /auth/login`: メール+パスワードを照合し、成功なら `200` とユーザー情報、失敗なら `401` を返す
2. シードで既存ユーザーを3件以上投入する(移行テスト用)。
3. 以後のドキュメント・issueで「Reserve」「Reserve DB」と書かれている箇所を、このミニAPI・そのDBに読み替える。
4. M3-03(Reserveのログイン画面をHosted UIに切替)は、ミニAPIにログイン画面がなければ「Hosted UIでログインできることの確認」のみでよい。

User Migration Lambdaから見ると、照合先が本物のReserveか最小認証アプリかは区別がつきません。学習効果はほぼ同じです。

## スコープ外

次の項目は本プロジェクトでは扱いません。issueにも含まれていません。

- **SAML連携**(エンタープライズ向けフェデレーション)
- **同一メールアドレスの別IdPアカウント(Google等)との自動リンク**(S-1のGoogleログインを実装した場合も、既存のメール+パスワードユーザーとは別ユーザーとして扱ってよい)
- **複数リージョン構成・DR**(User Poolは東京リージョン1つのみ)
- **Hosted UIの独自ドメイン**(ACM証明書+Route 53が必要になり課金・手間が増えるため、プレフィックスドメインのみ)
- Hosted UIの高度なカスタマイズ(CSS微調整はCouldにも含めない。ロゴ設定程度は自由)
- Reserve自体の機能追加(本プロジェクトでReserveに入れる変更は「cognito_sub追加」と「ログインのHosted UI切替」のみ)
- ポイントの付与・消費ロジック(Membersは**参照のみ**。付与はシードや手動SQLで行う)
- Cognito Identity Pool(AWSリソースへの一時クレデンシャル発行)。本プロジェクトはUser Poolのみ
- ネイティブアプリ対応、デバイス記憶、リスクベース認証
