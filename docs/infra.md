# Lumina ID インフラ設計書

このドキュメントは、Cognito基盤の構成図、Terraformのモジュール構成、URL・命名の固定値、費用とリソース削除手順を定義します。

## 全体構成図

```mermaid
flowchart TB
    Browser(["ユーザーのブラウザ"])

    subgraph Local["ローカル開発環境"]
        RSPA["Reserve SPA<br>http://localhost:5173"]
        MSPA["Members SPA<br>http://localhost:5174"]
        RAPI["Reserve API<br>http://localhost:3000<br>(JWT検証middleware)"]
        MAPI["Members API<br>http://localhost:3001<br>(JWT検証middleware)"]
        RDB[("Reserve DB<br>PostgreSQL")]
        MDB[("Members DB<br>PostgreSQL")]
    end

    subgraph AWS["AWS ap-northeast-1(Terraform管理)"]
        subgraph Cognito["Lumina ID = Cognito User Pool"]
            HUI["Hosted UIドメイン<br>lumina-id-&lt;suffix&gt;"]
            UP["User Pool<br>(メール検証・パスワードポリシー)"]
            RC["App Client<br>lumina-reserve-client"]
            MC["App Client<br>lumina-members-client"]
        end
        MIG["User Migration Lambda"]
    end

    Browser --> RSPA
    Browser --> MSPA
    Browser -->|"ログイン(認可リクエスト)"| HUI
    HUI --> UP
    UP --- RC
    UP --- MC
    UP -->|"未知ユーザーのログイン時"| MIG
    MIG -->|"メール+パスワード照合のみ<br>(cognito_sub書き込みは初回JWT検証時)"| RDB
    RSPA -->|"Bearer access_token"| RAPI
    MSPA -->|"Bearer access_token"| MAPI
    RAPI -.->|"JWKSで署名検証"| UP
    MAPI -.->|"JWKSで署名検証"| UP
    RAPI --> RDB
    MAPI --> MDB
    MAPI -.->|"案A: proxy /api/reservations"| RAPI
    MAPI -.->|"案B: 読み取り専用参照"| RDB

    style Cognito fill:#fff3e0,stroke:#ef6c00
    style MIG fill:#fff3e0,stroke:#ef6c00
    style RDB fill:#e8f5e9,stroke:#2e7d32
    style MDB fill:#e8f5e9,stroke:#2e7d32
```

ポイントは次の3つです。

- SPA・API・DBは**すべてローカルで動かします**。AWS上に作るのはCognito(User Pool、App Client×2、Hosted UIドメイン)とUser Migration Lambdaだけです。だからほぼ無料で完結します。
- User Migration LambdaはReserve DBに到達する必要があります。ローカルDBのままでは届かないため、**M3の期間だけ照合先を工夫します**(後述)。
- `/api/reservations` の点線2本は案A/案Bの選択制です([docs/api.md](api.md))。

### User Migration LambdaからReserve DBへの到達方法

LambdaはAWS上で動くため、あなたのPCの中のPostgreSQLへは直接届きません。次のいずれかを選びます(issue M3-02のヒントにも記載)。

| 案 | 方法 | 向いている人 |
|---|---|---|
| 1 | Reserveの `POST /api/auth/login` を**一時的にインターネット公開**し(ngrok / Cloudflare Tunnel等)、Lambdaはそれを呼ぶ | 全員(推奨)。DB直結よりも疎結合で、照合ロジックの二重実装も避けられる |
| 2 | Reserve DBを一時的にRDS等へ置き、Lambdaから直接照合する | AWSデプロイ編でRDSを経験済みで、費用と削除を管理できる人(**RDSは課金対象**) |

案1の場合、トンネルURLはLambdaの環境変数(Terraformの `variable`)として渡します。移行検証(M3-04)が終わったらトンネルは閉じて構いません。

## 固定値(全ドキュメント・実装で共通)

| 項目 | 値 |
|---|---|
| リージョン | `ap-northeast-1`(東京) |
| User Pool名 | `lumina-id-dev` |
| Hosted UIドメインプレフィックス | `lumina-id-<suffix>`(suffixは全世界で一意にする。例: GitHubアカウント名) |
| App Client(Reserve) | `lumina-reserve-client` / callback `http://localhost:5173/callback` / logout `http://localhost:5173/` |
| App Client(Members) | `lumina-members-client` / callback `http://localhost:5174/callback` / logout `http://localhost:5174/` |
| 許可フロー | Authorization Code Grant + PKCEのみ(implicit・client credentialsは無効) |
| スコープ | `openid email profile`(Should-2実装時は `reserve/api` `members/api` を追加) |
| issuer | `https://cognito-idp.ap-northeast-1.amazonaws.com/<UserPoolId>` |

