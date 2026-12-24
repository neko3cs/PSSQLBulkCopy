# PSSQLBulkCopy

SQLBulkCopyをラップした、PowerShellコマンドレットです。

テーブル名とCSVファイルパスを指定することで任意のテーブルにCSVの値を登録することが出来ます。

## 対応環境とインストール

**バージョン 2.0 から PowerShell 7.6 LTS 以上が必要です。** Windows PowerShell 5.1 と PowerShell 7.5 以前では、新版のインポート時に必要なバージョンが表示されます。

`pwsh` を起動し、`$PSVersionTable.PSVersion` でバージョンを確認してください。2.0 の [PowerShell Gallery](https://www.powershellgallery.com/packages/PSSQLBulkCopy) 公開後は、次のコマンドで導入できます。

```pwsh
Install-Module -Name PSSQLBulkCopy -MinimumVersion 2.0.0 -Scope CurrentUser
Import-Module PSSQLBulkCopy -MinimumVersion 2.0.0
Get-Command Invoke-SqlBulkCopy
```

## 1.x からの移行

既存のコマンド名・引数・CSV 形式はそのまま使えます。自動実行では、実行アカウントでモジュールを利用できるようにしてから、起動先を変更してください。

1. 対応版の PowerShell で `(Get-Process -Id $PID).Path` を実行し、`pwsh.exe` のパスを確認します。
2. バッチでは `powershell.exe` をそのパスに置き換えます。例として `"C:\Program Files\PowerShell\7\pwsh.exe" -NoProfile -File "C:\Jobs\Import.ps1"` のように指定します。
3. タスクスケジューラでは「操作」の「プログラム/スクリプト」に同じパスを指定し、「引数の追加」に `-NoProfile -File "C:\Jobs\Import.ps1"` などの引数を設定します。
4. 自動実行と同じアカウントで `Get-Module -ListAvailable PSSQLBulkCopy` を実行し、2.0 以上が見えることを確認します。

## 使用方法

サポートされたフォーマットにしたがって用意したCSVをコマンドレットに渡します。

```pwsh
Invoke-SqlBulkCopy `
  -ServerInstance {SQL Serverのサーバーインスタンス名, default: 実行端末のコンピューター名} `
  -Database {対象データベース名} `
  -Username {対象データベースのユーザー名} `
  -Password {対象データベースのユーザーパスワード} `
  -TableName {バルクコピー先のテーブル名} `
  -CsvFilePath {後述のフォーマットに従ったCSVファイルのパス}
  -ConnectionTimeout {接続タイムアウト時間(秒), default: 15秒}
```

詳細な情報は `Get-Help` コマンドレットで確認してください。

サポートするCSVのフォーマットは以下の通りになります。

- 1行目: カラム名
- 2行目: SQL Server型名
  - `?` をつけるとNULL許容として認識します
- 3行目以降: 値
  - `DBNULL` とするとNULLで格納されます

以下がサンプルになります。

```csv
Id,Name,Age,IsMale
int,nvarchar,int,bit?
1,Bob,20,1
2,Alice,21,0
3,John,22,DBNULL
```

## 型一覧表

以下はSQL Serverデータ型とC#データ型のマッピングになります。

内部的には以下の型ように扱われます。参考資料として載せておきます。

|SQL Server       |C#             |
|--               |--             |
|bigint           |long           |
|binary           |byte[]         |
|bit              |bool           |
|char             |string         |
|datetime         |DateTime       |
|decimal          |decimal        |
|float            |double         |
|image            |byte[]         |
|int              |int            |
|money            |decimal        |
|nchar            |string         |
|ntext            |string         |
|nvarchar         |string         |
|real             |float          |
|uniqueidentifier |Guid           |
|smalldatetime    |DateTime       |
|smallint         |short          |
|smallmoney       |decimal        |
|text             |string         |
|timestamp        |byte[]         |
|tinyint          |byte           |
|varbinary        |byte[]         |
|varchar          |string         |
|variant          |object         |
|xml              |string         |
|udt              |-              |
|structured       |-              |
|date             |DateTime       |
|time             |TimeSpan       |
|datetime2        |DateTime       |
|datetimeoffset   |DateTimeOffset |

- udtとstructuredはSQL Serverの特殊な型のため、未対応です
- 値行のCSV表記形式は以下のとおりです
  - `uniqueidentifier`: GUID文字列（例: `123e4567-e89b-12d3-a456-426614174000`）
  - `time`: `TimeSpan`形式（例: `12:34:56`）
  - `datetimeoffset`: オフセット付き日時（例: `2024-01-02T03:04:05+09:00`）
  - `binary` / `varbinary` / `image` / `timestamp`: 16進数文字列。先頭の`0x`は任意（例: `0xDEADBEEF`）
  - `xml`: XML文字列（カンマを含められないため注意）
  - `variant`: 文字列としてそのまま扱います
  - `datetimeoffset`は同一時点がUTCに正規化されて登録されます（オフセット自体は保持されません）
  - `timestamp`はSQL Serverが自動採番する列（rowversion）のため、値を書き込むテーブルには使用できません
- `xml`は整形式（DTDなし）であることを検証したうえで、文字列のままSQL Serverへ渡します
- 全てのサポート型は、SQL Server on Linuxコンテナを用いたインテグレーションテストでバルクコピーできることを確認しています

## 参考文献

- [SQL Server データ型のマッピング - ADO.NET | Microsoft Learn](https://learn.microsoft.com/ja-jp/dotnet/framework/data/adonet/sql-server-data-type-mappings)
- [SQL と CLR の型マッピング - ADO.NET | Microsoft Learn](https://learn.microsoft.com/ja-jp/dotnet/framework/data/adonet/sql/linq/sql-clr-type-mapping?source=recommendations)
- [SqlDbType 列挙型 (System.Data) | Microsoft Learn](https://learn.microsoft.com/ja-jp/dotnet/api/system.data.sqldbtype?view=net-8.0)
