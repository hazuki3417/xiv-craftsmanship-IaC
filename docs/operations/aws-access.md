# AWSアクセス・Terraform実行権限

## 認証の準備

AWSアカウントへのアクセスにはIAM Identity CenterのOrganization instanceを利用する。既存インスタンスがあれば再利用し、未設定の場合はアカウント管理者がAWS OrganizationsとIdentity Centerを準備する。Identity Centerのリージョンは既存設定に合わせる。ユーザーは個人単位、グループはプロジェクト単位、Permission Setは作業単位とする。MFAを有効にし、長期アクセスキーを新規発行しない。

グループは `xiv-craftsmanship-developers`、参照用Permission Setは `XIVCraftsmanshipDiscovery`（セッション1時間）とする。対象AWSアカウントにグループとPermission Setを割り当てる。BootstrapとProductionの構築用Permission Setは別途承認を得て割り当て、不要になったら解除する。Terraform実行者自身のPermission SetやSSO Roleはこのプロジェクトで管理しない。

DevboxでAWS CLI v2（2.36.31）とTerraform（1.10.5）を使用する。devbox.jsonとdevbox.lockでバージョンおよびnixpkgs参照を固定する。WSL2（x86_64 Linux）、Devbox 0.18.4でバージョン・SSO認証・EC2参照操作を確認済み。他のOS/アーキテクチャは実行未検証であり、AWS CLIのlockfileにはx86_64-darwinのエントリがない。依存更新時はlockfileを再生成・レビューし、認証と参照操作を再検証する。

```sh
devbox shell
aws --version
terraform version
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_DEFAULT_PROFILE
aws configure sso --profile xiv-craftsmanship-discovery
aws sso login --profile xiv-craftsmanship-discovery
export AWS_PROFILE=xiv-craftsmanship-discovery
aws sts get-caller-identity
```

SSO session名は personal-development、SSO start URLとSSO regionはIdentity Centerの設定、対象アカウントとRoleは割り当て済みのもの、デフォルトの操作リージョンは ap-northeast-1 とする。ARNが AWSReservedSSO_XIVCraftsmanshipDiscovery_ のassumed-roleであることと対象アカウントを確認する。認証キャッシュ、アクセスキー、State、PlanをGitへ登録しない。

## 参照用Permission Set

以下の操作を許可する。参照範囲はアカウント内のリソース一覧にも及ぶため、完全なプロジェクト隔離ではない。SSMの取得権限は公開Ubuntu AMIパラメータだけに限定する。

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ec2:Describe*",
        "s3:ListAllMyBuckets",
        "route53:ListHostedZones",
        "route53:GetHostedZone",
        "route53:ListResourceRecordSets",
        "iam:ListOpenIDConnectProviders",
        "iam:GetOpenIDConnectProvider",
        "iam:ListRoles",
        "iam:GetRole",
        "iam:ListInstanceProfiles",
        "iam:GetInstanceProfile",
        "servicequotas:GetServiceQuota",
        "servicequotas:ListServiceQuotas"
      ],
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": "ssm:GetParameter",
      "Resource": "arn:aws:ssm:ap-northeast-1::parameter/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
    }
  ]
}
```

## 構築用権限の設計・承認

以下は権限設計の要件であり、検証済みの実行ポリシーではない。アカウント管理者が実際のバケット名、Hosted Zone ID、アカウントIDを用いてポリシーを確定し、IAM Access Analyzer等で検証し、Planで不足権限を確認する。AdministratorAccessやIAMFullAccessを安易に付与しない。

| Permission Set | 許可範囲 |
| --- | --- |
| XIVCraftsmanshipTerraformBootstrap | 指定Stateバケットの作成、参照、バージョニング、暗号化、公開ブロック、所有権、バケットポリシー、タグの設定。削除は通常運用では許可しない。 |
| XIVCraftsmanshipTerraformProduction | StateバケットのListBucket（対象prefix）、production/terraform.tfstateのGetObject/PutObject、production/terraform.tfstate.tflockのGetObject/PutObject/DeleteObject。EC2/VPC/EBS/EIPの構築・管理、既存Hosted Zoneの対象Aレコード操作、既存OIDC Provider参照、専用Role・Instance Profileの管理。 |

ProductionのEC2操作は東京リージョンとプロジェクトタグで制約できる操作を限定する。作成時タグ、タグ変更、関連リソースの操作、タグ条件非対応APIを個別に評価する。Route 53の変更は対象Hosted Zone、正規化レコード名、Aタイプに限定する。IAMは専用Role/Instance ProfileのARNに限定し、PassRoleはEC2用Roleとec2.amazonaws.comに限定する。EC2 Roleへの管理ポリシー添付はAmazonSSMManagedInstanceCoreに限定する。Deployment Roleのインラインポリシーや信頼ポリシー変更は権限昇格の経路となるため、名前制約だけで安全とは判断しない。権限境界等をアカウント管理者と検討し、必要ならTerraformのRole定義も変更する。共有OIDC Providerの作成・変更・削除権限は付与しない。

実行プロファイルは xiv-craftsmanship-bootstrap / xiv-craftsmanship-production とし、作業直前にSSOログインとSTSによる認証主体確認を行う。各rootのREADMEに従い、保存したPlanのレビューと明示的な承認後にのみApplyする。AWS料金、DNS委任、AMI詳細、Instance Profile競合、既存Stateの有無は初回構築前に確認する。既存リソースは無断で変更・import・削除しない。
