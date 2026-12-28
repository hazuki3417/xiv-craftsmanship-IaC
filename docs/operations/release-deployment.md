# リリース・本番デプロイ手順書

対象: XIV Craftsmanship の既存本番環境。確認日: 2026-12-11。

本書は全リポジトリを横断する日常運用の入口。AIなしで実施できるよう、GitHubの画面操作を中心に記載する。初回インフラ構築・障害調査の詳細は既存の各手順書を参照する。

## 1. 全体像

リリースは成果物の公開、デプロイはAWS上の実行環境の更新。前者だけでは本番は更新されない。

```mermaid
flowchart TD
    subgraph Repositories["対象リポジトリ（変更があるもののみ）"]
        DB["DB"]
        API["API"]
        WEB["Web"]
        IAC["IaC"]
    end
    DB --> P
    API --> P
    WEB --> P
    IAC --> P
    P["Prepare Release / develop"] --> Q["Quality Gate・昇格PR作成"]
    Q --> R["人間によるレビュー・承認"]
    R --> M["Merge commit / develop → main"]
    M --> L["Release / main・同一version"]
    L --> G["Git Tag・GitHub Release"]
    L --> H["GHCRイメージ公開（DB・API・Webのみ）"]
    G --> S["mainの履歴をdevelopへ同期"]
    G --> D["本番対象を確定"]
    H --> D
    C["承認済みCaddy Digest・未変更イメージのDigest"] --> D
    D --> A["本番操作の明示的承認"]
    A --> CD["CD / Production Deployment / main"]
    CD --> EC["AWS OIDC・SSM・EC2 Compose更新"]
    EC --> T["外形Health Check・実機確認"]
```

