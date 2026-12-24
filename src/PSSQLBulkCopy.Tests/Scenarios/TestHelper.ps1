# Pester シナリオテスト共通のヘルパー。

function Get-TestModuleManifestPath {
  # 既定では `dotnet publish -c Release -o artifacts/PSSQLBulkCopy` の成果物を検証する。
  if ($env:PSSQLBULKCOPY_MODULE) { return $env:PSSQLBULKCOPY_MODULE }
  $root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
  Join-Path $root 'artifacts\PSSQLBulkCopy\PSSQLBulkCopy.psd1'
}

function Get-TestCsvPath {
  (Resolve-Path (Join-Path $PSScriptRoot '..\TestData\Person.csv')).Path
}

function Get-ThrownException {
  # スクリプトブロックが投げた例外を返す。例外が発生しなければ $null を返す。
  param([scriptblock]$ScriptBlock)
  try { & $ScriptBlock } catch { return $_.Exception }
  $null
}

function Invoke-TimeoutBoundaryTest {
  param([int]$ConnectionTimeout, [scriptblock]$Action)

  for ($attempt = 1; $attempt -le 3; $attempt++) {
    try {
      & $Action
      return
    }
    catch {
      if ($ConnectionTimeout -ne 0 -or $attempt -eq 3) { throw }

      $cause = $_.Exception
      while ($null -ne $cause -and $cause -isnot [ObjectDisposedException]) {
        $cause = $cause.InnerException
      }
      if ($null -eq $cause) { throw }

      Start-Sleep -Seconds 1
    }
  }
}

function Start-TestSqlServer {
  [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'テスト用ヘルパー')]
  param()
  # 資格情報とポートは起動時に動的に決める。
  $password = 'Pw1!' + [guid]::NewGuid().ToString('N')
  $image = 'mcr.microsoft.com/mssql/server:2022-latest'
  $id = (docker run -d -e ACCEPT_EULA=Y -e "MSSQL_SA_PASSWORD=$password" -p '127.0.0.1::1433' $image).Trim()
  if ($LASTEXITCODE -ne 0) { throw 'SQL Server コンテナを起動できませんでした。' }

  $mapping = (docker port $id 1433/tcp | Select-Object -First 1).Trim()
  $port = $mapping.Substring($mapping.LastIndexOf(':') + 1)
  $server = [pscustomobject]@{
    Id             = $id
    Password       = $password
    ServerInstance = "127.0.0.1,$port"
  }

  $ready = $false
  foreach ($attempt in 1..60) {
    docker exec $id /opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -P $password -Q 'SELECT 1' 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { $ready = $true; break }
    Start-Sleep -Seconds 2
  }
  if (-not $ready) {
    docker rm -f $id | Out-Null
    throw 'SQL Server コンテナが起動完了しませんでした。'
  }

  # コンテナ内の sqlcmd が通っても、ホストのポート経由の初回接続が一時的に失敗することがある。
  # 実際の経路（モジュール経由）で登録できるまで待ってから返す。
  $table = 'T_Probe'
  Invoke-TestSql -Server $server -Query "CREATE TABLE $table (Id int NOT NULL)"
  $probeCsv = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N') + '.csv')
  Set-Content -Path $probeCsv -Value @('Id', 'int', '1')
  $reachable = $false
  foreach ($attempt in 1..30) {
    try {
      Invoke-SqlBulkCopy -ServerInstance $server.ServerInstance -Database master -Username sa -Password $password -TableName $table -CsvFilePath $probeCsv -ErrorAction Stop
      $reachable = $true
      break
    }
    catch { Start-Sleep -Seconds 2 }
  }
  Remove-Item $probeCsv -ErrorAction SilentlyContinue
  if (-not $reachable) {
    docker rm -f $id | Out-Null
    throw 'ホストのポート経由で SQL Server に接続できませんでした。'
  }
  $server
}

function Stop-TestSqlServer {
  [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'テスト用ヘルパー')]
  param($Server)
  if ($Server) { docker rm -f $Server.Id | Out-Null }
}

function Invoke-TestSql {
  param($Server, [string]$Query)
  $out = docker exec $Server.Id /opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -P $Server.Password -h -1 -W -b -Q "SET NOCOUNT ON; $Query"
  if ($LASTEXITCODE -ne 0) { throw "SQL の実行に失敗しました: $out" }
  ($out | Select-Object -First 1)
}
