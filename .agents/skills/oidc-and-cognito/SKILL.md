---
name: oidc-and-cognito
description: OIDC概念とCognito用語の対応、PKCEフローの検証ポイント、JWT検証チェックリスト、User Migration Lambdaの入出力仕様、よくあるハマりどころ。OIDC・Cognito関連のissue(M1〜M4ほぼ全部)で参照する。
---

# oidc-and-cognito

Lumina IDプロジェクト固有の知識集です。仕様の正はdocs/(特に api.md と screens.md)にあり、このスキルはその理解を助ける参照資料です。

## OIDC概念とCognito用語の対応表

| OIDCの概念 | Cognitoでの呼び名 | 本プロジェクトでの実体 |
|---|---|---|
| IdP / OpenID Provider | User Pool | `lumina-id-dev` |
| RP / Client | App Client | `lumina-reserve-client` / `lumina-members-client` |
| client_id | App Client ID | Terraform outputで取得 |
| 認可エンドポイント | Hosted UIの `/oauth2/authorize` | ログイン開始のリダイレクト先 |
| トークンエンドポイント | `/oauth2/token` | code→トークン交換、refresh |
| RP-Initiated Logout | `/logout` | IdPセッション破棄 |
| UserInfoエンドポイント | `/oauth2/userInfo` | access_tokenで属性取得 |
| issuer(iss) | `https://cognito-idp.ap-northeast-1.amazonaws.com/<UserPoolId>` | JWT検証で照合 |
| JWKS | `<iss>/.well-known/jwks.json` | 署名検証用公開鍵 |
| エンドユーザー識別子 | sub | アプリDBとの紐付けキー |
| 外部IdP連携 | Identity Provider(Google等) | Should-1 |
| 認証イベントフック | Lambdaトリガー | User Migration / Pre Token Generation |

## PKCEフロー: 各ステップで誰が何を検証するか

フロー全体は docs/screens.md のシーケンス図が正です。検証の要点だけ抜き出します。

| タイミング | 検証者 | 検証内容 | 破られると |
|---|---|---|---|
| 認可リクエスト送信前 | SPA | code_verifier(43〜128文字の乱数)とstateを生成・保存できているか | — |
| 認可リクエスト受信時 | Cognito | client_idが存在し、redirect_uriが登録値と完全一致するか | 任意サイトへのcode流出 |
| callback受信時 | SPA | **stateが保存値と一致するか**(不一致・欠落は中断) | CSRF(攻撃者のcodeでログインさせられる) |
| トークン交換時 | Cognito | **SHA-256(code_verifier) == 認可時のcode_challenge**、codeが未使用・期限内(5分)か | 盗んだcodeのトークン化 |
| API呼び出し時 | バックエンド | JWT検証5項目(下記) | トークン偽造・流用 |

## JWT検証の実装チェックリスト

middleware実装(M2-02)とそのテストで、以下を漏れなく満たすこと(仕様: docs/api.md)。

- [ ] ヘッダの `kid` でJWKSから鍵を選び、**RS256**署名を検証する(`alg: none` や HS256 を受け付けない)
- [ ] `iss` がUser PoolのURLと完全一致する
- [ ] `exp` が未来である(期限切れは `TOKEN_EXPIRED`、他は `INVALID_TOKEN`)
- [ ] `token_use == "access"` である(id_tokenを拒否)
- [ ] `client_id` が自アプリのApp Client IDと一致する(**`aud` ではない**。下記ハマりどころ)
- [ ] JWKSをキャッシュし、未知kidのときだけ再取得。再取得しても未知なら拒否
- [ ] 異常系テスト4本以上: 改ざん署名 / 期限切れ / iss不一致 / 他クライアントのトークン
- [ ] 検証済みsubをコンテキストに載せ、ハンドラはsubだけを信頼する

## User Migration Lambdaの入出力仕様

M3-02で実装します。Cognitoは「User Poolに存在しないユーザー名でのログイン試行」時にこのLambdaを呼びます。

