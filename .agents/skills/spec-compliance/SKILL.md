---
name: spec-compliance
description: PR作成前の仕様適合チェック。変更内容をdocsの要件・DB設計・API設計・インフラ固定値と突合し、チェックリストを出力する。全PRの作成前に使う。
---

# spec-compliance

PRを出す前に、実装が仕様書から外れていないかを突合する手順です。結果のチェックリストはPR本文の「spec-complianceチェック」欄に貼ります。

## 手順

1. `git diff main...HEAD` で変更範囲を把握する
2. 変更が関係するdocsを特定し、該当セクションを開いて1項目ずつ突合する
3. 下のチェックリストを出力し、NGがあれば修正してから再チェックする

## チェックリスト

変更に関係する項目のみ検証します(関係しない項目は「N/A」と明記)。

### 共通

- [ ] issueの受入条件をすべて満たしている
- [ ] 用語がdocs/requirements.mdの用語集と一致している(sub / id_token / access_token などを混用していない)
- [ ] エラーレスポンスが `{"message", "code"}` 形式で、codeがdocs/api.mdの表に定義済みである

### API・認証まわり

- [ ] エンドポイントのパス・メソッドがdocs/api.mdの一覧と一致している
- [ ] 認可にaccess_tokenを使っている(id_tokenをAPIに送っていない)
- [ ] JWT検証が5項目すべてを検証している: 署名 / iss / exp / token_use / client_id
- [ ] JWKSがキャッシュされている(リクエストごとにHTTP取得していない)
- [ ] ユーザーの紐付けにcognito_subを使っている(emailで紐付けていない)

### DBまわり

- [ ] テーブル名・カラム名・型・制約がdocs/database.mdの定義表と一致している
- [ ] users.cognito_sub(両アプリ)にUNIQUE制約がある
- [ ] パスワードやトークンをアプリDBに保存していない

### フロントエンドまわり

- [ ] PKCEのcode_verifierが安全な乱数で、code_challengeがS256である
- [ ] callbackでstateを検証している
- [ ] redirect_uri / logout_uriがdocs/infra.mdの固定値と完全一致している

### Terraformまわり

- [ ] リソースの命名がdocs/infra.mdの固定値と一致している
- [ ] `terraform plan` に意図しない差分がない
- [ ] tfstate・機密値をコミットしていない

### テスト

- [ ] JWT検証には4ケース以上の異常系テストがある(改ざん / 期限切れ / iss不一致 / 他クライアント)※該当PRのみ
- [ ] 受入条件の確認手順をPRの「テスト」欄に書いた
