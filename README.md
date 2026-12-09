# xiv-craftsmanship IaC

Terraformによる本番インフラの構築と、Docker Composeによるアプリケーションのデプロイを管理するリポジトリです。

## 開発環境

```sh
devbox shell
terraform version
terraform -chdir=terraform/production init -backend=false
terraform -chdir=terraform/production fmt -check
terraform -chdir=terraform/production validate
```

現段階ではTerraformのバージョン制約のみを定義しています。AWSリソース、Provider、リモートState、CI/CDは後続PRで整備します。Devboxのlockfileは実環境で依存解決した後にコミットしてください。

## ディレクトリ

- `terraform/bootstrap/`: リモートState管理基盤（後続工程）
- `terraform/production/`: 本番AWSリソース
- `deployment/`: Compose・リリース定義・デプロイスクリプト（後続工程）
- [基本設計](docs/architecture/infrastructure.md)

## ブランチ運用

- `develop` は開発基準ブランチ。通常のPRはdevelopへ向ける。
- `main` はリリース用。develop → main のPRで反映する。
- 対象CIの成功と明示的な承認を確認してからマージする。
- マージ済み作業ブランチは原則削除する。
- インフラのapply、既存リソースの移行・削除、本番デプロイには別途明示的な承認が必要。

旧CDK実装はGit履歴から参照可能。コード削除はAWS上のリソース削除を意味しない。
