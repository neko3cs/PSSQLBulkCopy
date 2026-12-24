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
| 単体テスト | 詳細設計（CSV 変換層・型マッピング層） | 外部依存なしで入力行シーケンスから `DataTable` 生成・型解決・検証エラーを確かめる（カバレッジ対象） | xUnit + Shouldly（`dotnet test`） |
| モジュール間結合テスト | `specification.md`（機能単位の振る舞い・業務ルール・コンポーネント結合） | DB へ接続せず、PowerShell ホスト経由でコマンドレット層・CSV 変換層・型マッピング層を結合し、パラメーター検証・接続前 CSV 検証・ファイル読み込みエラーの振る舞いをブラックボックスで確かめる（カバレッジ対象） | xUnit + Shouldly + `CmdletHost`（`Microsoft.PowerShell.SDK`） |
| ソフトウェア間結合テスト | `specification.md`（外部連携・入出力仕様） | Docker 等のコンテナランタイムで起動する SQL Server on Linux コンテナに対し、認証接続・全サポート型変換・バルクコピー・トランザクションコミット／ロールバックの振る舞いをブラックボックスで確かめる（カバレッジ対象） | xUnit + Shouldly + Testcontainers for .NET（SQL Server on Linux コンテナ） |
| システムテスト | `requirements.md` の業務シナリオ（`docs/scenarios/`）・機能要件の受け入れ基準、および `specification.md` を通したアプリ全体の振る舞い | PowerShell からビルド済みモジュールをインポートし、マニフェスト・ヘルプ確認および SQL Server on Linux コンテナに対する `Invoke-SqlBulkCopy` 実行〜登録確認〜異常時ロールバックと再実行までの業務シナリオを通しで確かめる（カバレッジ対象外） | Pester（PowerShell 7.6 LTS 以上）+ Docker（SQL Server on Linux コンテナ） |
| 構造による強制とレビュー | `architecture.md` | 依存方向（CSV 変換層・型マッピング層が PowerShell・SQL・ファイル I/O に依存しないこと）および実装規約を確かめる | .NET ビルド・アナライザー + PR レビュー |
| 非機能要件の検証 | `requirements.md` の非機能要件 | 対応 PowerShell バージョンでの動作、UTF-8 日本語データ登録、接続タイムアウト動作、認証情報の非露出を確かめる | Pester / xUnit + CI マトリクス |
| 単体テストの妥当性確認 | 単体テスト自体 | テストが仕様の境界や条件分岐を押さえているかを確かめる | Stryker.NET（ミューテーションテスト）+ PR レビュー |

## テスト環境と外部境界

### テスト環境とポータビリティ方針

- **SQL Server on Linux コンテナによるポータビリティの確保**: ソフトウェア間結合テストおよびシステムテストでは、開発端末や CI 環境に事前構築された SQL Server に依存せず、Docker などのコンテナランタイム上で **SQL Server on Linux** のコンテナを自動起動・破棄するテストコードとして記述する。これにより、Windows・macOS・Linux および CI ランナーのいずれの環境でも同じ手順・同じ条件で再現性高くテストを実行できるポータビリティを確保する。

### 実行環境ごとの役割

- **ローカル開発環境**: フォーマット、ビルド・Lint、単体テスト、モジュール間結合テスト、および Docker 等のコンテナランタイム上で SQL Server on Linux コンテナを起動するソフトウェア間結合テスト・システムテスト・ミューテーションテスト・セキュリティ検証を実行する。
- **CI 環境（GitHub Actions）**: PR および統合ブランチへのプッシュ時に、品質ゲート（フォーマット、ビルド・Lint、単体テスト、モジュール間結合テスト、SQL Server on Linux コンテナを用いたソフトウェア間結合テスト・システムテスト、ミューテーションテスト、セキュリティ検証）を自動実行する。

### テストデータと外部境界の扱い

- **CSV フィクスチャ**: `src/PSSQLBulkCopy.Tests/TestData/Person.csv` をはじめとする UTF-8 テスト用 CSV ファイルをテストプロジェクト内で管理する。
- **SQL Server（外部境界）**:
  - 単体テストおよびモジュール間結合テストでは SQL Server へ接続しない。
  - ソフトウェア間結合テストおよびシステムテストでは、**SQL Server をテストダブル（モック）で代替しない**。`SqlBulkCopy` は実サーバーとのプロトコル・型互換性・トランザクション挙動に強く依存するため、Docker 等で起動する本物の SQL Server on Linux コンテナを使用する。
  - テスト用 SQL Server の接続資格情報とポートはテストコードによるコンテナ起動時に動的生成し、本番・共有環境の資格情報や固定のローカル環境に依存しない。

