# 本番運用・障害復旧 Runbook

## 監視

- GitHub Actionsの Ops / Production HTTPS Monitor は30分間隔（UTC毎時17・47分）のHTTPS GET / を行う。公開DNS、TLS証明書、HTTP 200を確認する。失敗時はWorkflow失敗とし、Actions通知設定で通知を受け取る。スケジュールはdefault branch上で実行され、遅延・停止の可能性がある。SLAや常時監視を保証しない。
- 初回デプロイ・外部Smoke成功後に、リポジトリVariablesのPRODUCTION_MONITOR_DOMAINを本番ドメイン、PRODUCTION_MONITOR_ENABLEDをtrueに設定する。EnvironmentやAWS認証は不要。初期値は無効。default branchへのWorkflow反映とGitHub通知受信を確認する。
- EC2コンソールの標準メトリクス（CPUUtilization、NetworkIn/Out、StatusCheckFailed、CPUCreditBalance等）を確認する。標準メトリクスだけではOSメモリ・ファイルシステム空き容量は確認できない。CloudWatch Agent・追加アラーム・SNSは当面導入しない。
- Docker healthcheckはコンテナの状態を示す。unhealthyだけでは自動再起動しない。外形監視も全API・DBの正常性を保証しない。

## 障害調査

AWS管理者の承認済みSSM Run Commandで下記の読み取り中心のコマンドを実行する。SSHは開放しない。Docker/SSMログに秘密が含まれる可能性があるため外部共有・Actionsへの転載を避ける。.env、docker inspectのEnv、compose configの全出力は取得しない。

```sh
cloud-init status --long
systemctl is-active docker
df -h / /opt/xiv-craftsmanship
free -h
docker system df
docker ps -a --filter label=com.docker.compose.project=xiv-craftsmanship
docker ps -a --filter label=com.docker.compose.project=xiv-craftsmanship --filter health=unhealthy
# 対象コンテナIDを確認してから
docker logs --tail 100 CONTAINER_ID
```

1. Actionsの外形監視・CD履歴、SSM command IDと実行結果を確認する。CDのキャンセル後もSSMが実行中の可能性がある。
2. EC2のステータスチェック、SSM接続、Docker、空き容量を確認する。
3. Caddy → Web → API → DBの順にコンテナ状態とログを確認する。DB初期化失敗時はデータを修復せずseedから再構築する。
4. DNSがElastic IPを指しているか、Security Groupの80/443、Caddyの証明書取得状況を確認する。
5. 障害原因・影響範囲・復旧方針を記録し、変更操作は承認後に実施する。

## 復旧

| 状況 | 対応 |
| --- | --- |
| デプロイ失敗・自動復旧成功 | 前リリースの外部Smoke確認、原因修正後に新規deploy |
| pending残存 | 実行中のSSMがないことを確認し、CDのrecoverを承認後に実行 |
| 現行リリース不具合 | CDのrollbackを承認後に実行 |
| DB初期化失敗 | 正常なDigestで新規deployしseedから再生成 |
| Docker/OS障害 | 原因調査、必要なら再起動またはホスト再構築 |
| EC2消失・復旧不能 | Terraformで再作成、再デプロイ |

EC2再構築時はTerraform stateのバックアップとplanレビューを行う。承認後にapplyし、Elastic IP・DNSの関連付け、cloud-init・SSMを確認する。GitHub production EnvironmentのEC2_INSTANCE_IDを新しいIDに更新する。必要ならGHCR読み取り認証を再設定し、直近の成功したCD履歴の4つのDigestと対応するIaCリビジョンから承認済みリリースを再デプロイする。新ホストではローカルstate・証明書・DBパスワードは復元前提とせず再生成する。ACMEレート制限に注意し、無意味な再作成を繰り返さない。外部Smoke/E2Eで確認する。復旧時間は実測後に決定する。

## ディスクとリリース履歴

当面は自動削除しない。デプロイ前後および定期的にdf、docker system dfを確認する。空き容量20%未満を暫定的な調査目安とする。現行・直前リリースとその4イメージを保護し、それ以外の履歴は不要と判断したもののみ削除する。古い履歴のGitHub Actions記録が消える前に成功したDigestとIaC commitを秘密なしで保存する。

承認済みmainのmaintenance.shをSSM経由で配置しrootで実行する。

```sh
bash maintenance.sh list
# 内容を確認し、承認を得た対象のみ指定
bash maintenance.sh remove-release RELEASE_ID
```

deploy.lockを共有し、pending中の操作、現行・直前リリースの削除を拒否する。イメージは自動削除しない。削除する場合は全コンテナの参照Image IDと現行・直前の.envに含まれる4イメージ（パスワードは表示しない）を確認し、保護イメージと同一Image IDではない不要な参照のみを個別にdocker image rmで削除する。デプロイとの排他を管理者が確保する。docker system prune -a、docker volume prune、docker compose down -v は使用しない。Caddyの名前付きボリュームを保持する。孤立したDB匿名ボリュームが見つかった場合も使用中でないことを個別に確認してから承認を得て削除する。

## 実環境検証チェックリスト

詳細な検証は実装完了後に実施する。各操作の承認と結果を記録する。

- [ ] AWSアカウント、リージョン、Hosted Zone、OIDC Provider、既存リソース・費用確認
- [ ] Bootstrap plan/apply、S3 backend初期化、provider lockfile・Devbox lockfileの整理
- [ ] Production planレビュー・承認・apply
- [ ] EC2 cloud-init、Docker Compose、SSM、EIP・DNS
- [ ] GitHub Environmentのmain制限、Variables、OIDC認証
- [ ] GHCR可視性、amd64対応、4イメージのDigest取得
- [ ] 初回deploy、seed投入時間、内部health、TLS・外部Smoke・ブラウザE2E
- [ ] 更新、失敗時自動復旧、rollback、recover、ホスト再起動
- [ ] 外形監視の有効化、成功・失敗通知確認
- [ ] CPU・メモリ・ディスク・費用の実測、容量・タイムアウト調整
- [ ] ホスト交換・再デプロイ手順の確認（実際の交換は別途承認）

