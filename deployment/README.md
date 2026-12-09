# Deployment

本番用ComposeとCaddy設定。AWSの構築はTerraform、アプリケーションの起動・更新はComposeで行う。デプロイ/ロールバック自動化は後続工程。

## CD認証

Terraformで定義するデプロイ専用RoleをGitHub OIDCで引き受け、SSM Run Commandで本番EC2を操作する。GitHub production Environmentのmain限定設定が必須。詳細は[Production](../terraform/production/README.md)を参照。Workflow実装・Environment設定・Secrets配布は後続工程。

## 構成

Caddyのみ80/443を公開し、Caddy→Web→API→DBを個別ネットワークで接続する。DBネットワークはinternal。Caddyの/dataと/configは名前付きボリュームに保存し、通常の更新で証明書を破棄しない。Caddyのhealthcheckはコンテナ内loopbackのHTTP応答のみ確認するため、HTTPS・Webの外部Smoke Testは別途必要。

## 設定

.env.example を .env にコピーし、4イメージの実在するDigestを設定する。ゼロDigestはサンプルであり配布物ではない。Web/API/DBはGHCR、CaddyはDocker Hub公式イメージを使用する。x86_64互換性と公開・認証状況は実際のDigestで確認する。DB_PASSWORDは openssl rand -hex 32 等で生成する（APIが接続URIを文字列連結するためhexに限定）。DBのseedにはexample所有者が明記されているためユーザー・DB名はexampleを維持する。APIは現時点で同じDB所有者を利用し、SELECT専用Roleは別途検討する。.envはroot所有・0600としGitへ登録しない。

## DBライフサイクル

DBデータは実行中とホスト再起動時だけ保持する匿名ボリューム。通常の停止・再起動ではseedを再投入しない。リリース変更・ロールバック時にはDBを新規初期化するため、全サービスを停止・削除してから再作成する。docker compose down -v はCaddyの証明書も削除するため使用しない。後続デプロイスクリプトではDB匿名ボリュームだけを明示的に削除する。既存DBを再利用する単純な docker compose up はリリース切り替え手順として使用しない。

DBイメージのinit.sh成功後にzz-ready.shが完了マーカーを作る。healthcheckはマーカーとTCP readinessの両方を確認する。seed失敗後にPostgreSQLが再起動してもマーカーがなければhealthyにしない。失敗したDBは匿名ボリュームごと再作成する。

## 検証

```sh
cp .env.example .env
# 実際のDigest・パスワードを設定し chmod 600 .env
bash validate-release.sh
docker compose config --quiet
```

CIはComposeモデルとCaddyfile、Shell構文を検証する。実イメージのpull・起動、seed、HTTPS、外部Smoke Testは後続の実行検証で確認する。CaddyのCI構文検証には2-alpineを暫定使用し、本番はDigest固定とする。本番操作には明示的な承認が必要。
