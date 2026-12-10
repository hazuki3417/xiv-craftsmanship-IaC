# Bootstrap

State専用S3バケットを作成する独立したroot module。本番リソースは別Stateで管理する。

## 初回構築（承認後のみ）

既存AWSリソース、対象アカウント、バケット名を確認する。AWS認証は短期認証情報を利用する。初回はローカルStateを使用する。

```sh
cd terraform/bootstrap
cp terraform.example.tfvars terraform.tfvars
# terraform.tfvars のバケット名を変更
terraform init
terraform plan -out=bootstrap.tfplan
# planをレビューし、明示的な承認を取得した後のみ
terraform apply bootstrap.tfplan
terraform output -raw state_bucket_name
```

BootstrapのローカルStateは機密情報として暗号化された安全な保管先にバックアップし、紛失しないこと。Gitには登録しない。将来Bootstrap自身のStateをS3へ移行する場合は、別key（bootstrap/terraform.tfstate）を使い、backend追加後にterraform init -migrate-stateで明示的に移行する。移行前後にStateのバックアップと確認を行う。Bootstrapバケットは先に削除しない。

バケットはバージョニング、SSE-S3、公開ブロック、所有権強制、HTTPS必須、prevent_destroyを設定する。バケットの全バージョンを強制削除しない。

## 権限

Bootstrap実行者はバケット作成・設定変更権限を持つ必要がある。Productionの実行者には対象バケットのListBucket、StateオブジェクトのGetObject/PutObject、対応する.tflockのGetObject/PutObject/DeleteObjectを必要なkeyに限定して付与する。通常のProduction権限にStateバケット管理権限は含めない。認証と権限の準備は [AWSアクセス手順](../../docs/operations/aws-access.md) を参照する。

State Lockの強制解除は他の実行がないことを確認したうえでのみ実施する。
