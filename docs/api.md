# Lumina ID API設計書

このドキュメントは、Lumina Members APIの仕様と、バックエンド共通のJWT検証仕様、参照するCognitoエンドポイントを定義します。パス・エラー形式・検証項目はここで固定し、全実装がこれに従います。

## 認証方式

Members APIのすべてのエンドポイントは認証必須です。

- リクエストヘッダ: `Authorization: Bearer <access_token>`
- `<access_token>` はCognitoが発行したaccess_tokenです。**id_tokenを送ってはいけません**(後述の `token_use` 検証で拒否されます)。
- SNSカリキュラムではHttpOnly Cookie方式を使いましたが、本プロジェクトはOIDCの標準的なBearerトークン方式を採用します。トークンの保存方針はフロントエンド側の設計判断です([docs/requirements.md](requirements.md) Must-2)。

## エラー形式

エラーレスポンスは全APIで次の形式に統一します。SNSカリキュラムの `{"message": "..."}` 形式に `code` を追加した形です。

```json
{
  "message": "アクセストークンの有効期限が切れています",
  "code": "TOKEN_EXPIRED"
}
```

| HTTPステータス | code | 発生条件 |
|---|---|---|
| 401 | `UNAUTHORIZED` | Authorizationヘッダがない、Bearer形式でない |
| 401 | `INVALID_TOKEN` | 署名不正、iss不一致、client_id不一致、token_useがaccessでない、デコード不能 |
| 401 | `TOKEN_EXPIRED` | `exp` が過去(フロントはこのcodeを見てrefreshを試みる) |
| 403 | `FORBIDDEN` | 認証は通ったが権限がない(スコープ検証を実装した場合) |
| 404 | `NOT_FOUND` | リソースが存在しない |
| 502 | `UPSTREAM_ERROR` | Reserve APIへのproxy失敗(案Aのみ) |
| 500 | `INTERNAL_ERROR` | 想定外のサーバーエラー |

`TOKEN_EXPIRED` と他の401を区別するのは、フロントエンドが「refreshすれば直る401」と「再ログインが必要な401」を見分けるためです。

## Members API エンドポイント一覧

| メソッド | パス | 認証 | 役割 |
|---|---|---|---|
| `GET` | `/api/me` | 要 | ログイン中ユーザーの取得(初回は自動プロビジョニング) |
| `GET` | `/api/points` | 要 | ポイント残高と取引履歴の取得 |
| `GET` | `/api/reservations` | 要 | 予約履歴の取得(Reserveのデータ) |

### GET /api/me

検証済みaccess_tokenの `sub` でMembersの `users` を検索します。**存在しない場合はその場で作成して返します**(自動プロビジョニング。[docs/database.md](database.md))。作成時は同一トランザクションで `points` に残高0のレコードも作ります。

メール・名前はaccess_tokenには含まれないため、プロビジョニング時はCognitoの `userInfo` エンドポイント(下表)をaccess_tokenで呼んで取得するか、フロントからid_tokenのクレームを別途登録する方式でも構いません。推奨は前者(サーバー側で完結するため)。

レスポンス `200`:

```json
{
  "id": 1,
  "cognitoSub": "a1b2c3d4-...",
  "email": "sato@example.com",
  "name": "佐藤 花子",
  "migratedFromReserve": true,
  "createdAt": "2026-07-01T10:00:00Z"
}
```

### GET /api/points

レスポンス `200`(取引履歴は新しい順、最大50件):

```json
{
  "balance": 620,
  "transactions": [
    { "id": 12, "amount": 120, "reason": "来店ポイント", "createdAt": "2026-06-28T12:00:00Z" },
    { "id": 3, "amount": 500, "reason": "新規登録ボーナス", "createdAt": "2026-06-01T09:30:00Z" }
  ]
}
```

### GET /api/reservations

Reserveの予約データを返します。実装は次の**2案から1つを選び**、PRで選択理由を書いてください。

| | 案A: Reserve APIへのproxy | 案B: Reserve DBの直接参照 |
|---|---|---|
| 仕組み | Members APIが受け取ったaccess_tokenをそのままReserve APIの `/api/reservations` に転送し、結果を返す | Members APIがReserve DBに読み取り専用接続し、`cognito_sub` でJOINして予約を取得する |
| 前提 | Reserve API側にもJWT検証middlewareが入っていること(M3完了後の姿) | Reserve DBへのネットワーク到達性と読み取り権限 |
| 長所 | サービス境界が保たれる。実務のマイクロサービス構成に近い | 実装が単純。Reserve APIの改修状況に依存しない |
| 短所 | Reserve API側の改修が前提。障害が連鎖する(`UPSTREAM_ERROR`) | 他サービスのDBに触る「共有DB」アンチパターン。スキーマ変更に弱い |
| 推奨 | Reserveが完成している人 | 代替の最小認証アプリで進めている人(予約データはシードで用意) |

