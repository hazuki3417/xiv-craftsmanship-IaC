# xiv-craftsmanship IaC

Terraformによる本番インフラの構築と、Docker Composeによるアプリケーションのデプロイを管理するリポジトリです。

## 開発環境

```sh
devbox shell
terraform version
aws --version
terraform -chdir=terraform/bootstrap init -backend=false -input=false
terraform -chdir=terraform/bootstrap validate
terraform -chdir=terraform/production init -backend=false -input=false
terraform -chdir=terraform/production validate
terraform fmt -check -recursive terraform
```

PRではAWS認証なしでfmt・init（backend無効）・validateを実行する。plan/applyは自動実行しない。Devboxのlockfileは管理済み。Terraform Providerのlockfileは実環境で生成・レビューしてコミットする。

## ワークフローの追加方針

一時的な動作確認や検証のみを目的とする GitHub Actions ワークフローの新設を禁止する。検証後に削除する前提の場合や、作業ブランチ内だけで使用する場合も対象とする。ワークフローを削除しても Actions タブの一覧に登録情報が残る場合があるため、短期の検証のために不要なワークフローを登録しない。

- 検証にはローカル実行、既存の CI・手動実行ワークフロー、作業ブランチ上のテストコードを利用する。
- ワークフロー自体を変更する場合は、変更対象のワークフローの実行結果を確認する。
- 継続的な CI/CD・運用に必要なワークフローを新設する場合は、目的と既存のワークフローで代替できない理由を提示し、事前に承認を得る。

## ディレクトリ

- [terraform/bootstrap/](terraform/bootstrap/README.md): State管理用S3バケット
- [terraform/production/](terraform/production/README.md): 本番AWSリソース（ネットワーク・EC2・SSM用IAM）
- [deployment/](deployment/README.md): 本番Compose・Caddy・リリース設定・CD
- [基本設計](docs/architecture/infrastructure.md)
- [AWSアクセス・Terraform実行権限](docs/operations/aws-access.md)
- [運用・障害復旧 Runbook](docs/operations/runbook.md)
- [Dependabotの条件付き自動マージ・CI設定](docs/dependabot-auto-merge.md)
- [リリース手順](docs/release.md)
- [全リポジトリ共通のリリース・本番デプロイ手順書](docs/operations/release-deployment.md)

## ブランチ運用

- `develop` は開発基準ブランチ。通常のPRはdevelopへ向ける。
- `main` はリリース用。develop → main のPRをmerge commitで反映する。リリース後はmainの履歴をdevelopへmerge commitで同期する（詳細はリリース手順）。
- 対象CIの成功と明示的な承認を確認してからマージする。ただし、[自動マージ条件](docs/dependabot-auto-merge.md)を満たすDependabot PRはdevelopに限り自動マージされる。
- マージ済み作業ブランチは原則削除する。
- インフラのapply、既存リソースの移行・削除、本番デプロイには別途明示的な承認が必要。

旧CDK実装はGit履歴から参照可能。コード削除はAWS上のリソース削除を意味しない。
