# Lumina ID DB設計書

このドキュメントは、Lumina Members側のDB設計と、Lumina Reserve側に加えるスキーマ変更(migration)の仕様を定義します。

## 設計原則: 「ユーザー属性の正はCognito、アプリDBはsubで紐付くプロファイル」

共通認証基盤を導入すると、「ユーザー情報をどこに持つか」という設計判断が必要になります。本プロジェクトの原則は次のとおりです。

- **認証情報とユーザー属性(メールアドレス、名前、パスワード)の正(source of truth)はCognito User Pool** です。パスワードはアプリDBには一切保存しません。メール変更やパスワード変更はCognito側の機能で行います。
- **アプリDBの `users` テーブルは、`cognito_sub` で紐付くプロファイル(アプリ固有データの置き場)** です。Membersならポイント、Reserveなら予約が、それぞれのusersにぶら下がります。
- 紐付けキーには**必ず `sub` を使い、メールアドレスを使いません**。メールアドレスは変更されうる可変値であり、subはUser Poolが保証する不変のUUIDだからです。
- アプリDBにも `email` / `name` を持ちますが、これは**表示用のキャッシュ**です。ログイン時のトークンのクレームで上書き更新して構いません。JOINや同一性判定に使ってはいけません。

この原則により、「Membersにユーザー登録画面が存在しない」ことに注意してください。Membersのユーザーレコードは、初回 `GET /api/me` 時に自動プロビジョニングで作られます([docs/api.md](api.md))。

## Members側 ER図

```mermaid
erDiagram
    users ||--|| points : "has balance"
    users ||--o{ point_transactions : "earns/spends"

    users {
        int id PK
        string cognito_sub UK "Cognitoのsub(UUID)"
        string email "表示用キャッシュ"
        string name "表示用キャッシュ"
        boolean migrated_from_reserve "Reserveからの移行ユーザーか"
        datetime created_at
    }

    points {
        int id PK
        int user_id FK, UK
        int balance "現在残高"
        datetime updated_at
    }

    point_transactions {
        int id PK
        int user_id FK
        int amount "正=付与、負=消費"
        string reason "付与・消費の理由"
        datetime created_at
    }
```

## Members側 テーブル定義

### users

| カラム | 型 | NULL | デフォルト | 説明 |
|---|---|---|---|---|
| id | integer / bigint | NO | 自動採番 | 主キー |
| cognito_sub | varchar(36) | NO | — | Cognito User Poolの `sub`。**UNIQUE制約必須** |
| email | varchar(255) | NO | — | 表示用キャッシュ。トークンの `email` クレームで更新してよい。UNIQUE制約は付けない(正はCognito) |
| name | varchar(100) | YES | NULL | 表示用キャッシュ |
| migrated_from_reserve | boolean | NO | false | User Migration経由で移行されたユーザーなら true |
| created_at | timestamp | NO | 現在時刻 | プロビジョニング日時 |

- インデックス: `UNIQUE (cognito_sub)`。認証済みリクエストは毎回subで引くため、これが主要な検索経路です。
- `migrated_from_reserve` の判定方法: プロビジョニング時にReserve DBを `cognito_sub` で照会して存在すれば true、またはid_tokenのカスタムクレームで判定(発展)。シンプルさ優先で前者を推奨します。なお `/api/reservations` で案A(proxy構成)を選んだ場合は、サービス境界を保つためReserve DBを直接参照せず、Reserve APIの内部エンドポイント経由で照会します(DB直接参照は案B向け)。

### points

| カラム | 型 | NULL | デフォルト | 説明 |
|---|---|---|---|---|
| id | integer / bigint | NO | 自動採番 | 主キー |
| user_id | integer / bigint | NO | — | FK → users.id。**UNIQUE制約**(1ユーザー1残高レコード) |
| balance | integer | NO | 0 | 現在のポイント残高。0以上をCHECK制約で保証 |
| updated_at | timestamp | NO | 現在時刻 | 残高更新日時 |

