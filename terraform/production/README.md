# Production

本番インフラ専用root module。現在はProviderとS3 backendのみ定義し、AWSリソースは未定義。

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