### 入力(event)

| フィールド | 内容 |
|---|---|
| `event.triggerSource` | `"UserMigration_Authentication"`(ログイン時)または `"UserMigration_ForgotPassword"`(パスワード忘れ時) |
| `event.userName` | ユーザーが入力したユーザー名(本プロジェクトではメールアドレス) |
| `event.request.password` | ユーザーが入力した平文パスワード(**Authenticationのときのみ**。ログに出さないこと) |
| `event.response` | 空オブジェクト。ここに詰めて返す |

### 出力(eventをそのまま返し、responseを埋める)

移行を許可する場合:

```json
{
  "response": {
    "userAttributes": {
      "email": "sato@example.com",
      "email_verified": "true",
      "name": "佐藤 花子"
    },
    "finalUserStatus": "CONFIRMED",
    "messageAction": "SUPPRESS"
  }
}
```

- `email_verified: "true"`(文字列)にしないと、移行ユーザーに再度メール検証が要求される
- `finalUserStatus: "CONFIRMED"` にしないと、初回ログイン時にパスワード変更を強制される(=「パスワードそのまま移行」が壊れる)
- `messageAction: "SUPPRESS"` でウェルカムメールを抑止する
- 拒否する場合は**例外をthrowする**(Hosted UIには通常の認証失敗として表示される)
- `UserMigration_ForgotPassword` は、Reserve側でパスワードを照合できない(平文がない)ため、本プロジェクトでは移行拒否(throw)でよい
- 移行成功時にReserveの `users.cognito_sub` を更新する処理を忘れない(subはPost Confirmation後に確定するため、Lambda内ではメールで特定→後続の初回ログイン時にsubを書く、またはPost ConfirmationトリガーやuserInfo経由で書く。推奨: Migration Lambda内でReserveの照合APIに「移行済みマーク」を付け、subの書き込みはReserve APIの初回JWT検証時に行う)

## よくあるハマりどころ

### redirect_mismatch エラー

- `redirect_uri` はApp Clientの登録値と**バイト単位で完全一致**が必要。典型的な差分: 末尾スラッシュ有無、`http`/`https`、ポート番号、`localhost` と `127.0.0.1`
- 認可リクエスト時とトークン交換時の `redirect_uri` も互いに一致している必要がある
- 確認: docs/infra.md の固定値表 ↔ Terraformの `callback_urls` ↔ フロントの `.env` の3点を突き合わせる

### aud vs client_id(検証が通らない/通ってはいけないものが通る)

- **Cognitoのaccess_tokenには `aud` クレームがない**。`client_id` クレームで検証する
- `aud` があるのはid_token。汎用JWTライブラリの `audience` オプションはaccess_tokenでは失敗する
- 逆に「audがないから」とaudience検証を丸ごと外すと、**他のApp Client向けトークンが通る**脆弱性になる。client_idの手動検証を必ず入れる

### Hosted UIのキャッシュ・セッション

- App Client設定(callback URL等)の変更が反映されないように見える → ブラウザがHosted UIをキャッシュしている。シークレットウィンドウで再確認する
- 「ログアウトしたはずなのにログイン画面が出ない」→ ローカルのトークンを消しただけでIdPセッションCookieが残っている。`/logout` エンドポイントを通す(docs/screens.md のログアウトフロー)
- SSO検証(M4-02)と非SSO検証は**同一ブラウザの通常ウィンドウ/シークレットウィンドウ**を使い分けると再現が安定する

### その他

- トークンをデバッグするときはjwt.io等に**本物のトークンを貼らない**。ローカルでデコードする(`base64url` デコードのみ。署名検証不要)
- Authorization Codeの有効期限は約5分、かつ**1回しか使えない**。callbackページのリロードで「invalid_grant」になるのは正常
- User Migration Lambdaのテストで同じメールを何度も使う場合、User Poolから該当ユーザーを削除してから再試行する(2回目以降はLambdaが呼ばれないため)