- `users` のプロビジョニングと同一トランザクションで `balance = 0` のレコードを作成します。
- `balance` は `point_transactions.amount` の合計と一致します(集計キャッシュ)。本プロジェクトでは参照のみのため不整合は起きにくいですが、シードでデータを入れる際は両方を整合させてください。

### point_transactions

| カラム | 型 | NULL | デフォルト | 説明 |
|---|---|---|---|---|
| id | integer / bigint | NO | 自動採番 | 主キー |
| user_id | integer / bigint | NO | — | FK → users.id |
| amount | integer | NO | — | 増減ポイント。付与は正、消費は負。0は不可 |
| reason | varchar(255) | NO | — | 例: 「来店ポイント」「新規登録ボーナス」 |
| created_at | timestamp | NO | 現在時刻 | 取引日時 |

- インデックス: `(user_id, created_at DESC)`。履歴表示は新しい順で取得します。
- ポイントの付与・消費APIは**スコープ外**です([docs/requirements.md](requirements.md))。動作確認用データはシードで投入します(例: 新規登録ボーナス+500、来店ポイント+120)。

## Reserve側 migration仕様(cognito_sub追加)

M3-01のissueで、Reserve(または代替の最小認証アプリ)のリポジトリに次のmigrationを追加します。

| 項目 | 仕様 |
|---|---|
| 対象テーブル | `users` |
| 追加カラム | `cognito_sub varchar(36)` |
| NULL許可 | **YES**(未移行ユーザーはNULLのため) |
| デフォルト | NULL |
| 制約 | `UNIQUE (cognito_sub)`(NULLは重複可。部分UNIQUEインデックスでも可) |
| ロールバック | カラム削除のdown migrationを用意する |

- 既存データを更新しない「カラム追加のみ」のmigrationなので、後方互換です。旧認証は移行期間中もそのまま動きます。
- `password_hash` カラムは**削除しません**。User Migration Lambdaが照合に使い続けるためです。全ユーザーの移行完了を確認できるまで残します(削除自体もスコープ外)。

### 移行状態の関係図

```mermaid
erDiagram
    reserve_users {
        int id PK
        string email UK
        string password_hash "Lambdaが照合に使用"
        string cognito_sub UK "移行済みならsub、未移行はNULL"
    }
    cognito_user_pool {
        string sub PK "Lumina ID(正)"
        string email
        boolean email_verified
    }
    members_users {
        int id PK
        string cognito_sub UK
        boolean migrated_from_reserve
    }
    cognito_user_pool ||--o| reserve_users : "sub = cognito_sub"
    cognito_user_pool ||--o| members_users : "sub = cognito_sub"
```

同一人物が「Cognitoのsub」を介して両アプリのプロファイルに繋がります。ReserveとMembersのDB同士は直接紐付けません。

## 移行完了率の確認SQL

M3-04(移行検証)で使用します。Reserve DBに対して実行します。

```sql
-- 移行完了率(顧客ロールのみ対象。最小認証アプリの場合はWHERE句を外す)
SELECT
  COUNT(*)                                          AS total_users,
  COUNT(cognito_sub)                                AS migrated_users,
  ROUND(COUNT(cognito_sub) * 100.0 / COUNT(*), 1)   AS migrated_pct
FROM users
WHERE role = 'customer';

-- 未移行ユーザーの一覧(移行の呼びかけ対象)
SELECT id, email, created_at
FROM users
WHERE role = 'customer' AND cognito_sub IS NULL
ORDER BY created_at;
```

## インデックス・制約方針

- 認証後の検索はすべて `cognito_sub` 経由になるため、両アプリの `users.cognito_sub` にUNIQUEインデックスを必ず張ります。
- 外部キーは物理制約として張ります(Members内の `points.user_id`、`point_transactions.user_id`)。
- 状態遷移を持つstatusカラムは本プロジェクトにはありません(予約statusはReserve側の管轄)。