## 品質ゲートと基準

すべての変更は、以下の8種類の検証をこの順で検討・適用する。CI ワークフロー（`.github/workflows/quality.yml`）およびローカル実行用 `Makefile`（`quality` ターゲット）のいずれも、この順序（1 → 2 → 3 → 4 → 5 → 6 → 7 → 8）で実行する。

| 順 | 検証の種類 | 採否 | ツール・コマンド | 指標と閾値・基準 | 正本の場所 |
| :---: | :--- | :---: | :--- | :--- | :--- |
| 1 | フォーマット | 採用 | `dotnet format src/PSSQLBulkCopy.slnx --verify-no-changes` | フォーマット違反 0 件 | `.editorconfig` / CI ワークフロー / `Makefile` |
| 2 | Lint（型チェック・ビルドを含む） | 採用 | `dotnet build src/PSSQLBulkCopy.slnx --configuration Release -warnaserror`、`dotnet publish src/PSSQLBulkCopy/PSSQLBulkCopy.csproj --configuration Release --output artifacts/PSSQLBulkCopy`、`Test-ModuleManifest -Path artifacts/PSSQLBulkCopy/PSSQLBulkCopy.psd1`、`Invoke-ScriptAnalyzer -Severity Error, Warning` | コンパイルエラー 0 件、警告 0 件（セキュリティアナライザーを含む）、マニフェスト検証エラー 0 件、ScriptAnalyzer の Error / Warning 0 件 | `src/PSSQLBulkCopy/PSSQLBulkCopy.csproj` / CI ワークフロー / `Makefile` |
| 3 | 単体テスト | 採用 | xUnit（`dotnet test --filter "Category!=ModuleIntegration&Category!=Integration"`、CSV 変換層・型マッピング層） | 全テスト合格。単体テスト・モジュール間結合テスト・ソフトウェア間結合テストの3種合算でラインカバレッジ 80% 以上・ブランチカバレッジ 70% 以上（除外: 自動生成コード） | テストプロジェクト（`src/PSSQLBulkCopy.Tests/`）・CI ワークフロー / `Makefile` |
| 4 | モジュール間結合テスト | 採用 | xUnit + `CmdletHost`（`dotnet test --filter "Category=ModuleIntegration"`、コマンドレット層＋CSV 変換層＋型マッピング層の DB 非接続結合） | 全テスト合格。カバレッジは単体テスト・ソフトウェア間結合テストと合算で上記基準を満たすこと | テストプロジェクト（`src/PSSQLBulkCopy.Tests/`）・CI ワークフロー / `Makefile` |
| 5 | ソフトウェア間結合テスト | 採用 | xUnit + Testcontainers（`dotnet test --filter "Category=Integration"`） | 全テスト合格。カバレッジは単体テスト・モジュール間結合テストと合算で上記基準を満たすこと | テストプロジェクト（`src/PSSQLBulkCopy.Tests/`）・CI ワークフロー / `Makefile` |
| 6 | システムテスト | 採用 | `Invoke-Pester`（Pester、`Module.Tests.ps1` および `Scenario.Tests.ps1`。ゲート 2 の `publish` 成果物を使用） | 全シナリオ合格（カバレッジ測定対象外） | Pester テストスクリプト（`src/PSSQLBulkCopy.Tests/Scenarios/`）・CI ワークフロー / `Makefile` |
| 7 | ミューテーションテスト | 採用 | `dotnet stryker`（Stryker.NET） | CSV 変換層・型マッピング層を対象にミューテーションスコア 80% 以上 | Stryker 設定ファイル（`src/PSSQLBulkCopy.Tests/stryker-config.json`）・CI ワークフロー / `Makefile` |
| 8 | セキュリティ検証（静的解析・依存ライブラリの脆弱性監査・Sanitizer） | 一部採用 | 静的解析: .NET セキュリティアナライザー（`PSSQLBulkCopy.csproj` に `<EnableNETAnalyzers>true</EnableNETAnalyzers>` および `<AnalysisModeSecurity>All</AnalysisModeSecurity>` を設定し、CA2100/CA3000/CA5300 番台をゲート 2 の `-warnaserror` ビルドで検出）<br/>依存脆弱性監査: `dotnet list src/PSSQLBulkCopy.slnx package --vulnerable --include-transitive` | セキュリティアナライザーのエラー・警告 0 件。重大度 Critical / High の未対応脆弱性 0 件（承認済み例外は期限と理由を記録して管理）。<br/>※Sanitizer（ASan/MSan 等）はアンマネージド C/C++ コードを含まない純粋なマネージド C# プロジェクトのため対象外 | `src/PSSQLBulkCopy/PSSQLBulkCopy.csproj` / CI ワークフロー / `Makefile` |

