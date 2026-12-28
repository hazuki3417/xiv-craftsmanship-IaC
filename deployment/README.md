# Deployment

本番用ComposeとCaddy設定。AWSの構築はTerraform、アプリケーションの起動・更新はComposeで行う。EC2上のdeploy.shでデプロイ・ロールバックを管理する。GitHub ActionsからSSM経由で配布・実行する。

## CD認証

Terraformで定義するデプロイ専用RoleをGitHub OIDCで引き受け、SSM Run Commandで本番EC2を操作する。GitHub production Environmentのmain限定設定が必須。詳細は[Production](../terraform/production/README.md)を参照。Workflowはproduction-deployment.yml。Environmentの実設定は初回構築時に行う。

## GitHub Actionsからの実行

CD / Production Deployment をmainから手動実行する。production Environmentを作成し、許可ブランチをmainに限定し、利用可能な承認ルールを設定する。VariablesにAWS_REGION、AWS_ROLE_ARN、EC2_INSTANCE_ID、DOMAIN_NAMEを設定する。workflow_dispatchの実行は明示的な本番操作の承認後に限る。

deployではWeb/API/DB/Caddyのsha256:付きDigestを入力する。rollback/recover/suspend/resumeはDigest不要。リリースIDはmainのcommit SHA・run ID・attemptから生成する。実行履歴に入力とSSM command IDを残す。AWSアクセスキーやDBパスワードをGitHubに保存しない。

レビュー済みスクリプトと設定を圧縮し、SSM Run Commandのパラメータで転送する。payloadは20,000 bytes以下に制限する。DBパスワードはEC2上でリリースごとに生成するため、SSMのコマンド履歴に秘密を含めない。GHCRが非公開の場合は初回構築時にrootのDockerへ読み取り専用の認証を別途安全に設定する。WorkflowではGHCRの秘密を転送しない。公開範囲・実際の認証方式は検証フェーズで確認する。

SSM commandの成功を待ち、失敗・タイムアウトはWorkflow失敗とする。Workflowのキャンセルや通信断でEC2のコマンドが停止する保証はないため、再実行前にcommand IDで状態を確認する。SSM出力は秘密の混入を避けるためActionsログへ転載しない。EC2上のflockとGitHub concurrencyで並行実行を防ぐ。外部Smoke/E2Eは別途行う。

## 構成

Caddyのみ80/443を公開し、Caddy→Web→API→DBを個別ネットワークで接続する。DBネットワークはinternal。Caddyの/dataと/configは名前付きボリュームに保存し、通常の更新で証明書を破棄しない。Caddyのhealthcheckはコンテナ内loopbackのHTTP応答のみ確認するため、HTTPS・Webの外部Smoke Testは別途必要。

## 設定

.env.example を .env にコピーし、4イメージの実在するDigestを設定する。ゼロDigestはサンプルであり配布物ではない。Web/API/DBはGHCR、CaddyはDocker Hub公式イメージを使用する。x86_64互換性と公開・認証状況は実際のDigestで確認する。DB_PASSWORDは openssl rand -hex 32 等で生成する（APIが接続URIを文字列連結するためhexに限定）。DBのseedにはexample所有者が明記されているためユーザー・DB名はexampleを維持する。APIは現時点で同じDB所有者を利用し、SELECT専用Roleは別途検討する。.envはroot所有・0600としGitへ登録しない。

## DBライフサイクル

DBデータは実行中とホスト再起動時だけ保持する匿名ボリューム。通常の停止・再起動ではseedを再投入しない。リリース変更・ロールバック時にはDBを新規初期化するため、全サービスを停止・削除してから再作成する。docker compose down -v はCaddyの証明書も削除するため使用しない。deploy.shではDB匿名ボリュームだけを明示的に削除する。既存DBを再利用する単純な docker compose up はリリース切り替え手順として使用しない。

DBイメージのinit.sh成功後にzz-ready.shが完了マーカーを作る。healthcheckはマーカーとTCP readinessの両方を確認する。seed失敗後にPostgreSQLが再起動してもマーカーがなければhealthyにしない。失敗したDBは匿名ボリュームごと再作成する。

## デプロイ・ロールバック

承認済みのリリースbundle（compose.yaml、Caddyfile、db-ready.sh、validate-release.sh、.env）をEC2へ配置する。deploy.shはrootとして実行する。GHCRが非公開の場合は事前にrootのDocker認証を済ませる。認証情報はbundleに入れない。

```sh
sudo bash deploy.sh deploy RELEASE_ID /path/to/bundle
sudo bash deploy.sh rollback
sudo bash deploy.sh recover
sudo bash deploy.sh suspend
sudo bash deploy.sh resume
```

リリースIDは一意とする。/opt/xiv-craftsmanship/releases配下に設定のスナップショットを保存し、stateに現在・直前のIDを記録する。パスワードを含むためroot以外に公開しない。flockで並行実行を禁止する。

新イメージをpullしてから停止し、DBの匿名ボリュームを削除し、名前付きCaddyボリュームを保持したまま起動する。通常はComposeの全サービスhealthy待機（最大900秒）と、ローカルのCaddyに対する公開ホスト名でのTLS検証付きHTTP 200の確認を行う。DNSが設定済みであり、ACME証明書が取得可能である必要がある。外部ネットワークからのSmoke/E2Eは別途実施する。

失敗時は最後に成功したリリースへ復旧し、初回失敗時は停止・削除する。復旧できてもデプロイは失敗終了する。強制終了などでpendingが残った場合は次回deploy/rollbackを拒否する。原因を調査し、recoverを実行して最後の確定リリースへ戻す。復旧に失敗した場合はpendingを保持する。旧イメージは自動削除しない。現行・直前を保護し、それ以外は承認後に個別整理する。EC2再作成ではローカルstateと証明書が失われるため、承認済みbundleから再デプロイする。

## 運用

公開停止時は `/opt/xiv-craftsmanship/suspended` が作成され、Caddyだけが停止される。停止中のdeploy/rollback/recoverではDB・API・Webのみが起動され、Caddyは起動されない。resumeでは現在の確定リリースのCaddyだけが起動され、TLSとHTTP 200の確認が成功してから停止状態が解除される。停止・再開だけではDBの再初期化やリリースIDの変更は行われない。操作と失敗時の手順は[Runbook](../docs/operations/runbook.md#公開停止と再開)を参照。

オンデマンドの状態確認、障害調査、復旧、ディスク整理の手順は[Runbook](../docs/operations/runbook.md)を参照。定期外形監視は行わず、必要時に手動Health Checkを実行する。

## 検証

```sh
cp .env.example .env
# 実際のDigest・パスワードを設定し chmod 600 .env
bash validate-release.sh
docker compose config --quiet
```

CIはComposeモデルとCaddyfile、Shell構文、SSMリクエスト、公開停止・再開および停止中のリリース操作を検証する。公開操作のテストでは一時ディレクトリとDocker・curlの模擬コマンドを使用する。実イメージのpull・起動、seed、HTTPS、外部Smoke Testは後続の実行検証で確認する。CaddyのCI構文検証には2-alpineを暫定使用し、本番はDigest固定とする。本番操作には明示的な承認が必要。
