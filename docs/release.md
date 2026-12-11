# リリース手順

IaCのリリースはGit Tag・GitHub Releaseの作成までとし、AWSインフラのApplyやアプリケーションデプロイは別途承認・実行する。Web・API・DBとは独立したバージョンを管理する。

## 事前確認

- default branchはdevelop。Prepare ReleaseとReleaseのworkflowがdefault branchに存在することを確認する。初回でも存在すれば手動の昇格PR作成は不要。
- GitHub ActionsのPR作成が許可されていることを確認する。自動作成されたPRのCIに承認が必要な場合は内容を確認して承認する。
- developが最新で、mainに対して先行し遅延していないこと（ahead_by > 0、behind_by == 0）を確認する。遅延があれば下記の履歴同期を先に実施する。
- 昇格PRが開いていないこと、指定versionのGit Tag・Releaseが未作成であることを確認する。

## 正式リリース

1. [Prepare Release](https://github.com/hazuki3417/xiv-craftsmanship-IaC/actions/workflows/prepare-release.yml) をdevelopで手動実行し、vMAJOR.MINOR.PATCHを指定する。
2. Quality Gateの成功とJob Summaryの昇格PRリンクを確認する。PR本文の検証済みSHA、PRのhead SHA、CI結果を照合し、承認後にdevelop→mainをmerge commitでマージする。headが変わった場合はPRを閉じ、再準備する。
3. [Release](https://github.com/hazuki3417/xiv-craftsmanship-IaC/actions/workflows/release.yml) をmainから同じversionで手動実行する（main HEADへの同形式タグpushも可）。
4. Workflowの成功、Git Tagの参照先とmain HEAD、GitHub Release本文のソースSHAを確認する。
5. 下記の履歴同期を行う。AWSデプロイは別操作。

## mainからdevelopへの履歴同期

昇格PRをmerge commitでマージするとmain固有のコミットが増えるため、次回Prepare Releaseの前にmainをdevelopへ取り込む。Squash MergeやRebase Mergeは履歴の同期にならないため使用しない。

main→developのPRを作成可能なら、差分・CIを確認し、承認後にmerge commitでマージする。コード差分がなくGitHubでPRを作成できない場合は、ローカルの専用ブランチでマージコミットを作成するか、管理者が履歴のみの同期方法を承認する。直接pushや保護ルールの変更を無断で行わない。競合がある場合は内容を確認し、既存developの変更を失わないよう解消する。同期後にmainがdevelopの祖先であることを確認する。

```sh
git fetch origin
git merge-base --is-ancestor origin/main origin/develop
git rev-list --left-right --count origin/main...origin/develop
```

merge-base --is-ancestor の終了コードが0で、最後の出力の左側（main固有コミット数）が0であることを確認する。次回リリースにはdevelop固有のコミットも必要。

## 再実行

main HEADと対象SHAが同一で、既存Git Tag・Releaseのメタデータが一致する場合のみ再開可能。不一致、古いmain、より新しい正式Releaseが存在する場合は停止する。既存タグやReleaseを上書きしない。初回v1.0.0の正常系は確認済み。部分失敗からの再開は実環境では未検証。
