# Production

本番インフラ専用root module。Provider、S3 backend、単一AZのIPv4ネットワークを定義する。EC2・IAM・DNSは後続工程。

## ネットワーク

専用VPC（10.42.0.0/16）、Public Subnet（10.42.1.0/24、ap-northeast-1a）、Internet Gateway、専用Route Tableを定義する。CIDR・AZ・リージョンは変数で変更可能。リージョンを変更する際はAZも合わせて変更する。既存ネットワークとのCIDR重複や対象AZの利用可否はapply前に確認する。

EC2用Security GroupはIPv4のTCP 80/443のみ受信を許可する。SSH・Web内部ポート・API・DBの受信ルールは定義しない。外向き通信はSSM、GHCR、OS更新等のため許可する。Public Subnetの自動Public IP割当は無効とし、EC2側で明示的に公開IPを確保する。NAT Gateway、IPv6、Private Subnetは定義しない。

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