`redirect_uri` は**1文字でも違うと** `redirect_mismatch` エラーになります(末尾スラッシュ、http/https、ポート番号に注意)。ハマったら `.claude/skills/oidc-and-cognito/SKILL.md` の「よくあるハマりどころ」を参照してください。

## Terraform構成

リポジトリ(あなたの実装リポジトリ)に `terraform/` ディレクトリを作り、次の構成を推奨します。

```text
terraform/
├── environments/
│   └── dev/
│       ├── main.tf          # モジュール呼び出し
│       ├── variables.tf     # domain_suffix, reserve_auth_url など
│       ├── outputs.tf       # user_pool_id, client_id×2, hosted_ui_domain
│       └── terraform.tfvars # 自分の値(gitignore対象にしない範囲で)
└── modules/
    ├── cognito/
    │   ├── main.tf          # User Pool / App Client×2 / ドメイン
    │   ├── variables.tf
    │   └── outputs.tf
    └── migration-lambda/    # M3-02で追加
        ├── main.tf          # Lambda / IAMロール / User Poolトリガー設定
        ├── variables.tf
        └── outputs.tf
```

- 環境は `dev` のみです。「environments/」の階層を作るのは、実務で環境が増えたときの標準形を体験するためです。
- 主要なoutput(`user_pool_id`、各client_id、Hosted UIドメイン)は、SPA・APIの環境変数(`.env`)に転記して使います。
- User Migration Lambdaのトリガー設定(`lambda_config { user_migration = ... }`)はUser Pool側の属性である点に注意してください。モジュール間の依存はoutputs/variablesで渡します。

### stateの扱い

**ローカルstateで構いません**(`terraform.tfstate` がリポジトリ直下にできる標準の挙動)。S3バックエンドやstate lockingは本プロジェクトのスコープ外です。ただし次の2点は守ってください。

- `terraform.tfstate` を**gitにコミットしない**(.gitignoreに含めます。stateには機密が入りえます)
- stateファイルを消してしまうとTerraformがリソースを見失い、削除もTerraformからはできなくなります。その場合はコンソールから手動削除してください

## 費用

| リソース | 費用 |
|---|---|
| Cognito User Pool | **50,000 MAUまで無料**。学習用途で課金されることはまずない |
| Hosted UI(プレフィックスドメイン) | 無料 |
| User Migration Lambda | 月100万リクエスト無料枠内。実質無料 |
| (注意)SMS MFA | SNS経由のSMS送信は**課金対象**。発展課題のMFAは必ずTOTP(認証アプリ)を選ぶ |
| (注意)独自ドメイン | ACM+Route 53の費用と手間がかかるためスコープ外 |
| (注意)案2のRDS | **無料枠を超えやすい**。使う場合は検証後すぐ削除 |

Cognitoは消し忘れてもほぼ課金されませんが、「消し忘れても平気」という習慣がRDSやALBで事故を起こします。**学習が終わったら必ず削除**してください。

## リソース削除手順

学習終了時(または長期間中断する時)に実行します。

1. User Poolの削除保護を無効にしていることを確認する(本プロジェクトの設定では無効)。
2. `terraform/environments/dev` で削除を実行する。

   ```bash
   cd terraform/environments/dev
   terraform destroy
   ```

3. 出力されるリソース一覧に `aws_cognito_user_pool`、`aws_cognito_user_pool_client` ×2、`aws_cognito_user_pool_domain`、(M3以降)`aws_lambda_function` と IAMロールが含まれることを確認して `yes` を入力する。
4. マネジメントコンソールのCognito画面(東京リージョン)で、User Poolが消えていることを目視確認する。**リージョン間違いで「消えたつもり」になるのが典型事故です**。
5. Lambda・CloudWatch Logsのロググループ(`/aws/lambda/...`)が残っていれば削除する(ログ保存は微額だが無料ではない)。
6. 案2(RDS)を使った場合は、RDSインスタンスとスナップショットの削除を最優先で確認する。

> **注意**: User Poolを削除すると**移行済みユーザーはすべて消えます**。再開する場合は `terraform apply` からやり直しですが、Reserve側の `cognito_sub` には旧Poolのsubが残ってしまいます。再開時は `UPDATE users SET cognito_sub = NULL;` でリセットしてから再移行してください。
