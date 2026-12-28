# 本番運用・障害復旧 Runbook

## オンデマンドの状態確認

個人開発の参照用サービスとして、可用性はベストエフォートとし、SLA・SLO・厳密なRTOを設定しない。永続的な業務データがないためRPOは対象外。定期的な外形監視や障害通知の仕組みは導入せず、必要時の状態確認と再構築可能性を重視する。

- GitHub Actionsの Ops / Production Health Check を必要時に手動実行する。公開DNS、TLS証明書、HTTPS GET / のHTTP 200を確認する。失敗時はWorkflow失敗として実行結果を確認する。定期実行・有効化フラグはない。
- リポジトリVariablesのPRODUCTION_MONITOR_DOMAINに本番ドメインを設定する。EnvironmentやAWS認証は不要。手動実行にはdefault branchへのWorkflow反映が必要。初回デプロイ後に動作を確認する。ブラウザまたは `bash deployment/check-https.sh xiv-craftsmanship.com` でも確認できる。
- EC2コンソールの標準メトリクス（CPUUtilization、NetworkIn/Out、StatusCheckFailed、CPUCreditBalance等）を確認する。標準メトリクスだけではOSメモリ・ファイルシステム空き容量は確認できない。CloudWatch Agent・追加アラーム・SNSは当面導入しない。
- Docker healthcheckはコンテナの状態を示す。unhealthyだけでは自動再起動しない。外形確認も全API・DBの正常性を保証しない。Docker healthcheckとrestart policyは起動制御・デプロイ判定・プロセス復旧のため維持する。

## 公開停止と再開

本番公開の停止・再開は両操作がmainに反映された後、[CD / Production Deployment](https://github.com/hazuki3417/xiv-craftsmanship-IaC/actions/workflows/production-deployment.yml) から実行する。対象はCaddyのみであり、EC2・DB・DNS・証明書・リリース履歴は削除されない。EC2等の利用料金は継続する。GitHub・GHCR上のデータ配布を止める操作とは異なる。

| operation | DIGEST欄 | 動作 |
| --- | --- | --- |
| suspend | 全欄空欄 | 停止状態を記録し、Caddyを停止する |
| deploy | 4つすべて入力 | 停止中はDB・API・Webのみを起動し、公開を再開しない |
| rollback / recover | 全欄空欄 | 停止中は復旧先のDB・API・Webのみを起動する |
| resume | 全欄空欄 | 現在の確定リリースのCaddyを起動し、HTTPS 200を確認する |

1. 実行中のCDおよびSSMコマンドがないことを確認する。pendingが残っている場合は事前に復旧する。
2. Run workflowを開き、Branchにmain、operationにsuspendを選び、Digestを空欄のまま実行する。production Environmentの承認が表示されたら内容を確認して承認する。
3. Workflowの成功とSSM command IDを確認・記録する。外部ネットワークからHTTPとHTTPSの両方が接続できないことを確認する。DNSや証明書のエラーだけを停止成功の根拠にしない。
4. 停止中に修正版を反映する場合は、通常のdeployを最新mainから実行する。リリース変更時のDB再初期化は通常どおり行われる。内部3サービスのhealthy確認後もCaddyは起動されない。外部Health Checkの失敗は想定内であり、公開されていないことを確認する。
5. 再開の承認後、最新mainでresumeを実行する。Workflowが成功したら、手動Health CheckとPC・モバイルの主要操作を確認する。

停止状態はEC2上の `/opt/xiv-craftsmanship/suspended` の有無で記録される。停止の途中で失敗した場合もファイルが残るため、その存在だけでCaddyの停止を保証できない。再開時にCaddyの起動またはTLS・HTTP 200確認に失敗した場合はCaddyの停止を試み、停止状態を保持する。失敗・キャンセル・強制終了時はSSMの実行状態と実際のCaddyの状態を確認し、必要ならsuspendを再実行する。suspendとresumeは同じ操作を繰り返せる。pendingが残っている間は両操作を拒否する。

停止中は旧コミットのCDをRe-runしたり、直接 `docker compose up` を実行したりしない。停止対応前のスクリプトはこのファイルを参照しない。EC2を再構築すると停止状態のファイルも失われる。停止継続が必要な場合は新EC2への初回デプロイ前に、承認済みSSM Run Commandで `/opt/xiv-craftsmanship/suspended` を作成する。作成されていることを確認してから最新mainのCDを実行する。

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
if test -e /opt/xiv-craftsmanship/suspended; then echo 'Publication suspension recorded'; fi
# 対象コンテナIDを確認してから
docker logs --tail 100 CONTAINER_ID
```

1. Actionsの手動Health Check・CD履歴、SSM command IDと実行結果を確認する。CDのキャンセル後もSSMが実行中の可能性がある。
2. EC2のステータスチェック、SSM接続、Docker、空き容量を確認する。
3. Caddy → Web → API → DBの順にコンテナ状態とログを確認する。DB初期化失敗時はデータを修復せずseedから再構築する。
4. DNSがElastic IPを指しているか、Security Groupの80/443、Caddyの証明書取得状況を確認する。
5. 障害原因・影響範囲・復旧方針を記録し、変更操作は承認後に実施する。

## 復旧

| 状況 | 対応 |
| --- | --- |
| デプロイ失敗・自動復旧成功 | 公開中は前リリースの外部Smoke確認、停止中はCaddy停止と内部サービスの状態確認。原因修正後に新規deploy |
| pending残存 | 実行中のSSMがないことを確認し、CDのrecoverを承認後に実行 |
| 現行リリース不具合 | CDのrollbackを承認後に実行 |
| DB初期化失敗 | 正常なDigestで新規deployしseedから再生成 |
| Docker/OS障害 | 原因調査、必要なら再起動またはホスト再構築 |
| EC2消失・復旧不能 | Terraformで再作成、再デプロイ |

EC2再構築時はTerraform stateのバックアップとplanレビューを行う。承認後にapplyし、Elastic IP・DNSの関連付け、cloud-init・SSMを確認する。GitHub production EnvironmentのEC2_INSTANCE_IDを新しいIDに更新する。必要ならGHCR読み取り認証を再設定し、直近の成功したCD履歴の4つのDigestと対応するIaCリビジョンから承認済みリリースを再デプロイする。新ホストではローカルstate・証明書・DBパスワードは復元前提とせず再生成する。ACMEレート制限に注意し、無意味な再作成を繰り返さない。外部Smoke/E2Eで確認する。復旧時間は実測後に決定する。

## ディスクとリリース履歴

当面は自動削除しない。デプロイ前後や必要時にdf、docker system dfを確認する。空き容量20%未満を暫定的な調査目安とする。現行・直前リリースとその4イメージを保護し、それ以外の履歴は不要と判断したもののみ削除する。古い履歴のGitHub Actions記録が消える前に成功したDigestとIaC commitを秘密なしで保存する。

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
- [ ] suspend、停止中のdeploy/rollback/recover、HTTP・HTTPS接続不可、resume、再開後の外部Health Check
- [ ] 手動Health Checkの成功・失敗判定確認
- [ ] CPU・メモリ・ディスク・費用の実測、容量・タイムアウト調整
- [ ] ホスト交換・再デプロイ手順の確認（実際の交換は別途承認）

