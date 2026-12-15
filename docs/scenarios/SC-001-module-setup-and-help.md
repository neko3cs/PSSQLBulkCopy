# SC-001: PowerShell モジュールの導入とヘルプ参照

## ステータス（Status）

Active

## 概要

利用者が PowerShell 環境（Windows PowerShell 5.1 または PowerShell 7 以降）へ `PSSQLBulkCopy` モジュールを導入し、公開コマンドレット `Invoke-SqlBulkCopy` とそのヘルプを確認できる状態にする。

- **開始条件**: 利用者の端末に Windows PowerShell 5.1 または PowerShell 7 以降がインストールされていること。
- **完了時の状態**: モジュールがインポートされ、`Invoke-SqlBulkCopy` のみが公開コマンドレットとして利用可能であり、`Get-Help` でパラメーター説明を参照できる。

## 手順

1. 利用者が PowerShell Gallery から `Install-Module -Name PSSQLBulkCopy` でモジュールをインストールする（ローカル検証時はビルド成果物のマニフェストを指定してインポートする）。
2. 利用者が `Import-Module PSSQLBulkCopy` でモジュールをインポートする。
3. 利用者が `Get-Command -Module PSSQLBulkCopy` で公開コマンドレットを確認する。
4. 利用者が `Get-Help Invoke-SqlBulkCopy -Full` でコマンドレットおよび各パラメーターのヘルプを参照する。

## 合格条件（Given-When-Then）

```gherkin
Scenario: モジュールをインポートして公開コマンドレットとヘルプを確認する
  Given PSSQLBulkCopy モジュールが配置されている
  When モジュールをインポートし Get-Command と Get-Help を実行する
  Then 公開されるコマンドは Invoke-SqlBulkCopy のみであり不要な関数やエイリアスは公開されない
  And Get-Help Invoke-SqlBulkCopy でコマンドレット概要と各パラメーターの説明が表示される
```

## 関連する機能要件・受け入れ基準

- [requirements.md FR-1: PowerShell モジュールとしての導入とヘルプ参照](../requirements.md#fr-1-powershell-モジュールとしての導入とヘルプ参照)
