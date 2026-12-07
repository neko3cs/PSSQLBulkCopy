# アーキテクチャ

## 全体構成と境界

`PSSQLBulkCopy` は、PowerShell ホストプロセス内にロードされて実行される単一の .NET バイナリモジュール（`PSSQLBulkCopy.dll` およびモジュールマニフェスト `PSSQLBulkCopy.psd1`）で構成される。永続ストアや常駐プロセスは持たず、ローカルファイルシステムから入力 CSV を読み取り、外部の SQL Server インスタンスへデータを書き込む境界のみを持つ。

```mermaid
flowchart TB
    subgraph Host["PowerShell ホストプロセス (PowerShell 5.1 / 7+)"]
        Manifest["PSSQLBulkCopy.psd1<br/>(モジュールマニフェスト)"]
        subgraph Assembly["PSSQLBulkCopy.dll (.NET Standard 2.0)"]
            Cmdlet["コマンドレット層<br/>(引数受け取り・I/O・DB制御)"]
            Parser["CSV 変換層<br/>(検証・表形式データ変換)"]
            Mapper["型マッピング層<br/>(SQL型名 ⇔ .NET型)"]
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

### 常に守る不変条件

- **ローカル永続状態の不在**: モジュールはローカルファイルやレジストリへ設定・キャッシュ・認証情報を書き込まない。
- **認証情報の非露出**: パスワードおよびパスワードを含む接続文字列を標準出力・ログ・例外メッセージへ出力しない。
- **単一トランザクション境界**: SQL Server への書き込みは必ず明示的なトランザクション内で実行し、途中失敗時に部分登録を残さない。
- **DB 事前接続の回避**: CSV の読み込み・検証・変換が完了する前には、データベースへの書き込みトランザクションを開始しない。

## 責務と依存方向

モジュール内部は以下の3つの責務に分離し、一方向の依存を守る。

| 責務 | 担当すること | 依存してよい相手 | 依存してはならない相手 |
| :--- | :--- | :--- | :--- |
| コマンドレット層 | PowerShell パラメーターの受け取り、CSV ファイルの読み込み、接続文字列の組み立て、SQL Server 接続・トランザクション・バルクコピーのライフサイクル管理 | PowerShell ランタイム、ファイルシステム、SQL クライアント、CSV 変換層 | 型マッピング層の内部辞書構造への直接アクセス |
| CSV 変換層 | CSV 行シーケンスの構造検証（行数・列数）、NULL 許容判定、値変換、インメモリ表形式データ（`DataTable`）の生成 | .NET 標準ライブラリ（`System.Data` 含む）、型マッピング層 | PowerShell ランタイム、ファイルシステム、SQL クライアント |
| 型マッピング層 | SQL Server 型名文字列から .NET `Type` への解決 | .NET 標準ライブラリ | PowerShell ランタイム、ファイルシステム、SQL クライアント、CSV 変換層 |

### 制約の強制手段

- 現状は単一アセンブリ（`PSSQLBulkCopy`）内に3層を配置しているため、依存方向（CSV 変換層・型マッピング層が `System.Management.Automation` や `System.Data.SqlClient` や `System.IO` を参照しないこと）は PR レビューおよび静的解析で照合する。
- CSV 変換層と型マッピング層が PowerShell や SQL Server に依存しない設計とすることで、外部環境なしでユニットテストを実行できる構造を維持する。

## 設計判断と理由（ADR）

### ADR-001: .NET Standard 2.0 準拠の PowerShell バイナリモジュールとして実装する

#### ステータス（Status）

Accepted

#### 意思決定内容（Decision）

モジュール本体を C# で実装し、`netstandard2.0` をターゲットとしたバイナリモジュール（`PSSQLBulkCopy.dll`）とマニフェスト（`PSSQLBulkCopy.psd1`）として配布する。PowerShell API 参照には `PowerShellStandard.Library`（`PrivateAssets="All"`）を使用する。

#### 背景（Context）

Windows PowerShell 5.1（.NET Framework ベース）と PowerShell 7 以降（.NET ベース）の両環境で利用可能にしつつ、.NET の `SqlBulkCopy` API を直接かつ高速に呼び出す必要がある。

#### 影響（Consequences）

- 単一のビルド成果物で PowerShell 5.1 と PowerShell 7 以降の双方に対応できる。
- C# の型検査と .NET テストエコシステム（xUnit 等）を活用できる。
- 一方で、スクリプトモジュール（`.psm1`）に比べてビルド工程が必要となり、`netstandard2.0` で利用可能な API 範囲に制約される。

#### 他に検討したもの（Alternatives Considered）

- **PowerShell スクリプトモジュール（`.psm1`）での実装**: ビルド不要で配布が容易だが、型変換ロジックやエラー処理の保守性・実行性能、および厳密な型管理の面で C# バイナリモジュールに劣るため採用しなかった。
- **.NET 8 等の特定ランタイム専用ターゲット**: PowerShell 7 以降に限定され、Windows PowerShell 5.1 との互換性を失うため採用しなかった。

### ADR-002: System.Data.SqlClient の SqlBulkCopy を単一トランザクション内で実行する

#### ステータス（Status）

Accepted

#### 意思決定内容（Decision）

SQL Server への書き込みには `System.Data.SqlClient` の `SqlBulkCopy` を使用し、1回のコマンドレット実行につき1つの `SqlConnection` と1つの `SqlTransaction` を開始して `SqlBulkCopy` に紐づけ、全件書き込み完了後にのみコミットする。

#### 背景（Context）

大量レコードの高速登録と、書き込み途中の失敗時に中途半端なデータを残さない原子性の両立が必要である。

#### 影響（Consequences）

- 通常の `INSERT` 文の繰り返しに比べて高速に一括登録できる。
- 書き込み途中の制約違反や接続断が発生した場合、トランザクション破棄により自動ロールバックされる。
- `System.Data.SqlClient` はメンテナンスモードのパッケージであり、将来的な TLS 要件や新機能対応のために `Microsoft.Data.SqlClient` への移行を検討する余地がある。

#### 他に検討したもの（Alternatives Considered）

- **トランザクションなしでの `SqlBulkCopy` 実行**: 途中失敗時に部分登録がテーブルへ残り、利用者が手動で掃除する必要が生じるため採用しなかった。
- **1行ごとの `INSERT` 文実行**: 実装は単純だが大量データ時の性能が大きく劣化するため採用しなかった。

### ADR-003: 2行目に SQL Server 型名を持つ独自 CSV 形式とインメモリ DataTable 経由のロードを採用する

#### ステータス（Status）

Accepted

#### 意思決定内容（Decision）

入力 CSV の2行目に SQL Server 型名と NULL 許容（末尾 `?`）を記述する形式を採用し、全行をインメモリの `DataTable` へ変換してから `SqlBulkCopy.WriteToServer(DataTable)` へ渡す。

#### 背景（Context）

通常の CSV には型情報が含まれないため、対象テーブルのスキーマを事前に DB から照会するか、CSV 側に型情報を持たせるかの選択が必要である。

#### 影響（Consequences）

- 対象テーブルのメタデータを事前照会せずに型付きデータを作成でき、DB 接続前に CSV の構造・型エラーを検知できる。
- 一方で、一般的な CSV ツールが出力するファイルそのままでは利用できず、利用者が2行目に型名行を付与する必要がある。
- 全行をメモリ上の `DataTable` に展開するため、極端に巨大な CSV ではメモリ使用量が増大する。

#### 他に検討したもの（Alternatives Considered）

- **対象テーブルのスキーマを DB から事前取得して標準 CSV を変換する方式**: 利用者が型名行を書く手間は省けるが、DB への事前クエリとスキーマ解析ロジックが必要となり実装が複雑化するため採用しなかった。
- **ストリーミング型 `IDataReader` 実装**: 大容量 CSV 時のメモリ消費を抑えられるが、実装複雑度が増すため小〜中規模データの一括登録を優先して `DataTable` を採用した。

## 永続化・整合性・移行

- **自前ストアの有無**: 本モジュールは独自の永続ストアを持たない。データの永続先は利用者が指定する SQL Server のテーブルのみである。
- **トランザクションと整合性境界**:
  - 1回のコマンドレット実行で1つの `SqlConnection` を開き、その上で1つの `SqlTransaction` を開始する。
  - `SqlBulkCopy` は `SqlBulkCopyOptions.Default` と開始した `SqlTransaction` を指定して生成し、`WriteToServer` が例外なく完了した直後に `transaction.Commit()` を呼ぶ。
  - 例外発生時は `Commit()` に到達せず、`using` ブロック終了時の `SqlTransaction.Dispose()` によりロールバックされる。
- **リソース寿命管理**: `SqlConnection`、`SqlTransaction`、`SqlBulkCopy` はすべて `using` ブロックでスコープを限定し、正常終了・異常終了のいずれでも確実に解放する。

## 共通実装規約

- **名前空間と命名**: C# の名前空間は `PSSQLBulkCopy` とする。公開コマンドレット名は PowerShell の承認済み動詞規約に従い `Invoke-SqlBulkCopy` とする。
- **文字コード**: 入力 CSV の読み込み文字コードは UTF-8 に統一する。
- **例外伝播**: CSV 検証・型変換・DB 接続・バルクコピーで発生した例外は握りつぶさず、PowerShell ランタイムへ伝播させて終了エラーとする。検証エラー時は利用者が原因を特定できる日本語メッセージを付与する。
- **機密情報の扱い**: `Password` および `SqlConnectionStringBuilder.ConnectionString` を例外メッセージ・デバッグ出力・標準出力へ含めない。
- **接続文字列の組み立て**: 文字列結合ではなく `SqlConnectionStringBuilder` を用いて接続文字列を構築し、接続文字列インジェクションを防止する。

## 非機能の実現方式

| 非機能要件（`requirements.md`） | 実現方式 | 限界・トレードオフ |
| :--- | :--- | :--- |
| 対応環境（PowerShell 5.1 / 7+） | `netstandard2.0` と `PowerShellStandard.Library` 5.1 をターゲットにビルドする | `System.Data.SqlClient` 4.8.6 がサポートする OS・ランタイムおよび TLS 仕様に依存する |
| 文字コード（UTF-8） | `Encoding.UTF8` を明示してファイルを読み込む | UTF-8 以外（Shift_JIS 等）の CSV は文字化けまたは変換エラーとなる |
| データ整合性（全件成功／全件ロールバック） | `SqlTransaction` に紐づけた `SqlBulkCopy` 実行と `using` による自動ロールバック | 全行を `DataTable` にインメモリ展開するため、利用可能メモリを超える巨大 CSV は処理できない |
| 接続制御（タイムアウト） | `ConnectionTimeout` を `SqlConnectionStringBuilder.ConnectTimeout` へ設定する | バルクコピー自体のコマンドタイムアウト（`SqlBulkCopy.BulkCopyTimeout`、既定 30 秒）とは別制御となる |
| セキュリティ（認証情報の非露出） | 接続文字列を内部フィールドのみに保持し、標準出力や独自例外メッセージへ含めない | パラメーターを平文文字列で受け取るため、PowerShell コマンド履歴の保護は利用者側の運用に依存する |
