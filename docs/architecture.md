# アーキテクチャ設計書

## 技術決定（ADR）の定義

アーキテクチャ上の設計判断は `docs/adr/` に1件1ファイルで分離して管理する。

| 番号 | タイトル | ステータス | 決定の要約 |
| :--- | :--- | :--- | :--- |
| ADR-001 | [.NET Standard 2.0 準拠の PowerShell バイナリモジュールとして実装する](adr/ADR-001-binary-module-netstandard20.md) | Deprecated | [ADR-004](adr/ADR-004-powershell-76.md) により置き換え |
| ADR-002 | [System.Data.SqlClient の SqlBulkCopy を単一トランザクション内で実行する](adr/ADR-002-sqlbulkcopy-single-transaction.md) | Accepted | 1回の実行につき1接続・1トランザクションで `SqlBulkCopy` を実行し、全件完了時のみコミットする |
| ADR-003 | [2行目に SQL Server 型名を持つ独自 CSV 形式とインメモリ DataTable 経由のロードを採用する](adr/ADR-003-typed-csv-and-inmemory-datatable.md) | Accepted | 2行目に型名を持つ CSV をインメモリ `DataTable` へ変換してから DB 接続し、接続前に CSV エラーを検知する |
| ADR-004 | [PowerShell 7.6 LTS 以上に対応環境を統一する](adr/ADR-004-powershell-76.md) | Accepted | `net10.0` のバイナリと最低バージョンを指定したマニフェストを配布する |
| ADR-005 | [検証と公開の権限を分離する](adr/ADR-005-release.md) | Accepted | Gallery への公開成功を GitHub Release 作成の条件とする |

## アーキテクチャスタイル・分割方針定義

