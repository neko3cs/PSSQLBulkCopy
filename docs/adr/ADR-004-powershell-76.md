# ADR-004: PowerShell 7.6 LTS 以上に対応環境を統一する

## ステータス（Status）

Accepted

## 意思決定内容（Decision）

[ADR-001](ADR-001-binary-module-netstandard20.md) を置き換える。メジャー更新で最低対応バージョンを PowerShell 7.6 LTS に引き上げ、モジュール本体を `net10.0` でビルドする。配布マニフェストで最低バージョンを宣言し、実行時はホストの PowerShell API を利用する。

## 背景（Context）

Windows PowerShell 5.1 と PowerShell 7 ではランタイムが異なる。両方に対応すると、SQL クライアントの依存関係と実接続の検証をそれぞれ維持する必要がある。最低対応環境を統一し、そこで一括登録を継続的に検証する。

## 影響（Consequences）

旧環境の利用者は対応版の PowerShell を導入し、自動実行の起動先も切り替える必要がある。README に移行手順を示す。公開コマンド、CSV 形式、[ADR-002](ADR-002-sqlbulkcopy-single-transaction.md) の SQL クライアントとトランザクション方針は維持する。

## 他に検討したもの（Alternatives Considered）

両ランタイム用の依存アセンブリを同梱する案は既存の起動設定を維持できるが、ホストごとの読み込み制御と検証が引き続き必要になるため採用しない。
