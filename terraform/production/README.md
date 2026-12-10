# Production

本番インフラ専用root module。Provider、S3 backend、単一AZのIPv4ネットワークを定義する。単一EC2、EBS、SSM接続用IAMを定義する。Elastic IPと既存Hosted Zone向けDNSレコードを定義する。既存GitHub OIDC Providerを参照し、デプロイ専用IAM Roleを定義する。

## ネットワーク

専用VPC（10.42.0.0/16）、Public Subnet（10.42.1.0/24、ap-northeast-1a）、Internet Gateway、専用Route Tableを定義する。CIDR・AZ・リージョンは変数で変更可能。リージョンを変更する際はAZも合わせて変更する。既存ネットワークとのCIDR重複や対象AZの利用可否はapply前に確認する。

EC2用Security GroupはIPv4のTCP 80/443のみ受信を許可する。SSH・Web内部ポート・API・DBの受信ルールは定義しない。外向き通信はSSM、GHCR、OS更新等のため許可する。Public Subnetの自動Public IP割当は無効とし、EC2側で明示的に公開IPを確保する。NAT Gateway、IPv6、Private Subnetは定義しない。

## コンピューティング

Ubuntu 24.04 LTS amd64、t3.medium（2 vCPU / 4 GiB）、暗号化gp3 30 GiBを暫定採用。初回apply前に対象AZでの提供状況、DB初期化時のメモリ・ディスク使用量、費用を確認する。AMIはCanonicalの公開SSMパラメータで解決するが、計画外のEC2再作成を避けるため初回plan前に確認済みAMI IDをami_idで固定する運用を推奨する。AMI・user_data変更はEC2再作成を伴い得る。

初期化はcloud-initでSSM Agent、Docker Engine、Compose v2を導入する。Dockerのlocalログドライバでログの肥大化を抑制し、Docker/containerdをsystemdで自動起動する。アプリケーションの自動復旧は後続のCompose restart policyとリリース手順で実装する。GHCR認証情報やアプリケーションSecretsをuser_data/Stateに含めない。

SSH鍵を割り当てず、SSM用のAmazonSSMManagedInstanceCoreのみをEC2 Roleへ付与する。IMDSv2必須、hop limit 1。EBSはインスタンス終了時に削除されるため、ホストの再作成前にリリース・証明書・必要な認証情報の復旧方法を確認する。EC2作成時はcloud-initの外向き通信のため公開IPv4を割り当て、Elastic IP関連付け後は固定IPv4を使用する。関連付け時に通信が一時中断する可能性があるため初期化結果を確認する。

初回apply後にSSM経由で cloud-init status --wait、systemctl is-active docker、docker compose version を確認する。静的CIだけではOS初期化の成功を保証しない。

## 公開経路

新規本番環境として構築する。Elastic IPはEC2と独立して確保する。既存の公開Hosted Zone IDを route53_zone_id に指定し、AレコードをTerraformで管理する。Zoneの新規作成や既存レコードの自動上書きは行わない。

初回plan前にHosted Zone・ドメインの委任・同名レコードの有無を確認する。競合があれば別途解消する。停止済みの旧リソースによる不要な課金も確認する。planをレビューし、明示的な承認後にapplyする。デプロイ後はDNS・HTTPS・外部Smoke Testを確認する。

Elastic IP・公開IPv4の料金と割当上限は初回構築前に確認する。

## CD用認証・権限

GitHub ActionsはGitHub OIDCで短期認証情報を取得し、デプロイ専用Roleを引き受ける。信頼ポリシーはaud=sts.amazonaws.com、sub=repo:hazuki3417/xiv-craftsmanship-IaC:environment:productionの完全一致。Environment利用時のsubにはブランチが含まれないため、GitHub側のproduction Environmentでmainのみを許可することが必須。Environmentの作成・保護設定は初回デプロイ前に行い、利用可能な承認ルールも設定する。PR・developからの本番実行を許可しない。OIDCのカスタムsubject設定を使用する場合は信頼条件との一致を確認する。

RoleにはAWS-RunShellScriptと本番EC2 ARNに対するssm:SendCommand、結果確認のssm:GetCommandInvocationのみを付与する。GetCommandInvocationはリソース単位の制限に対応しないためResourceは*。他EC2へのSendCommand、Terraform State、IAM管理、EC2作成削除、Secrets取得の権限は付与しない。Run Commandはホスト上でroot権限相当の任意コマンドを実行できるため、production Environmentへのアクセスとmainの変更を厳格に管理する。

GitHub OIDC ProviderはAWSアカウント共通の前提リソースとし、Data Sourceで参照する。URLは https://token.actions.githubusercontent.com、Client IDには sts.amazonaws.com が必要。存在しない場合はアカウント管理者が別途作成し、確認後にplanする。このroot moduleではProviderを作成・変更・削除・importしない。既存Providerを利用する他プロジェクトに影響を与えない。過去にこのroot moduleでProviderを管理していたStateがある場合は、そのままapplyせず、Stateバックアップと管理移管の承認を先に行う。今回の初回構築には既存Production Stateがないことを確認する。

初回apply後、deployment_role_arn、instance_id、domain_nameとリージョンをGitHub production EnvironmentのVariablesへ登録する。EC2交換後はinstance_idも更新する。AWSの長期アクセスキーは登録しない。CD WorkflowとDBパスワードのホスト生成は実装済み。GHCR認証・Environmentの実設定は初回構築時に確認する。

Terraform実行者の認証・権限準備は [AWSアクセス手順](../../docs/operations/aws-access.md) を参照する。

## 静的検証（AWS認証不要）

```sh
terraform init -backend=false -input=false
terraform fmt -check
terraform validate
```

## リモートStateの初期化（Bootstrap完了後）

```sh
cp backend.example.hcl backend.local.hcl
# bucketとregionを実際の設定に変更
terraform init -reconfigure -backend-config=backend.local.hcl
```

State keyはproduction/terraform.tfstate、ロックはproduction/terraform.tfstate.tflock。既存ローカルStateがある場合は安易に-reconfigureせず、バックアップして移行方法を確認する。plan/applyは実リソース定義・権限整備後に実施する。