`PSSQLBulkCopy` は、PowerShell ホストプロセス内にロードされて実行される単一の .NET バイナリモジュール（`PSSQLBulkCopy.dll` およびモジュールマニフェスト `PSSQLBulkCopy.psd1`）で構成される。永続ストアや常駐プロセスは持たず、ローカルファイルシステムからの読み取りと外部 SQL Server インスタンスへの書き込み境界のみを持つシンプルな3層レイヤード構成を採用する。各コンポーネントの詳細な責務は [specification.md のコンポーネント・モジュール構成定義](specification.md#コンポーネントモジュール構成定義) を参照する。

```mermaid
flowchart TB
    subgraph Host["PowerShell ホストプロセス (7.6 以上)"]
        Manifest["PSSQLBulkCopy.psd1<br/>(モジュールマニフェスト)"]
        subgraph Assembly["PSSQLBulkCopy.dll (.NET 10)"]
            Cmdlet["コマンドレット層<br/>(境界・I/O・DB制御)"]
            Parser["CSV 変換層<br/>(純粋ロジック)"]
            Mapper["型マッピング層<br/>(純粋ロジック)"]
            Cmdlet --> Parser
            Parser --> Mapper
        end
        Manifest --> Assembly
    end

    FS["ローカルファイルシステム<br/>(UTF-8 CSV)"]
    SQL["SQL Server<br/>(外部データベース)"]

    FS -->|"読み取り専用"| Cmdlet
    Cmdlet -->|"TDS / SqlBulkCopy<br/>(単一トランザクション)"| SQL
```

### 依存方向のルールと強制手段

| 層 | 依存してよい相手 | 依存してはならない相手 |
| :--- | :--- | :--- |
| コマンドレット層 | PowerShell ランタイム、ファイルシステム、SQL クライアント、CSV 変換層 | 型マッピング層の内部辞書構造への直接アクセス |
| CSV 変換層 | .NET 標準ライブラリ（`System.Data` 含む）、型マッピング層 | PowerShell ランタイム、ファイルシステム、SQL クライアント |
| 型マッピング層 | .NET 標準ライブラリ | PowerShell ランタイム、ファイルシステム、SQL クライアント、CSV 変換層 |

- 現状は単一アセンブリ（`PSSQLBulkCopy`）内に3層を配置しているため、依存方向（CSV 変換層・型マッピング層が `System.Management.Automation`、`System.Data.SqlClient`、および `System.IO` のファイルシステム I/O API（`File`、`Directory`、`FileStream`、`StreamReader`、`StreamWriter`、`Path` 等）を参照しないこと）は PR レビューおよび静的解析で照合する。なお、`System.IO.StringReader` のような外部リソースへアクセスしないインメモリ型は、CSV 変換層での XML 整形式検証等の用途に限り許容する。
- CSV 変換層と型マッピング層が PowerShell や SQL Server に依存しない設計とすることで、外部環境なしで単体テストを実行できる構造を維持する。

### 常に守る不変条件

- **ローカル永続状態の不在**: モジュールはローカルファイルやレジストリへ設定・キャッシュ・認証情報を書き込まない。
- **認証情報の非露出**: パスワードおよびパスワードを含む接続文字列を標準出力・ログ・例外メッセージへ出力しない。
- **単一トランザクション境界**: SQL Server への書き込みは必ず明示的なトランザクション内で実行し、途中失敗時に部分登録を残さない。
- **DB 事前接続の回避**: CSV の読み込み・検証・変換が完了する前には、データベースへの書き込みトランザクションを開始しない。

## 技術スタック定義

| 区分 | 技術・製品 | バージョン / 制約 | 役割・選定理由 |
| :--- | :--- | :--- | :--- |
| 実装言語・ターゲット | C# / .NET 10 | `net10.0` | 最低対応ホストのランタイムに合わせる（[ADR-004](adr/ADR-004-powershell-76.md)） |
| PowerShell API 参照 | `System.Management.Automation` | 7.6 系（ビルド時のみ） | 最低対応バージョンの API を使い、実行時はホストのアセンブリを使用する |
| SQL クライアント | `System.Data.SqlClient` | `4.8.6` | `SqlBulkCopy` による高速一括登録とトランザクション制御のため（[ADR-002](adr/ADR-002-sqlbulkcopy-single-transaction.md)） |
| 実行ランタイム | PowerShell | 7.6 LTS 以上 | 自動実行を含めて `pwsh` を使う |
| テスト基盤（.NET） | xUnit / Shouldly / Testcontainers for .NET / Stryker.NET | テストプロジェクトは `net10.0`、`Microsoft.PowerShell.SDK` 7.6.10 固定 | 単体テスト、モジュール間結合テスト、SQL Server コンテナを用いたソフトウェア間結合テスト、ミューテーションテスト |
| テスト・Lint 基盤（PowerShell） | Pester / PSScriptAnalyzer | Pester 5.0 以上 | モジュール検証、システムテスト、マニフェスト・スクリプト静的解析 |

## 通信・データ・連携方式定義

| 領域 | 採用方式 | 方針・制約 |
| :--- | :--- | :--- |
| 永続化・自前ストア | なし | 本モジュールは独自の永続ストアを持たない。データの永続先は利用者が指定する SQL Server テーブルのみ |
| 認証・接続方式 | SQL Server 認証（TDS）＋ `SqlConnectionStringBuilder` | 文字列結合を避けて接続文字列インジェクションを防止する。`ConnectionTimeout` を `ConnectTimeout` へ設定する |
| 書き込み・トランザクション | `SqlBulkCopy`（`SqlBulkCopyOptions.Default`）＋ 単一 `SqlTransaction` | 1回の実行で1つの `SqlConnection` と1つの `SqlTransaction` を開始し、`WriteToServer` 成功直後に `Commit()` を呼ぶ。例外時は `Commit()` に到達せず `using` による `Dispose()` で自動ロールバックする |
| リソース寿命管理 | `using` ブロックによる明示的解放 | `SqlConnection`、`SqlTransaction`、`SqlBulkCopy`、`DataTable` をすべて `using` でスコープ限定し、正常・異常のいずれでも確実に解放する |
| 入力ファイル連携 | ローカルファイルシステムの読み取り専用アクセス（`Encoding.UTF8`） | CSV 全体をメモリ上の `DataTable` へ展開して検証完了後に DB へ接続する（[ADR-003](adr/ADR-003-typed-csv-and-inmemory-datatable.md)） |

## 運用・開発基盤定義

| 領域 | 構成・ツール / 方式 | 目的・制約・限界 |
| :--- | :--- | :--- |
| ビルド・配布パッケージ | `dotnet publish --configuration Release` により `PSSQLBulkCopy.dll`・`PSSQLBulkCopy.psd1`・依存アセンブリを出力し、PowerShell Gallery へ公開 | モジュール単位で単一ディレクトリ構成として配布する |
| ローカル開発基盤 | ルートの `Makefile`（`SHELL := pwsh`） | Windows / macOS / Linux 共通の単一エントリポイントとしてビルド・テスト・品質ゲートを実行する |
| CI 基盤 | GitHub Actions（`.github/workflows/quality.yml`） | Linux で PowerShell 7.6 と SQL Server on Linux コンテナを使用し、品質ゲートを実行する。5.1 専用ジョブは設けない |
| 非機能: 対応環境 | マニフェストで最低バージョンを指定 | 対象外のホストで DLL を読み込む前に必要バージョンを通知する |
| 非機能: 文字コード（UTF-8） | `Encoding.UTF8` を明示してファイルを読み込み | UTF-8 以外（Shift_JIS 等）の CSV は文字化けまたは変換エラーとなる |
| 非機能: データ整合性（全件成功／全件ロールバック） | `SqlTransaction` に紐づけた `SqlBulkCopy` 実行と `using` による自動ロールバック | 全行を `DataTable` にインメモリ展開するため、利用可能メモリを超える巨大 CSV は処理できない |
| 非機能: 接続制御（タイムアウト） | `ConnectionTimeout` を `SqlConnectionStringBuilder.ConnectTimeout` へ設定 | バルクコピー自体のコマンドタイムアウト（`SqlBulkCopy.BulkCopyTimeout`、既定 30 秒）とは別制御となる |
| 非機能: セキュリティ（認証情報の非露出） | 接続文字列を内部フィールドのみに保持し、標準出力や独自例外メッセージへ含めない | パラメーターを平文文字列で受け取るため、PowerShell コマンド履歴の保護は利用者側の運用に依存する |

### リリース方式

リリース担当者が直接、または AI エージェントに依頼して、公開対象のコミットに `v2.0.0` のようなタグを付けて push すると、GitHub Actions が次の順で処理する。通常のブランチ push や PR では公開しない。権限を分ける理由は [ADR-005](adr/ADR-005-release.md) に記す。

| 段階 | 処理と次に進む条件 |
| :--- | :--- |
| 1. 対象の確定 | 新規の `v*` タグを対象とし、先頭の `v` を除いた文字列が対象コミットの `PSSQLBulkCopy.psd1` の `ModuleVersion` と一致する場合だけ進む。タグの更新・削除は公開の契機にしない。 |
| 2. 品質確認 | 対象コミットで `quality.yml` を再利用し、[既存の8つの品質ゲート](tests.md#品質ゲートと基準) がすべて合格した場合だけ、その実行の Release ビルド成果物を引き渡す。 |
| 3. パッケージ作成 | モジュール本体、マニフェスト、ヘルプ、依存アセンブリを含む単一の `.nupkg` を作成する。パッケージ名・版・内容を照合し、展開したモジュールを PowerShell 7.6 でインポートして `Invoke-SqlBulkCopy` を確認する。 |
| 4. 承認と Gallery 公開 | `production` の保護規則を通過後、同じ実行の検証済みパッケージを取得する。作成時の SHA-256 と照合し、再ビルドせず `Publish-PSResource -NupkgPath` で PowerShell Gallery に公開する。 |
| 5. GitHub Release 作成 | Gallery 公開成功後に限り、既存のタグが検証したコミットを指すことを確認して同じ版の GitHub Release を作成する。タグが存在しない場合や参照先が異なる場合は停止する。 |

#### 公開権限と認証情報

- リポジトリ管理者は `v*` タグの作成をリリース担当者に限定し、付け替えと削除を禁止する。AI エージェントへの依頼時も担当者の権限の範囲で操作する。GitHub Actions はタグの作成・変更・削除を行わない。
- GitHub Environment `production` はタグ `v*` のみ許可し、ブランチは許可しない。Required reviewers が利用可能な場合は必ず設定し、承認者は対象コミットと検証結果を確認する。
- Gallery の API キーは対象を `PSSQLBulkCopy`、権限を `Push new or update packages`、有効期限を90日に限定する。管理者は期限前に更新し、`production` の Environment Secret `PSGALLERY_API_KEY` を差し替え、旧キーを失効させる。
- `production` を参照するのは Gallery 公開ジョブだけとし、キーは公開ステップにのみ渡す。値をコマンド文字列、ログ、実行サマリー、成果物に含めない。公開ジョブではリポジトリ内のコードや配布モジュールを実行しない。
- `GITHUB_TOKEN` のリポジトリ内容に対する権限は読み取りを基本とし、GitHub Release 作成ジョブだけに `contents: write` を与える。再利用する品質ゲートを含め、外部 Actions は完全なコミット SHA に固定する。

#### 中断と復旧

条件を満たさない段階で後続処理を止める。承認待ちの間は公開しない。公開前の失敗は原因を解消してから同じコミットで再実行する。ソース変更が必要なら新しい版とタグを使う。

Gallery への送信結果が不明な場合も GitHub Release の自動作成を止める。担当者が Gallery の公開状況と実行記録を照合し、未公開と確認できるまで再送しない。Gallery 公開後に GitHub Release 作成だけが失敗した場合は、同じタグの Release が存在しないことを確認し、失敗したジョブだけを再実行する。既存の同名・同版パッケージだけを根拠に公開成功と判定しない。

## コーディングルール定義

### 名前空間と公開コマンドレット命名

- **内容**: C# の名前空間は `PSSQLBulkCopy` とする。公開コマンドレット名は PowerShell の承認済み動詞規約に従い `Invoke-SqlBulkCopy` とする。
- **採用理由**: モジュール名と名前空間を一致させ、PowerShell エコシステムの命名規約および `PSScriptAnalyzer` との整合を保つため。

### 入力ファイルの文字コード統一

- **内容**: 入力 CSV の読み込み文字コードは `Encoding.UTF8` を明示して統一する。
- **採用理由**: 実行環境の既定エンコーディング（Windows の Shift_JIS 等）に左右されず、マルチバイト文字を安定して読み込むため。

### 例外伝播とエラーメッセージ

- **内容**: CSV 検証・型変換・DB 接続・バルクコピーで発生した例外は握りつぶさず、PowerShell ランタイムへ伝播させて終了エラーとする。検証エラー時は利用者が原因を特定できる日本語メッセージを付与する。
- **採用理由**: 異常時に部分登録やサイレント失敗を防ぎ、利用者がエラー内容から入力 CSV や接続設定を即座に修正できるようにするため。

### 機密情報の非露出

- **内容**: `Password` および `SqlConnectionStringBuilder.ConnectionString` を例外メッセージ・デバッグ出力・標準出力へ含めない。
- **採用理由**: 認証情報が端末出力やログへ漏洩するリスクを防ぐため。

### 接続文字列の安全な組み立て

- **内容**: 文字列結合ではなく `SqlConnectionStringBuilder` を用いて接続文字列を構築する。
- **採用理由**: ユーザー入力値に含まれるセミコロン等による接続文字列インジェクションを防止するため。
