# テスト計画

## テストスコープ

### 検証対象

- **型マッピング層**: サポート対象の SQL Server 型 29 種類と .NET 型の対応、前後空白トリム、未対応型（`udt`、`structured`、大文字表記、未知の型名）のエラー処理。
- **CSV 変換層**: 行数検証（3行未満エラー）、列数一致検証、NULL 許容（末尾 `?`）判定、`DBNULL` 変換、`bit` 型専用変換、各データ型の値変換、NULL 非許容列への `DBNULL` 拒否。
- **コマンドレット層・SQL Server 連携**: `Invoke-SqlBulkCopy` のパラメーター受け取り（既定値・必須チェック・範囲チェック）、UTF-8 CSV 読み込み、SQL Server 認証接続、バルクコピー実行、途中失敗時のトランザクションロールバック、出力なし（`void`）の保証。
- **モジュールパッケージング**: `PSSQLBulkCopy.psd1` のマニフェスト妥当性、公開コマンドレット（`Invoke-SqlBulkCopy` のみ）、`Get-Help` のヘルプ表示。

### 対象外

- SQL Server データベースエンジンおよび `System.Data.SqlClient` ライブラリ自体の内部仕様（既知のプラットフォーム機能として前提とする）。
- PowerShell Gallery への公開作業および外部レジストリの動作（リリース運用手順の範囲）。

## テストレベルと使用ツール

設計文書と検証の対応に基づき、以下のレベルとツールで検証する。

| 検証レベル | 対応する設計文書 | 担保範囲 | 使用ツール |
| :--- | :--- | :--- | :--- |
| ユニットテスト | 詳細設計（CSV 変換層・型マッピング層） | 外部依存なしで入力行シーケンスから `DataTable` 生成・型解決・検証エラーを確かめる | xUnit（`dotnet test`） |
| インテグレーションテスト | `specification.md` | Docker 等のコンテナランタイムで起動する SQL Server on Linux コンテナに対し、パラメーター・CSV 変換・バルクコピー・トランザクションコミット／ロールバックの振る舞いをブラックボックスで確かめる | xUnit + Testcontainers for .NET（SQL Server on Linux コンテナ） |
| シナリオテスト | `requirements.md` の業務要件（システム担当部分） | PowerShell からモジュールをインポートし、SQL Server on Linux コンテナに対して `Invoke-SqlBulkCopy` 実行〜テーブル登録確認〜異常時ロールバックと再実行までの業務フローを通しで確かめる | Pester（PowerShell 7+ / Windows PowerShell 5.1）+ Docker（SQL Server on Linux コンテナ） |
| 構造による強制とレビュー | `architecture.md` | 依存方向（CSV 変換層・型マッピング層が PowerShell・SQL・ファイル I/O に依存しないこと）および実装規約を確かめる | .NET ビルド・アナライザー + PR レビュー |
| 非機能要件の検証 | `requirements.md` の非機能要件 | 対応 PowerShell バージョンでの動作、UTF-8 日本語データ登録、接続タイムアウト動作、認証情報の非露出を確かめる | Pester / xUnit + CI マトリクス |
| ユニットテストの妥当性確認 | ユニットテスト自体 | テストが仕様の境界や条件分岐を押さえているかを確かめる | Stryker.NET（ミューテーションテスト）+ PR レビュー |
| 受け入れテスト | `requirements.md` の業務要件（人を含む業務全体） | 利用者視点でのインストール・CSV 作成・コマンド実行・結果確認の業務全体が回るかを確かめる | 人による最終確認（GO / NO-GO 判定） |

## テスト環境と外部境界

### テスト環境とポータビリティ方針

- **SQL Server on Linux コンテナによるポータビリティの確保**: インテグレーションテストおよびシナリオテストでは、開発端末や CI 環境に事前構築された SQL Server に依存せず、Docker などのコンテナランタイム上で **SQL Server on Linux** のコンテナを自動起動・破棄するテストコードとして記述する。これにより、Windows・macOS・Linux および CI ランナーのいずれの環境でも同じ手順・同じ条件で再現性高くテストを実行できるポータビリティを確保する。

