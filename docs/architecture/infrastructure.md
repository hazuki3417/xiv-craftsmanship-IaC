# インフラ基本設計

## 合意済み方針

- AWS、Terraform、単一EC2上のDocker Composeを採用する。
- 常設環境は本番のみ。ローカル・CIの3層Smoke TestとブラウザE2Eで結合検証する。
- GHCRへ公開するイメージを成果物とし、本番のWeb・API・DBはDigestで固定する。ECR公開は廃止する。
- CaddyでHTTPSを終端し、Webのみ公開する。API・DBのポートは外部公開しない。
- Terraformはインフラのライフサイクル、Composeはアプリケーションのライフサイクルを管理する。
- GitHub ActionsからOIDCでAWSに認証し、SSM経由でデプロイする。SSHの外部公開は行わない。IaCリポジトリのproduction Environmentとmainに限定し、デプロイ専用Roleは本番EC2へのRun Commandに限定する。Terraform実行権限とは分離する。GitHub OIDC Providerはアカウント共通の前提リソースとして参照し、プロジェクトのStateでは管理しない。人間のTerraform操作はIAM Identity Centerの短期認証を使用する。
- DBは参照用データセットを含むPostgreSQLイメージとして配布する。永続的な業務データを持たず、更新時はseedから再構築する。DB専用永続ボリューム・RDS・マイグレーションを前提としない。PostgreSQLの実行時データ領域は書き込み可能とし、初期化時に旧データを誤って再利用しない。
- 既存アプリケーションテストの期待値はインフラ移行の都合で変更しない。

## ホスト構成管理

EC2は交換可能な実行基盤として扱う。Terraformでインフラ、cloud-initで初期構成、Docker Composeでコンテナ構成、SSMとShell Scriptでデプロイ・検証・ロールバックを管理する。Ansible、Chef、Puppet等は導入しない。Packerは当面不要。手動設定変更は原則避け、必要な変更はコードに反映する。ホスト交換による停止と復旧手順を考慮し、OSセキュリティ更新は定期適用または更新済みAMIによる再構築で対応する。

## AWSリソース

採用: VPC、Public Subnet、Internet Gateway、EC2、EBS、Security Group、IAM、SSM、Elastic IP、Route 53（既存公開Hosted Zone）、S3（Terraform State）。S3はバージョニング・暗号化・公開ブロック・ネイティブState Lockを利用する。既存公開Hosted ZoneにAレコードを定義する。

不採用: Private Subnet、ALB、NAT Gateway、VPC Endpoint、ECS、Kubernetes、ECR、Cloud Map、ACM、RDS。

## 未確定事項

- EC2のCPUアーキテクチャ・サイズ、OS、ディスク容量、リージョン、料金。既存イメージの対応状況と実測を踏まえて確定する。
- Hosted Zone ID、同名DNSレコードの有無、停止済みリソースの不要な課金。
- GHCRパッケージの公開範囲・認証、実行時Secrets管理。
- Stateの具体的な構成、権限、バックアップ。
- デプロイ中の停止許容時間、DB初期化時間、障害復旧手順。

単一ホストのためホスト障害時にはサービスが停止する。再構築可能性を優先し、無停止・高可用性は現時点では要求しない。

## 新規構築

既存サービスの移行を前提としない。現時点で存在しない要件のための実装は行わない。旧CDKはGit履歴に保存する。AWS上の旧リソースを自動削除せず、競合や不要な課金のみ確認する。apply・destroyには明示的な承認が必要。