| 対象 | リリース準備 | 正式リリース | 成果物 |
| --- | --- | --- | --- |
| DB | [Prepare Release](https://github.com/hazuki3417/xiv-craftsmanship-db/actions/workflows/prepare-release.yml) | [Release](https://github.com/hazuki3417/xiv-craftsmanship-db/actions/workflows/release.yml) | Git Tag、GitHub Release、GHCR |
| API | [Prepare Release](https://github.com/hazuki3417/xiv-craftsmanship-api/actions/workflows/prepare-release.yml) | [Release](https://github.com/hazuki3417/xiv-craftsmanship-api/actions/workflows/release.yml) | 同上 |
| Web | [Prepare Release](https://github.com/hazuki3417/xiv-craftsmanship-web/actions/workflows/prepare-release.yml) | [Release](https://github.com/hazuki3417/xiv-craftsmanship-web/actions/workflows/release.yml) | 同上 |
| IaC | [Prepare Release](../../.github/workflows/prepare-release.yml) ([実行画面](https://github.com/hazuki3417/xiv-craftsmanship-IaC/actions/workflows/prepare-release.yml)) | [Release実行画面](https://github.com/hazuki3417/xiv-craftsmanship-IaC/actions/workflows/release.yml) | Git Tag、GitHub Release |

変更のあるリポジトリのみリリースする。バージョンは独立管理。複数のアプリ変更時は互換性を確認し、DB → API → Webを順序の目安とする（ワークフローによる強制ではない）。IaCのデプロイ関連変更はCD前にリリースする。通常のアプリ更新にTerraform applyは不要。

## 2. 各リポジトリのリリース（共通）

### 2.1 事前確認

- [ ] 対象変更がdevelopへマージ済み。必要なCI・レビュー・依存コンポーネントとの互換性を確認済み。
- [ ] default branchのdevelopにPrepare ReleaseとReleaseが存在する。
- [ ] developがmainより先行し、main固有の未取り込みコミットがない（ahead > 0、behind = 0）。
- [ ] develop → mainの昇格PRが開いていない。
- [ ] 新versionのGit Tag・Releaseが未作成。
- [ ] ActionsのPR作成が許可されている。自動生成PRのCIに承認が必要なら内容を確認して承認する。

versionは先頭v付きのvMAJOR.MINOR.PATCH（先頭ゼロなし）。破壊的変更はmajor、互換性のある機能追加はminor、修正はpatchを目安とする。

### 2.2 Prepare Release

1. 1章の対象リポジトリのPrepare Release実行画面を開く。
2. Run workflowをクリックし、Branch / Use workflow fromで **develop** を選択。
3. versionに新しい値（例: v1.0.1）を入力してRun workflow。
4. 実行結果のSuccess、Validate release request、Verify develop、Create promotion pull requestを確認。
5. Summaryの昇格PRリンクを開く。PR名は「Release vX.Y.Z: developをmainへ昇格」。

### 2.3 昇格PRのレビュー・マージ

1. baseがmain、headがdevelopであることを確認。
2. PR本文のVersion、Validated develop commit、Base main commit、Validation runを確認。検証済みSHAと現在のPR head SHAを照合する。
3. 差分・CI・承認要件を確認。headが変わった場合はPRを閉じ、Prepare Releaseを再実行する。baseが変わった場合も再検証する。
4. **Create a merge commit** でマージする。Squash / Rebaseは使用しない。
5. マージ後のmain SHAを記録する。

### 2.4 Release

1. 1章のRelease実行画面を開き、Run workflowをクリック。
2. Branchは **main**、versionはPrepare Releaseと同じ値を指定して実行。
3. ワークフロー全体のSuccessを確認する。
4. 対象Releaseを開き、Git Tagの参照先、Source-SHA、リリース時のmain SHAの一致を確認。
5. DB/API/WebではImage（sha256 Digest）とVersion-tagを確認。SHAタグ・versionタグが同じDigestを参照すること、latest更新まで成功したことを確認する。IaCにはイメージ公開がない。
6. version、Release URL、Source-SHA、Digest（アプリのみ）を記録。

Release一覧: [DB](https://github.com/hazuki3417/xiv-craftsmanship-db/releases) / [API](https://github.com/hazuki3417/xiv-craftsmanship-api/releases) / [Web](https://github.com/hazuki3417/xiv-craftsmanship-web/releases) / [IaC](https://github.com/hazuki3417/xiv-craftsmanship-IaC/releases)。

CI / GHCR Imagesはdevelop用の手動公開・PRビルド検証であり、正式Releaseの代替ではない。通常は手動タグpushやDocker pushも不要。

### 2.5 mainからdevelopへの履歴同期

昇格時に作られるmerge commitがmain固有になるため、次回Prepare Releaseの前に同期する。リリース直後の実施を推奨する。

```mermaid
flowchart TD
    A["Release成功"] --> B{"main → developのPRを作成可能か"}
    B -->|可能| C["PR作成・CI確認・承認"]
    B -->|不可| D["履歴同期専用ブランチを検討"]
    D --> E{"専用ブランチからPRを作成可能か"}
    E -->|可能| C
    E -->|不可| F["管理者が同期方法を判断"]
    C --> G["Merge commitで同期"]
    F --> H["承認済みの方法で同期"]
    G --> I["mainがdevelopの祖先か確認"]
    H --> I
```

GitHubのPull requests → New pull request → base: develop、compare: main。差分がなくPRを作れない場合は、作業ツリーがcleanであることを確認し、専用ブランチを作成する例を以下に示す。競合は既存developの変更を失わないよう解消する。

```sh
git fetch origin
git switch -c chore/sync-main-vX.Y.Z origin/develop
git merge --no-ff origin/main
git push -u origin HEAD
```

専用ブランチ → developのPRをレビューしてmerge commitでマージする。PRを作れない場合は管理者の判断を仰ぐ。無断の直接push・強制push・保護ルールの変更は行わない。

```sh
git fetch origin
git merge-base --is-ancestor origin/main origin/develop && echo 'main is ancestor'
git rev-list --left-right --count origin/main...origin/develop
```

祖先判定成功、最後の出力の左側が0であることを確認。次回リリースにはdevelop固有コミットも必要。

## 3. 本番デプロイ前の準備

### 3.1 Digestの取得

Web/API/DBの正式Release本文にある Image: ghcr.io/...@sha256:... の @ より後ろ（sha256:付き64桁の16進文字列）をコピーする。versionタグ、Git commit SHA、イメージ名全体は入力しない。

変更しないイメージは直前の成功CDの入力値・ログから再利用する。CaddyはDocker Hub公式 docker.io/library/caddy の承認済みDigestを使用。Caddy変更時は採用する公式タグを決め、Docker Buildxが使える端末で確認する（以下の2-alpineは例であり、本番採用の保証ではない）。

```sh
docker buildx imagetools inspect docker.io/library/caddy:2-alpine
```

最上位Digestとlinux/amd64対応を確認する。必要に応じて他の3イメージも確認する。タグは可変のため本番ではDigest固定とする。

### 3.2 実行前チェック

- [ ] 直前の成功CDの4 DigestとIaC SHAを保存した。
- [ ] 今回の4イメージの組み合わせの互換性・必要な結合テストを確認した。
- [ ] IaC mainが承認済み正式ReleaseのSHAと一致することを確認した（CDはmainのコードを使用）。
- [ ] production Environmentのmain制限・利用可能な承認ルールを確認した。
- [ ] Environment Variables: AWS_REGION、AWS_ROLE_ARN、EC2_INSTANCE_ID、DOMAIN_NAMEが正しい。
- [ ] 他の本番操作が実行中でない。前回失敗・キャンセルの場合はSSMの終了・復旧状態を確認した。
- [ ] 一時停止の影響を確認し、本番操作を明示的に承認した。

通常更新ではEnvironment VariablesやAWS認証設定の変更は不要。長期アクセスキーやDBパスワードをGitHubに登録しない。

## 4. AWS本番デプロイ

1. [CD / Production Deployment](https://github.com/hazuki3417/xiv-craftsmanship-IaC/actions/workflows/production-deployment.yml) を開く。
2. Run workflowをクリックし、以下を入力する。

| 入力欄 | 値 |
| --- | --- |
| Branch | main |
| operation | deploy |
| web_digest | Webのsha256:付きDigest |
| api_digest | APIのsha256:付きDigest |
| db_digest | DBのsha256:付きDigest |
| caddy_digest | Caddyのsha256:付きDigest |

3. 入力値をリリース記録と照合してRun workflow。Environment承認が表示されれば内容を確認して承認する。
4. deployジョブの全ステップがSuccessになることを確認する。
5. SummaryのOperation、Release ID、SSM command ID、Actions URLを記録する。

```mermaid
sequenceDiagram
    actor O as 運用者
    participant G as GitHub Actions
    participant A as AWS STS
    participant S as SSM Run Command
    participant E as EC2 / Docker Compose
    O->>G: main / deploy / 4 Digest
    G->>G: Prepare release request
    G->>A: Authenticate to AWS (OIDC)
    A-->>G: 短期認証情報
    G->>S: Send production command
    S->>E: 承認済みスクリプト・設定を転送し実行
    E->>E: 新イメージpull
    E->>E: 既存サービス停止・DB再初期化
    E->>E: Compose起動・healthy待機・TLS確認
    E-->>S: 処理結果
    G->>S: Wait for command result
    S-->>G: 実行結果
    G-->>O: Success / Failure・command ID
    O->>O: 外部からの動作確認
```

DBはseedから再生成する。Caddyの証明書用名前付きボリュームは保持する。更新中は一時停止が生じ得る。失敗時は最後の成功リリースへの自動復旧を試みるが、復旧できてもCDは失敗として終了する。

公開停止中のdeployではDB・API・Webのみが起動され、HTTPS確認は行われない。修正版のデプロイ後も公開は再開されない。再開は別途承認後にresumeを実行する。操作手順は[Runbookの公開停止と再開](runbook.md#公開停止と再開)を参照。

## 5. デプロイ後の確認

公開停止中は外部HTTP・HTTPS接続不可と内部サービスの状態を確認する。以下の公開後の確認はresumeの成功後に実施する。

- [ ] [Ops / Production Health Check](https://github.com/hazuki3417/xiv-craftsmanship-IaC/actions/workflows/production-monitor.yml) を手動実行し成功を確認（リポジトリVariable PRODUCTION_MONITOR_DOMAIN が必要）。公開DNS、TLS、HTTPS GET / のHTTP 200を確認する。
- [ ] https://xiv-craftsmanship.com/ をPC・モバイルで開く。
- [ ] 変更内容に応じ、製作対象検索・追加、数量変更、必要素材/BOM、調達・製作画面、保存・復元など主要操作を確認する。
- [ ] デプロイ記録に結果を追記する。

Actions成功やトップページのHTTP 200だけで全機能の正常性を保証できるわけではない。

## 6. 失敗時の対応

### 6.1 リリース失敗

| 状況 | 対応 |
| --- | --- |
| Prepare Release失敗 | ログを確認し、履歴同期、version重複、既存PR、Quality Gate等の原因を解消して再実行 |
| 昇格PRのhead変更 | PRを閉じ、Prepare Releaseを再実行 |
| Release失敗 | 対象main SHA、タグ、Release、GHCR DigestとOCI metadataの整合性を確認。同一SHA/versionで再開条件を満たす場合のみ再実行 |
| 既存versionと不一致、より新しい正式Releaseが存在 | 停止して調査。既存タグ・Releaseを上書きしない |

### 6.2 デプロイ失敗・復旧

```mermaid
flowchart TD
    A["CD失敗・キャンセル・タイムアウト"] --> B["SSM command IDで実行状態を確認"]
    B --> C{"EC2側処理が終了したか"}
    C -->|いいえ・不明| D["再実行せず状態確認・調査"]
    C -->|はい| E{"pendingが残っているか"}
    E -->|はい| F["原因調査・承認後 recover"]
    E -->|いいえ| G{"最後の成功リリースへ復旧済みか"}
    G -->|はい| H["外形・主要機能確認"]
    G -->|いいえ・不明| I["Runbookに従い調査・復旧判断"]
    F --> J["復旧結果を確認"]
    H --> K["原因修正後に承認済みの新規deploy"]
    L["CD成功後に新リリースの不具合を発見"] --> M["直前リリースの有無を確認・承認"]
    M --> N["rollback"]
    N --> J
```

| operation | 使用条件 | Digest欄 |
| --- | --- | --- |
| deploy | 承認済みの新しい組み合わせを起動する | 4つすべて入力 |
| rollback | 現行リリースから直前のリリースに戻す（直前が存在し、pendingなし） | 全欄空欄 |
| recover | 中断等でpendingが残り、実行中SSMがないことを確認して最後の確定リリースへ復旧する | 全欄空欄 |
| suspend | 確定リリースのCaddyを停止して公開を中断する（pendingなし） | 全欄空欄 |
| resume | 確定リリースのCaddyを起動して公開を再開する（pendingなし） | 全欄空欄 |

いずれもCDの最新mainから明示的承認後に実行する。復旧後も公開状態に応じた外部確認が必要。公開停止中のrollback/recoverは公開を再開しない。初回など直前リリースがなければrollbackできない。復旧に失敗した場合は操作を繰り返さず調査する。

SSMの確認: AWS Console → Systems Manager → Run Command → Command historyで対象command IDを検索。ActionsをキャンセルしてもEC2上の処理が停止する保証はない。適切なSSM参照権限のあるAWSプロファイルが利用できる場合は次でも確認できる（PROFILE、REGION、COMMAND_ID、INSTANCE_IDは実際の値に設定）。

```sh
aws ssm get-command-invocation \
  --profile "$PROFILE" --region "$REGION" \
  --command-id "$COMMAND_ID" --instance-id "$INSTANCE_ID" \
  --query '{Status:Status,StatusDetails:StatusDetails,ResponseCode:ResponseCode}'
```

SSM/Dockerログは秘密が混入し得るため公開しない。docker compose down -v、docker system prune -a、docker volume pruneは使用しない。詳細は[運用・障害復旧 Runbook](runbook.md)を参照。

## 7. Terraformによるインフラ変更（別操作）

通常のアプリ更新では実行しない。AWSリソース変更やEC2再構築時のみ、承認済みIaCリビジョンを使用する。

1. [AWSアクセス手順](aws-access.md)に従い、対象アカウント、リージョン、権限、SSO認証主体を確認。
2. [Production README](../../terraform/production/README.md)に従い、既存backend設定・tfvars・Stateを確認し、Stateバックアップを取得する。
3. 保存したplanをレビューし、明示的承認後にapplyする。State・Plan・認証情報はGitに登録しない。
4. EC2交換時はcloud-init、Docker、SSM、EIP/DNSを確認。production EnvironmentのEC2_INSTANCE_ID等を更新する。
5. 承認済み4 Digestで4章のデプロイを実行し、5章で外部確認する。

既存環境にBootstrapを再適用することは通常不要。初回構築は[Bootstrap README](../../terraform/bootstrap/README.md)およびProduction READMEを参照する。

## 8. 本番デプロイ成功実績（2026-12-11）

[成功したCD](https://github.com/hazuki3417/xiv-craftsmanship-IaC/actions/runs/48739226371): 16:47:23〜16:50:37 JST、main、1回目成功。ユーザーによるブラウザ表示・動作確認済み。当時の値であり、次回は対象Releaseを再確認すること。

| 対象 | version / 参照 |
| --- | --- |
| Web | [v1.0.0](https://github.com/hazuki3417/xiv-craftsmanship-web/releases/tag/v1.0.0) |
| API | [v1.0.0](https://github.com/hazuki3417/xiv-craftsmanship-api/releases/tag/v1.0.0) |
| DB | [v1.0.0](https://github.com/hazuki3417/xiv-craftsmanship-db/releases/tag/v1.0.0) |
| IaC | [v1.0.2](https://github.com/hazuki3417/xiv-craftsmanship-IaC/releases/tag/v1.0.2) / f3855399b0c27fbfa7ebc9631ea5f756a40fff36 |
| Caddy | 公式イメージDigest固定（元タグ未確認） |

```text
web_digest=sha256:b24a0e5b23d440c29e131f013757a935e8a8c13e2ccc5fd03dda2321d1a3759a
api_digest=sha256:a404a2a7e2a45c7d70bf2302e585d2edefe282259b341a05afd9360c9b5a7fb2
db_digest=sha256:95459551d01a37fb8b956b6b754ddfc742e4f5a8fdf2342e7686e78450df87a8
caddy_digest=sha256:003a97808e781aa9f7e75cc2f43d34d461099031faf5e20faefb9f61126836f0
```

## 9. リリース・デプロイ記録テンプレート

```text
実施日時 / 実施者:
変更概要 / PR:
Web version / Release URL / Source-SHA / Digest:
API version / Release URL / Source-SHA / Digest:
DB version / Release URL / Source-SHA / Digest:
IaC version / commit SHA:
Caddy Digest:
互換性・テスト確認:
本番操作承認:
CD Actions URL / Release ID / SSM command ID:
CD結果:
外形Health Check / PC・モバイル確認:
備考・復旧対応:
```

## 10. 参照・確認範囲

- 個別リリース手順: [DB](https://github.com/hazuki3417/xiv-craftsmanship-db/blob/main/docs/release.md) / [API](https://github.com/hazuki3417/xiv-craftsmanship-api/blob/main/docs/release.md) / [Web](https://github.com/hazuki3417/xiv-craftsmanship-web/blob/main/docs/release.md) / [IaC](../release.md)
- [Deployment README](../../deployment/README.md)
- [本番運用Runbook](runbook.md)
- [AWSアクセス手順](aws-access.md)
- [Terraform Production README](../../terraform/production/README.md)

本書は4リポジトリのmainのワークフロー、既存文書、正式Release情報、成功CDログを根拠とする。AWS実設定・GitHub Environment保護設定の現物、rollback/recoverや部分失敗からの再開の実環境検証結果は未確認。リリース順序の目安、スモークテスト項目、記録テンプレートは運用上の提案。実装変更時はワークフローを正として本書も更新する。
