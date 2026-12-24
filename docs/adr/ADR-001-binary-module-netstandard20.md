# ADR-001: .NET Standard 2.0 準拠の PowerShell バイナリモジュールとして実装する

## ステータス（Status）

Deprecated

[ADR-004](ADR-004-powershell-76.md) により置き換え。

## 意思決定内容（Decision）

モジュール本体を C# で実装し、`netstandard2.0` をターゲットとしたバイナリモジュール（`PSSQLBulkCopy.dll`）とマニフェスト（`PSSQLBulkCopy.psd1`）として配布する。PowerShell API 参照には `PowerShellStandard.Library`（`PrivateAssets="All"`）を使用する。

## 背景（Context）

Windows PowerShell 5.1（.NET Framework ベース）と PowerShell 7 以降（.NET ベース）の両環境で利用可能にしつつ、.NET の `SqlBulkCopy` API を直接かつ高速に呼び出す必要がある。

## 影響（Consequences）

- 単一のビルド成果物で PowerShell 5.1 と PowerShell 7 以降の双方に対応できる。
- C# の型検査と .NET テストエコシステム（xUnit 等）を活用できる。
- 一方で、スクリプトモジュール（`.psm1`）に比べてビルド工程が必要となり、`netstandard2.0` で利用可能な API 範囲に制約される。

## 他に検討したもの（Alternatives Considered）

- **PowerShell スクリプトモジュール（`.psm1`）での実装**: ビルド不要で配布が容易だが、型変換ロジックやエラー処理の保守性・実行性能、および厳密な型管理の面で C# バイナリモジュールに劣るため採用しなかった。
- **.NET 8 等の特定ランタイム専用ターゲット**: PowerShell 7 以降に限定され、Windows PowerShell 5.1 との互換性を失うため採用しなかった。
