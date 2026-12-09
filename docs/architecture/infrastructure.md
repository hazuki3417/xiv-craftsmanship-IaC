# インフラ基本設計

## 合意済み方針

- AWS、Terraform、単一EC2上のDocker Composeを採用する。
- 常設環境は本番のみ。ローカル・CIの3層Smoke TestとブラウザE2Eで結合検証する。
- GHCRへ公開するイメージを成果物とし、本番のWeb・API・DBはDigestで固定する。ECR公開は廃止する。
- CaddyでHTTPSを終端し、Webのみ公開する。API・DBのポートは外部公開しない。
- Terraformはインフラのライフサイクル、Composeはアプリケーションのライフサイクルを管理する。
- GitHub ActionsからOIDCでAWSに認証し、SSM経由でデプロイする。SSHの外部公開は行わない。
- DBは参照用データセットを含むPostgreSQLイメージとして配布する。永続的な業務データを持たず、更新時はseedから再構築する。DB専用永続ボリューム・RDS・マイグレーションを前提としない。PostgreSQLの実行時データ領域は書き込み可能とし、初期化時に旧データを誤って再利用しない。
- 既存アプリケーションテストの期待値はインフラ移行の都合で変更しない。

## AWSリソース

採用: VPC、Public Subnet、Internet Gateway、EC2、EBS、Security Group、IAM、SSM。

採用候補: Elastic IP、Route 53、S3（Terraform State）。S3はバージョニング・暗号化・公開ブロック・ネイティブState Lockを想定する。

不採用: Private Subnet、ALB、NAT Gateway、VPC Endpoint、ECS、Kubernetes、ECR、Cloud Map、ACM、RDS。

## 未確定事項

- EC2のCPUアーキテクチャ・サイズ、OS、ディスク容量、リージョン、料金。既存イメージの対応状況と実測を踏まえて確定する。
- DNSの現状と管理方法、既存AWSリソースの移行・廃止手順。
- GHCRパッケージの公開範囲・認証、実行時Secrets管理。
- Stateの具体的な構成、権限、バックアップ。
- デプロイ中の停止許容時間、DB初期化時間、障害復旧手順。

単一ホストのためホスト障害時にはサービスが停止する。再構築可能性を優先し、無停止・高可用性は現時点では要求しない。

## 旧CDKからの移行

旧CDKコードはGit履歴に保存される。Terraformへのコード移行は既存CloudFormationスタックやAWSリソースの削除・変更を伴わない。実際のAWS環境を棚卸しし、既存リソースの維持・import・廃止を個別に判断する。承認なしにapply、destroy、DNS切り替えを実行しない。
