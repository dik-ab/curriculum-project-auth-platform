# Lumina ID 画面定義書

このドキュメントは、Lumina Members SPAの画面仕様と、本プロジェクトの中心である**認証フロー(Authorization Code + PKCE)のシーケンス**を定義します。

ログイン画面・サインアップ画面・パスワードリセット画面は**作りません**。すべてCognitoのHosted UIを使います。「自前のログインフォームを持たない」こと自体が本プロジェクトの設計です。

## 画面一覧

| ID | 画面名 | パス | 認証 | 概要 |
|---|---|---|---|---|
| S-01 | トップ(ログイン誘導) | `/` | 不要 | サービス紹介とログインボタン。ログイン済みなら履歴・ポイントへの導線を出す |
| S-02 | コールバック | `/callback` | 不要 | Hosted UIからのリダイレクト受け口。画面としてはスピナーのみ |
| S-03 | 予約履歴 | `/reservations` | 要 | Reserveの予約履歴を新しい順に表示 |
| S-04 | ポイント | `/points` | 要 | ポイント残高と取引履歴を表示 |

ルーティング形式(historyかhashか)は自由ですが、`/callback` はApp Clientのcallback URL(`http://localhost:5174/callback`)と完全一致させてください([docs/infra.md](infra.md))。

## 画面遷移図

```mermaid
flowchart LR
    S01["S-01 トップ"]
    HUI["Cognito Hosted UI<br>(外部・作らない)"]
    S02["S-02 コールバック"]
    S03["S-03 予約履歴"]
    S04["S-04 ポイント"]

    S01 -->|"ログインボタン"| HUI
    HUI -->|"code付きリダイレクト"| S02
    S02 -->|"トークン取得成功"| S03
    S03 <--> S04
    S03 -->|"ログアウト"| HUI2["Cognito /logout"]
    HUI2 -->|"logout_uri"| S01

    style HUI fill:#fff3e0,stroke:#ef6c00
    style HUI2 fill:#fff3e0,stroke:#ef6c00
```

## 画面仕様

### S-01 トップ(ログイン誘導)

- 構成要素: サービス名「Lumina Members」、説明文、「ログイン / 新規登録」ボタン。
- ボタン押下時の処理が**PKCEフローの起点**です(下のシーケンス図のステップ1〜3)。
- ログイン済み(有効なトークンを保持)の場合はボタンの代わりに「予約履歴を見る」「ポイントを見る」を表示します。

### S-02 コールバック

- クエリパラメータ `code` と `state` を受け取り、トークン交換を行います(シーケンス図のステップ8〜12)。
- `state` が保存済みの値と一致しない場合、および `error` パラメータ(例: `access_denied`)が付いている場合は、エラーメッセージを表示してS-01へ戻します。
- 成功したらS-03へ遷移します。ユーザーには一瞬スピナーが見えるだけの画面です。

### S-03 予約履歴

- `GET /api/reservations` の結果を新しい順に一覧表示します(日時、メニュー、担当スタッフ、金額、ステータス)。
- 0件の場合は「予約履歴はまだありません」を表示します。
- ヘッダに共通ナビゲーション(履歴 / ポイント / ログアウト)を置きます。ログアウトはRP-Initiated Logout([docs/requirements.md](requirements.md) Must-7)。

### S-04 ポイント

- `GET /api/points` の結果を表示します。残高を大きく、その下に取引履歴(日時、理由、増減)を一覧表示します。

### 共通挙動

- APIが `401 TOKEN_EXPIRED` を返したら、refresh_tokenで再取得して1回だけリトライします。refreshも失敗したらトークンを破棄してS-01へ戻します。
- APIがその他の401を返したら、即座にトークンを破棄してS-01へ戻します。

## 認証フロー(Authorization Code + PKCE)

本リポジトリの目玉図です。M1-01の座学、M2-01の実装、M2-02のJWT検証は、すべてこの図の理解が土台になります。各ステップで「誰が」「何を検証しているか」を自分の言葉で説明できるようになってください。

```mermaid
sequenceDiagram
    autonumber
    actor User as ユーザー
    participant SPA as Members SPA<br>(ブラウザ)
    participant HUI as Cognito Hosted UI<br>(/oauth2/authorize)
    participant TOKEN as Cognito<br>(/oauth2/token)
    participant API as Members API
    participant JWKS as Cognito JWKS

    User->>SPA: 「ログイン」を押す
    SPA->>SPA: code_verifier(乱数)と state を生成し保存<br>code_challenge = BASE64URL(SHA-256(code_verifier))
    SPA->>HUI: リダイレクト<br>response_type=code&client_id&redirect_uri<br>&scope=openid email profile<br>&state&code_challenge&code_challenge_method=S256
    HUI->>User: ログイン画面を表示<br>(IdPセッションがあればスキップ = SSO)
    User->>HUI: メールアドレスとパスワードを入力
    HUI->>HUI: 認証成功。code_challengeをcodeに紐付けて保存<br>IdPセッションCookieを発行
    HUI->>SPA: redirect_uriへリダイレクト<br>?code=xxx&state=yyy
    SPA->>SPA: stateが保存値と一致するか検証(CSRF対策)
    SPA->>TOKEN: POST grant_type=authorization_code<br>code + code_verifier + client_id + redirect_uri
    TOKEN->>TOKEN: SHA-256(code_verifier) == 保存済みcode_challenge<br>を検証(コード横取り対策)
    TOKEN-->>SPA: id_token / access_token / refresh_token
    SPA->>SPA: トークンを保存(方針は要件Must-2)
    SPA->>API: GET /api/me<br>Authorization: Bearer access_token
    API->>JWKS: 公開鍵を取得(初回のみ。以後キャッシュ)
    JWKS-->>API: JWKS(公開鍵セット)
    API->>API: 署名・iss・exp・token_use・client_id を検証<br>subでusersを検索、なければ自動プロビジョニング
    API-->>SPA: 200 ユーザー情報
    SPA->>User: ログイン完了。予約履歴画面へ
```

### この図の検証ポイント(誰が何を守っているか)

| ステップ | 検証者 | 検証内容 | 守っている脅威 |
|---|---|---|---|
| 8 | SPA | `state` の一致 | 攻撃者が用意したcodeを踏まされるCSRF |
| 10 | Cognito | `code_verifier` と `code_challenge` の対応 | リダイレクト時にcodeを盗まれても、verifierがなければトークンにできない |
| 16 | Members API | 署名・iss・exp・token_use・client_id | 改ざん・偽造・期限切れ・他プール/他クライアントのトークン流用 |

### ログアウトフロー(RP-Initiated Logout)

```mermaid
sequenceDiagram
    autonumber
    actor User as ユーザー
    participant SPA as Members SPA
    participant COG as Cognito<br>(/logout)

    User->>SPA: 「ログアウト」を押す
    SPA->>SPA: 保持しているトークンをすべて破棄
    SPA->>COG: リダイレクト<br>?client_id=xxx&logout_uri=http://localhost:5174/
    COG->>COG: IdPセッションCookieを破棄<br>(以後、両アプリでSSOが効かなくなる)
    COG->>SPA: logout_uriへリダイレクト
    SPA->>User: S-01 トップを表示
```

ローカルのトークン破棄だけではIdPセッションが残り、「ログアウトしたのに再ログインなしで入れてしまう」状態になります。SSO確認(M4-02)とログアウト(M4-03)はこの表裏の関係を確認するissueです。