### 実行環境ごとの役割

- **ローカル開発環境**: フォーマット、ビルド、ユニットテスト、および Docker 等のコンテナランタイム上で SQL Server on Linux コンテナを起動するインテグレーションテスト・シナリオテストを実行する。
- **CI 環境（GitHub Actions）**: PR および統合ブランチへのプッシュ時に、品質ゲート（フォーマット、ビルド・Lint、ユニットテスト、SQL Server on Linux コンテナを用いたインテグレーションテスト・シナリオテスト、セキュリティ検証）を自動実行する。

### テストデータと外部境界の扱い

- **CSV フィクスチャ**: `src/PSSQLBulkCopy.Tests/TestData/Person.csv` をはじめとする UTF-8 テスト用 CSV ファイルをテストプロジェクト内で管理する。
- **SQL Server（外部境界）**:
  - ユニットテストでは SQL Server へ接続せず、CSV 行シーケンスを入力とする純粋ロジックのみを検証する。
  - インテグレーションテストおよびシナリオテストでは、**SQL Server をテストダブル（モック）で代替しない**。`SqlBulkCopy` は実サーバーとのプロトコル・型互換性・トランザクション挙動に強く依存するため、Docker 等で起動する本物の SQL Server on Linux コンテナを使用する。
  - テスト用 SQL Server の接続資格情報とポートはテストコードによるコンテナ起動時に動的生成し、本番・共有環境の資格情報や固定のローカル環境に依存しない。

## 品質ゲートと基準

すべての変更は、以下の7種類の検証をこの順で検討・適用する。

| 順 | 検証の種類 | 採否 | ツール・コマンド | 指標と閾値・基準 | 正本の場所 |
| :---: | :--- | :---: | :--- | :--- | :--- |
| 1 | フォーマット | 採用 | `dotnet format src/PSSQLBulkCopy.slnx --verify-no-changes` | フォーマット違反 0 件 | `.editorconfig` / CI ワークフロー |
| 2 | Lint（型チェック・ビルドを含む） | 採用 | `dotnet build src/PSSQLBulkCopy.slnx --configuration Release -warnaserror` および `Test-ModuleManifest src/PSSQLBulkCopy/PSSQLBulkCopy.psd1` / `PSScriptAnalyzer` | コンパイルエラー 0 件、警告 0 件、マニフェスト検証エラー 0 件 | `src/PSSQLBulkCopy/PSSQLBulkCopy.csproj` / CI ワークフロー |
| 3 | ユニットテスト | 採用 | `dotnet test --filter Category!=Integration`（xUnit） | 全テスト合格。ユニットテスト＋インテグレーションテスト合算でラインカバレッジ 80% 以上・ブランチカバレッジ 70% 以上（除外: 自動生成コード） | テストプロジェクト（`src/PSSQLBulkCopy.Tests/`）・CI ワークフロー |
| 4 | インテグレーションテスト | 採用 | `dotnet test --filter Category=Integration`（xUnit + Testcontainers） | 全テスト合格。カバレッジはユニットテストと合算で上記基準を満たすこと | テストプロジェクト（`src/PSSQLBulkCopy.Tests/`）・CI ワークフロー |
| 5 | シナリオテスト | 採用 | `Invoke-Pester`（Pester） | 全シナリオ合格（カバレッジ測定対象外） | Pester テストスクリプト（`src/PSSQLBulkCopy.Tests/Scenarios/`）・CI ワークフロー |
| 6 | ミューテーションテスト | 採用 | `dotnet stryker`（Stryker.NET） | CSV 変換層・型マッピング層を対象にミューテーションスコア 80% 以上 | Stryker 設定ファイル（`src/PSSQLBulkCopy.Tests/stryker-config.json`）・CI ワークフロー |
| 7 | セキュリティ検証（静的解析・依存ライブラリの脆弱性監査・Sanitizer） | 一部採用 | 依存脆弱性監査: `dotnet list src/PSSQLBulkCopy.slnx package --vulnerable --include-transitive`<br/>静的解析: .NET セキュリティアナライザー（CA2100/CA3000 番台） | 重大度 Critical / High の未対応脆弱性 0 件（承認済み例外は期限と理由を記録して管理）。セキュリティアナライザーのエラー・高重大度警告 0 件。<br/>※Sanitizer（ASan/MSan 等）はアンマネージド C/C++ コードを含まない純粋なマネージド C# プロジェクトのため対象外 | `src/PSSQLBulkCopy/PSSQLBulkCopy.csproj` / CI ワークフロー |

