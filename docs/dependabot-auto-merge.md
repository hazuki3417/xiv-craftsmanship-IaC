# Dependabot の条件付き自動マージ

Webと同じく、公式Action `dependabot/fetch-metadata` で更新内容を確認し、GitHub標準のAuto-mergeを利用する。必須チェックに合格したPRがdevelopへマージされる。mainへの昇格・リリース・AWSへのplan/apply・本番デプロイは既存の手動運用を維持する。

## 対象

develop向け・同一リポジトリ・Dependabot作成・draftでないPRを対象とする。

| 更新 | 自動マージ |
| --- | --- |
| GitHub Actionsの安定版Patch・Minor | CIで使用する `actions/checkout`、`actions/setup-go`、`hashicorp/setup-terraform` のみ |
| GitHub ActionsのMajor、0.x、プレリリース、その他のAction | 対象外 |
| `dependabot/fetch-metadata`、`aws-actions/configure-aws-credentials` | 対象外 |
| Terraform Provider / Module | 対象外 |

Terraformのfmt・init（backend無効）・validateではAWS環境に対する差分を確認できない。Providerの更新は利用者が変更内容、lockfile、必要なplanを確認してマージする。AWS認証用ActionはPRのCIで認証を実行しないため手動マージとする。Docker Composeの本番イメージはデプロイ時にDigestを指定するためDependabotによる更新は追加しない。

- 全更新が既知の直接依存関係で、メンテナー変更指標がなく、更新前後の安定版バージョンと更新種別が一致する場合に限る。
- Workflow・Composite Actionの既存 `uses:` 参照の完全なSHAの更新のみを許可する。各Actionの更新後のSHAがQuality Gateで実行されるWorkflowに含まれることも確認する。Action名・入力・権限の変更、ファイル追加・削除・移動、判定不能な差分、自動マージWorkflow自身の更新は対象外とする。
- グループ内の全依存関係と全変更ファイルが条件を満たす必要がある。セキュリティ更新も同じ条件で判定する。

## グループとスケジュール

| 曜日・時刻（JST） | 対象 | グループ |
| --- | --- | --- |
| 月曜日 09:30 | GitHub Actions | `github-actions-compatible`（Patch・Minor、除外Action以外）、`github-actions-review`（その他） |
| 月曜日 11:00 | Terraform bootstrap | `terraform-providers`（手動レビュー） |
| 月曜日 11:30 | Terraform production | `terraform-providers`（手動レビュー） |

PR上限は各設定5件を維持する。グループ名ではなく実際のメタデータと変更ファイルで自動マージの可否が判定される。グループ変更後に既存PRが閉じられたり再作成されたりする場合がある。

## CI/CD構成

PRはpaths制限なしでQuality Gateが実行される。`.github/config/path-filters.json` に従い、変更検知、必要な再利用Workflow、Quality Gate Resultの順で処理する。

| 変更 | 検査 |
| --- | --- |
| Terraform・Devbox | Terraform Validation（bootstrap、production） |
| deployment配下のコード・設定 | Deployment Validation |
| リリース用スクリプト | Release Workflow Validation |
| Workflow・Action・Dependabot設定・CIスクリプト・変更検知ルール | 全検査 |
| 既知のドキュメントのみ | 検査を省略 |
| 未知パス・空差分・手動実行・リリースからの呼び出し | 全検査 |

Quality Gate Resultは予定された検査のsuccess、予定されない検査のskippedのみ合格とする。検知失敗・意図しない省略・失敗・キャンセル・結果欠落は不合格とする。Release Workflow Validationでは全Workflowの構文、リリーススクリプトの構文、CIの変更検知とDependabot判定の回帰テストを検査する。AWSへ接続せず、イメージ公開や本番環境への変更は実行しない。

Dependabot PolicyはQuality Gateとは独立してdevelop向けPRで実行される。通常PRは処理なしで成功し、対象外のDependabot PRは判定正常終了後に手動マージできる。書き込み権限のあるジョブではPRのコードをcheckout・実行しない。未変更の公式Actionを完全なSHAで固定し、判定スクリプトはPRのベースコミットから取得する。PRのHEAD、変更ファイル件数、全依存のメタデータを照合する。メタデータ取得失敗、HEAD不一致、必要なRulesetsの欠落等ではチェックが失敗する。

## 段階的な導入

1. この変更をCIの成功確認・レビュー後にdevelopへ手動でマージする。リポジトリ変数 `DEPENDABOT_AUTO_MERGE_ENABLED` は未設定またはfalseとし、Allow auto-mergeは無効のままにする。
2. Settings → Rules → Rulesetsでdevelop向けの既存RulesetをActiveにし、PR必須、承認数0、最新base必須、次の必須ステータスチェックを設定する。既存の削除・force-push禁止は維持し、Bypassを追加しない。mainは変更しない。
3. Dependabotの実PRで判定とCIの実行結果を確認する。対象・対象外、失敗・キャンセル時のマージ禁止、最新HEADに対する必須チェックを確認する。
4. Settings → General → Pull Requests のAllow auto-mergeを有効にする。既存のmerge commit方式を維持する。Settings → Secrets and variables → Actions → Variablesで `DEPENDABOT_AUTO_MERGE_ENABLED=true` を設定する。対象PRでGitHub Actionsの書き込み権限とAuto-mergeの動作を確認する。

| 必須チェック | 発行元 |
| --- | --- |
| Quality Gate Result | GitHub Actions |
| Dependabot Auto-merge Policy | GitHub Actions |

ワークフローでもdevelopの実効RulesetにPR必須、strict required status checks、上記2チェックが含まれることを確認してから `gh pr merge --auto --merge --match-head-commit` を実行する。

## 回帰テスト

```sh
bash scripts/ci/test-path-filters.sh
bash scripts/ci/test-dependabot-policy.sh
bash scripts/ci/detect-changes.sh develop HEAD
```

## 停止・例外対応

変数をfalseにし、必要に応じAllow auto-mergeを無効にする。すでにAuto-mergeが設定されたPRはGitHub UIで個別に解除する（変数変更だけでは予約は解除されない）。有効化済みで対象外・判定失敗の場合は現在のHEADを確認し、既存の予約が解除される。権限エラーや解除失敗はログとPRを確認し、必須チェックやコミット検証を無効化しない。

参考: [GitHub公式のDependabot自動化手順](https://docs.github.com/ja/code-security/tutorials/secure-your-dependencies/automate-dependabot-with-actions)、[Webの自動マージ方針](https://github.com/hazuki3417/xiv-craftsmanship-web/blob/develop/docs/dependabot-auto-merge.md)。