レスポンス `200`(どちらの案でも同一形式に整形します。新しい順):

```json
{
  "reservations": [
    {
      "id": 45,
      "startAt": "2026-07-12T14:00:00Z",
      "endAt": "2026-07-12T15:30:00Z",
      "status": "confirmed",
      "menus": ["カット", "カラー"],
      "staffName": "山田 太郎",
      "totalPrice": 12000
    }
  ]
}
```

代替の最小認証アプリで進めていて予約データが存在しない場合は、Reserve側DBに `reservations` 相当のダミーテーブル+シードを用意するか、空配列を返す実装でも受入条件を満たせます(issue M4-01参照)。

## JWT検証仕様(バックエンド共通)

Members API(および M3 以降はReserve API)のmiddlewareは、次の**すべて**を検証します。1つでも欠けると脆弱性になります。

| # | 検証項目 | 内容 |
|---|---|---|
| 1 | 署名 | ヘッダの `kid` に対応する公開鍵をJWKSから選び、RS256署名を検証する |
| 2 | `iss` | `https://cognito-idp.ap-northeast-1.amazonaws.com/<UserPoolId>` と完全一致 |
| 3 | `exp` | 現在時刻より未来であること(期限切れは `TOKEN_EXPIRED`) |
| 4 | `token_use` | `"access"` であること(id_tokenの取り違え防止) |
| 5 | `client_id` | 自アプリのApp Client IDと一致すること |

> **注意(aud vs client_id)**: 一般的なOIDCではaudienceは `aud` クレームで検証しますが、**Cognitoのaccess_tokenには `aud` がなく、代わりに `client_id` クレームが入ります**(`aud` が入るのはid_tokenです)。汎用JWTライブラリの `audience` オプションを指定すると「audがない」で検証に失敗するため、access_tokenでは `client_id` を自分で検証します。詳細は `.claude/skills/oidc-and-cognito/SKILL.md`。

検証成功時は `sub`(および実装していれば `scope`)をリクエストコンテキストに格納し、後続処理から参照できるようにします。

### JWKSキャッシュ方針

| 項目 | 方針 |
|---|---|
| 取得先 | `<iss>/.well-known/jwks.json`(下表) |
| キャッシュ | プロセス内メモリに保持。TTLは6時間以上でよい(Cognitoの鍵ローテーションはまれ) |
| キャッシュミス時 | トークンの `kid` がキャッシュに存在しない場合のみ再取得する(鍵ローテーション対応) |
| 再取得の抑制 | 再取得しても `kid` が見つからない場合は `INVALID_TOKEN` を返す。未知kidのたびに毎回取得しに行かない(JWKS取得を攻撃者に強制されるDoSを防ぐ) |

「リクエストのたびにJWKSをHTTP取得する」実装はレビューで差し戻します。テストではJWKS取得をモックし、キャッシュが効いていること(2回目の検証でHTTP取得が発生しないこと)を確認してください。

## Cognitoエンドポイント一覧

`<domain>` はHosted UIドメイン(例: `https://lumina-id-<suffix>.auth.ap-northeast-1.amazoncognito.com`)、`<iss>` は上記issuer URLです。

| エンドポイント | URL | 用途 |
|---|---|---|
| 認可(Hosted UI) | `GET <domain>/oauth2/authorize` | ログイン開始。`response_type=code`, `client_id`, `redirect_uri`, `scope=openid email profile`, `state`, `code_challenge`, `code_challenge_method=S256` を付ける |
| トークン | `POST <domain>/oauth2/token` | code→トークン交換(`grant_type=authorization_code` + `code_verifier`)、およびrefresh(`grant_type=refresh_token`) |
| ログアウト | `GET <domain>/logout` | RP-Initiated Logout。`client_id`, `logout_uri` を付ける |
| userInfo | `GET <domain>/oauth2/userInfo` | access_tokenでユーザー属性(email, name等)を取得 |
| JWKS | `GET <iss>/.well-known/jwks.json` | JWT署名検証用の公開鍵セット |
| OIDC設定 | `GET <iss>/.well-known/openid-configuration` | 上記エンドポイントの機械可読なカタログ(動作確認に便利) |

### トークン交換のリクエスト例(M1-04で手動確認)

```bash
curl -X POST "https://lumina-id-<suffix>.auth.ap-northeast-1.amazoncognito.com/oauth2/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=authorization_code" \
  -d "client_id=<members-client-id>" \
  -d "code=<authorization-code>" \
  -d "redirect_uri=http://localhost:5174/callback" \
  -d "code_verifier=<code-verifier>"
```

レスポンス `200`:

```json
{
  "id_token": "eyJraWQi...",
  "access_token": "eyJraWQi...",
  "refresh_token": "eyJjdHki...",
  "expires_in": 3600,
  "token_type": "Bearer"
}
```