### ゲート 8 の依存ライブラリ監査

ローカルの `make audit`（`make quality` からの実行を含む）と CI の監査ステップに同じ判定を適用する。まず監査コマンド自体の終了コードを確認し、正常終了した場合に限り、直接依存と推移的依存の検出結果を評価する。出力を保存・整形するコマンドが成功しても、監査の失敗を引き継ぐ。

| 監査コマンド | 検出結果 | 依存ライブラリ監査の判定 |
| :--- | :--- | :--- |
| 起動できない、または終了コードが 0 以外 | 検出行の有無を問わない | 失敗。監査の実行エラーとして報告し、取得できた終了コードを示す |
| 終了コードが 0 | 未対応の Critical または High が 1 件以上 | 失敗。重大度の基準を満たさないことを報告する |
| 終了コードが 0 | 未対応の Critical と High がともに 0 件 | 合格。Moderate または Low のみの検出も含む |

失敗時はローカルでは対象の make ターゲットを非ゼロで終了させ、CI では監査ステップとジョブを失敗させる。障害の調査に使えるよう、監査コマンドの診断出力を残す。

### テストカテゴリとカバレッジ合算・実行順の補足

- **テストカテゴリの付与規約**:
  - 単体テスト（ゲート 3）: `Category` トレイトを付与せず、フィルタ `Category!=ModuleIntegration&Category!=Integration` で実行する。
  - モジュール間結合テスト（ゲート 4）: `[Trait("Category", "ModuleIntegration")]` を付与し、フィルタ `Category=ModuleIntegration` で実行する（`CmdletParameterTests` が該当）。
  - ソフトウェア間結合テスト（ゲート 5）: `[Trait("Category", "Integration")]` を付与し、フィルタ `Category=Integration` で実行する。
- **合算カバレッジ検証**: ゲート 3・4・5 の各実行で Cobertura 形式のカバレッジを収集し、ゲート 5 完了直後に ReportGenerator で3種を合算して基準（ライン 80% 以上・ブランチ 70% 以上）を検証する。
- **モジュール Lint の実行位置**: `Test-ModuleManifest` はビルド済み `PSSQLBulkCopy.dll` を参照するため、ゲート 2 の中で `dotnet build` に続けて `dotnet publish` を実行し、`Test-ModuleManifest` と `PSScriptAnalyzer` をゲート 3（単体テスト）の前に完了させる。

## 終了条件

実装 PR を Ready for review にするための条件を以下に定める。

1. 品質ゲート（1〜8のうち採用されたすべて）を実行し、すべての基準を満たしていること。
2. 対象機能の仕様（`specification.md` の業務ルール表の各行）に対応する単体テストおよび結合テスト（モジュール間・ソフトウェア間）が実装されていること。
3. 業務要件・業務シナリオ（`requirements.md` および `docs/scenarios/`）に変更がある場合、対応するシステムテストが更新され合格していること。
4. 自動チェックの指摘事項がすべて解消されていること。
5. 環境制約などで実行できなかった検証項目がある場合は、未確認項目とその理由・再開条件が PR 本文に明記されていること。

## 重点リスクと検証限界

### 接続タイムアウト境界値の再試行

Pester の接続タイムアウト境界値テストでは、接続待ちを無制限にした場合に発生する既知の一時的な接続失敗に限り、コマンドレットの呼び出しを再試行する。試行回数は境界値ごとに初回を含めて数え、失敗のたびに次の条件を判定する。

