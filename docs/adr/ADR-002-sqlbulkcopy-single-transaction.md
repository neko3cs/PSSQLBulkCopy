# ADR-002: System.Data.SqlClient の SqlBulkCopy を単一トランザクション内で実行する

## ステータス（Status）

Accepted

## 意思決定内容（Decision）

SQL Server への書き込みには `System.Data.SqlClient` の `SqlBulkCopy` を使用し、1回のコマンドレット実行につき1つの `SqlConnection` と1つの `SqlTransaction` を開始して `SqlBulkCopy` に紐づけ、全件書き込み完了後にのみコミットする。

## 背景（Context）

大量レコードの高速登録と、書き込み途中の失敗時に中途半端なデータを残さない原子性の両立が必要である。

## 影響（Consequences）

- 通常の `INSERT` 文の繰り返しに比べて高速に一括登録できる。
- 書き込み途中の制約違反や接続断が発生した場合、トランザクション破棄により自動ロールバックされる。
- `System.Data.SqlClient` はメンテナンスモードのパッケージであり、将来的な TLS 要件や新機能対応のために `Microsoft.Data.SqlClient` への移行を検討する余地がある。

## 他に検討したもの（Alternatives Considered）

- **トランザクションなしでの `SqlBulkCopy` 実行**: 途中失敗時に部分登録がテーブルへ残り、利用者が手動で掃除する必要が生じるため採用しなかった。
- **1行ごとの `INSERT` 文実行**: 実装は単純だが大量データ時の性能が大きく劣化するため採用しなかった。
