# SC-001: PowerShell モジュールの導入とヘルプ参照

## ステータス（Status）

Active

## 概要

利用者が PowerShell 7.6 LTS 以上でモジュールを導入し、公開コマンドレットとヘルプを確認する。

- **開始条件**: 利用者が手動または自動でモジュールを実行する環境を準備できること。
- **完了時の状態**: モジュールがインポートされ、公開コマンドが `Invoke-SqlBulkCopy` のみであることを確認できる。ヘルプから CSV を SQL Server に一括登録する用途と、固有の7パラメーターに指定する内容が分かる。

## 業務フロー

```mermaid
flowchart TD
    A[README と実行環境を確認] --> B{PowerShell 7.6 以上か}
    B -->|いいえ| C[対応版を導入し、必要に応じて自動実行の起動先を変更]
    C --> B
    B -->|はい| D[PSSQLBulkCopy をインストール]
    D --> E[モジュールをインポート]
    E --> F[Get-Command で公開コマンドを確認]
    F --> G[Get-Help -Full でヘルプを参照]
    G --> H(["公開コマンドは Invoke-SqlBulkCopy のみ<br/>一括登録の用途と固有の7パラメーターの指定内容を確認済み"])
```

## 手順

1. README で最低バージョンを確認する。旧ホストで新版のマニフェストを読み込んで拒否された場合は、通知された必要バージョンを確認する。
2. 必要に応じて PowerShell 7.6 以上を導入し、バッチやタスクの起動先を `powershell.exe` から対応版の `pwsh.exe` に変更する。実行先でバージョンを確認する。

3. 利用者が PowerShell Gallery から `Install-Module -Name PSSQLBulkCopy` でモジュールをインストールする（ローカル検証時はビルド成果物のマニフェストを指定してインポートする）。
4. 利用者が `Import-Module PSSQLBulkCopy` でモジュールをインポートする。
5. 利用者が `Get-Command -Module PSSQLBulkCopy` で公開コマンドレットを確認する。
6. 利用者が `Get-Help Invoke-SqlBulkCopy -Full` でコマンドレットおよび各パラメーターのヘルプを参照する。

## 合格条件（Given-When-Then）

```gherkin
Scenario: 旧ホストで必要バージョンを確認する
  Given 利用者が PowerShell 7.6 未満を使用している
  When 新版のマニフェストをインポートする
  Then インポートが拒否され、必要なバージョンが 7.6 と分かる

Scenario: 自動実行の起動先を移行する
  Given バッチまたはタスクが powershell.exe を使用している
  When README に従い起動先を PowerShell 7.6 以上の pwsh.exe に変更する
  Then 変更後の実行環境で新版をインポートできる

Scenario: モジュールをインポートして公開コマンドレットとヘルプを確認する
  Given PSSQLBulkCopy モジュールが配置されている
  When モジュールをインポートし Get-Command と Get-Help Invoke-SqlBulkCopy -Full を実行する
  Then 公開されるコマンドは Invoke-SqlBulkCopy のみであり不要な関数やエイリアスは公開されない
  And 概要から CSV のデータを SQL Server のテーブルに一括登録できると分かる
  And 固有の7パラメーターすべてに、それぞれの指定内容を示す説明が表示される
```

## 関連する機能要件・受け入れ基準

- [requirements.md FR-1: PowerShell モジュールとしての導入とヘルプ参照](../requirements.md#fr-1-powershell-モジュールとしての導入とヘルプ参照)