| `ConnectionTimeout` | 呼び出しの結果 | テストの判定 |
| :--- | :--- | :--- |
| `0` | 接続時の例外自体または `InnerException` をたどった先に `System.ObjectDisposedException` がある | 1回目と2回目の失敗時のみ再試行する。3回目の失敗はその例外を直ちに報告して不合格とする |
| `0` | 上記以外の失敗 | その時点の例外を直ちに報告して不合格とする。再試行中に別の失敗に変わった場合も同様とする |
| `65534` | 任意の失敗 | 例外の種類にかかわらず初回の失敗を報告して不合格とする |
| `0` または `65534` | 成功 | 呼び出しを終了し、登録件数が CSV のデータ行数と一致することを確認する |

例外の識別には型を用いる。メッセージに例外名が含まれるだけでは再試行しない。テーブルの準備、登録結果の照合、他のテストおよび製品の動作にはこの再試行規則を適用しない。

### 重点リスク

- **CSV の行数不足と接続失敗の取り違え**: SC-002 の行数不足のシステムテストでは、到達不能な接続先（`192.0.2.1`）を指定し、発行済みモジュールが返すエラーに [CSV 行構成と列数の検証規則](specification.md#csv-行構成と列数の検証規則) の行数不足メッセージが含まれる場合に限り合格とする。例外の発生だけでは合格とせず、接続タイムアウト、認証失敗、その他の原因による終了は不合格とする。

- **ヘルプの欠落**: SC-001 のシステムテストでは、PowerShell 7.6 以上で発行済みモジュールの `Get-Help Invoke-SqlBulkCopy -Full` を Pester で検証する。概要と [CLI のヘルプ参照](specification.md#コマンドライン操作powershell-cli) に定めた7項目を名前ごとに照合し、1件でも欠落、空白のみ、または名前・構文だけの表示なら不合格とする。共通パラメーターの説明で欠落を補わない。説明の意味は仕様表と照合し、表示順や文面の完全一致は求めない。

- **未確認データ型の変換失敗**: `byte[]`（`binary`, `image`, `timestamp`, `varbinary`）、`Guid`（`uniqueidentifier`）、`object`（`variant`）、`XmlElement` を想定していた `xml`（実機検証で `SqlBulkCopy` が `XmlElement` を書き込めないと判明したため、検証済みの文字列として扱う）、`DateTimeOffset`（`datetimeoffset`）、`TimeSpan`（`time`）は、汎用型変換（`Convert.ChangeType`）では変換できない可能性が高いため、実 SQL Server を用いたソフトウェア間結合テストでの重点検証対象とする。
- **パラメーター制約と既定値の不整合**: `ServerInstance` の省略時既定値適用および `ConnectionTimeout` の境界値（`0`、`65534`、負数、上限超過）の動作は、PowerShell ランタイム経由のモジュール間結合テストおよびシステムテストで重点的に検証する。
- **途中失敗時のトランザクションロールバック**: 実 SQL Server で、空テーブルへの登録と既存行のあるテーブルへの追加を検証する。後者はソフトウェア間結合テストとシステムテストの両方で、追加可能な行に続く主キー重複が失敗原因であることを確認する。実行前後の全行を主キーで対応付け、キーの集合と各行の全列値が一致する場合に合格とする。件数だけでは既存行の置き換えや値の変更を検出できない。
- **カルチャ依存の型変換**: `decimal` や `DateTime` の文字列変換が実行環境のカルチャ設定により異なる結果になるリスクがある。

### 検証限界と補完方針

- **コンテナランタイムの必要性**: ソフトウェア間結合テストおよびシステムテストは Docker 等のコンテナランタイムを必要とする。コンテナを実行できない環境では未確認項目とその理由を PR に記録し、CI の結果で補完する。
- **旧ホストでの拒否確認**: 旧環境はインポート拒否のみを確認する。Windows PowerShell 5.1 と PowerShell 7.5 で発行済みマニフェストを直接指定し、必要な 7.6 がエラーに示されることを確認する。実行環境がない場合は未確認と記録する。
- **最低バージョンの検証**: CI のシステムテストは PowerShell 7.6 系で実行し、ホストの実バージョンを記録する。SC-001 では公開コマンドとヘルプ、SC-002 では実 SQL Server への全行登録、CSV 不正時の接続前拒否、失敗時のロールバックを確認する。README の対応環境と自動実行の移行例は FR-1 と照合する。
- **大容量 CSV のメモリ上限**: インメモリ `DataTable` 方式のため、数百万行規模のデータに対するメモリ消費・タイムアウト挙動は通常の自動テストでは網羅しない。大量データ投入時は利用者が事前にテスト環境で試走して確認する。