## 終了条件

### 実装 PR を Ready for review にする条件

1. 品質ゲート（1〜7のうち採用されたすべて）を実行し、すべての基準を満たしていること。
2. 対象機能の仕様（`specification.md` の業務ルール表の各行）に対応するユニットテストおよびインテグレーションテストが実装されていること。
3. 業務要件（`requirements.md`）に変更がある場合、対応するシナリオテストが更新され合格していること。
4. 環境制約などで実行できなかった検証項目がある場合は、未確認項目とその理由が PR 本文に明記されていること。

### 人の受け入れテストへ渡す条件

1. 実装 PR のレビューおよび自動チェックがすべて完了していること。
2. 対応環境（PowerShell 5.1 / PowerShell 7+）でのビルド成果物および実行手順が準備されていること。
3. 重点リスクに該当する変更がある場合、その確認結果（ログ等）が添付されていること。

## 重点リスクと検証限界

### 重点リスク

- **未確認データ型の変換失敗**: `byte[]`（`binary`, `image`, `timestamp`, `varbinary`）、`Guid`（`uniqueidentifier`）、`object`（`variant`）、`XmlElement` を想定していた `xml`（実機検証で `SqlBulkCopy` が `XmlElement` を書き込めないと判明したため、検証済みの文字列として扱う）、`DateTimeOffset`（`datetimeoffset`）、`TimeSpan`（`time`）は、汎用型変換（`Convert.ChangeType`）では変換できない可能性が高いため、実 SQL Server を用いたインテグレーションテストでの重点検証対象とする。
- **パラメーター制約と既定値の不整合**: `ServerInstance` の省略時既定値適用および `ConnectionTimeout` の境界値（`0`、`65534`、負数、上限超過）の動作は、PowerShell ランタイム経由のシナリオテストで重点的に検証する。
- **途中失敗時のトランザクションロールバック**: 複数行の途中で制約違反や型不整合が発生した場合に、先行行を含めて全件ロールバックされることを実 SQL Server に対して検証する。
- **カルチャ依存の型変換**: `decimal` や `DateTime` の文字列変換が実行環境のカルチャ設定により異なる結果になるリスクがある。

### 検証限界と補完方針

- **コンテナランタイムの必要性**: インテグレーションテストおよびシナリオテストは Docker 等のコンテナランタイムを必要とする。コンテナを実行できない環境では未確認項目とその理由を PR に記録し、CI の結果で補完する。
- **Windows ランナーでの DB 依存テスト**: GitHub Actions の Windows ランナーでは Linux コンテナを起動できないため、Windows PowerShell 5.1 では DB 不要のモジュール検証（`Module.Tests.ps1`）のみを自動実行する。DB を用いた業務フローの 5.1 での確認は Windows 端末での受け入れテストで補完する。
- **Windows PowerShell 5.1 の実行環境制約**: Windows PowerShell 5.1 は Windows 専用であるため、Linux / macOS のみの開発環境では検証できない。CI の Windows ランナーまたは Windows 端末での受け入れテストで補完する。
- **大容量 CSV のメモリ上限**: インメモリ `DataTable` 方式のため、数百万行規模のデータに対するメモリ消費・タイムアウト挙動は通常の自動テストでは網羅しない。大量データ投入時は利用者が事前にテスト環境で試走して確認する。
