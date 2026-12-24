# 業務フローのシナリオテスト。Docker 上の SQL Server on Linux コンテナに対して通しで実行する。
BeforeAll {
  . (Join-Path $PSScriptRoot 'TestHelper.ps1')
  Import-Module (Get-TestModuleManifestPath) -Force
  $script:Csv = Get-TestCsvPath
  $script:Sql = Start-TestSqlServer
}

AfterAll {
  Stop-TestSqlServer -Server $script:Sql
  Remove-Module PSSQLBulkCopy -Force -ErrorAction SilentlyContinue
}

Describe 'Invoke-SqlBulkCopy 業務フロー' -Tag 'Scenario' {
  BeforeEach {
    $script:Table = 'T_' + [guid]::NewGuid().ToString('N')
    $script:Base = @{
      ServerInstance = $script:Sql.ServerInstance
      Database       = 'master'
      Username       = 'sa'
      Password       = $script:Sql.Password
      TableName      = $script:Table
    }
  }

  It 'CSV を実行するとテーブルへ全件登録され、出力は何も返らない' {
    $params = $script:Base.Clone()
    Invoke-TestSql -Server $script:Sql -Query "CREATE TABLE $script:Table (Id int NOT NULL, Name nvarchar(50) NOT NULL, Age int NOT NULL, IsMale bit NULL)"

    $result = Invoke-SqlBulkCopy @params -CsvFilePath $script:Csv

    $result | Should -BeNullOrEmpty
    Invoke-TestSql -Server $script:Sql -Query "SELECT COUNT(*) FROM $script:Table" | Should -Be '3'
    Invoke-TestSql -Server $script:Sql -Query "SELECT Name FROM $script:Table WHERE Id = 2" | Should -Be 'Jiro'
  }

  It '主キー重複で既存行を保持し先行する追加行も取り消す' {
    $params = $script:Base.Clone()
    Invoke-TestSql -Server $script:Sql -Query "CREATE TABLE $script:Table (Id int NOT NULL PRIMARY KEY, Name nvarchar(50) NOT NULL)"
    Invoke-TestSql -Server $script:Sql -Query "INSERT INTO $script:Table VALUES (1, N'Alice'), (2, N'Bob')"
    $snapshot = "SELECT (SELECT Id, Name FROM $script:Table ORDER BY Id FOR JSON PATH)"
    $before = Invoke-TestSql -Server $script:Sql -Query $snapshot
    $before | Should -Not -BeNullOrEmpty
    $csv = Join-Path $TestDrive 'duplicate-key.csv'
    Set-Content -Path $csv -Value @('Id,Name', 'int,nvarchar', '3,Carol', '2,Changed') -Encoding UTF8

    $err = Get-ThrownException { Invoke-SqlBulkCopy @params -CsvFilePath $csv -ErrorAction Stop }

    $err.GetBaseException().Number | Should -Be 2627
    Invoke-TestSql -Server $script:Sql -Query $snapshot | Should -BeExactly $before
  }

  It '途中の行で失敗すると全件ロールバックされ、CSV を直して再実行すると登録できる' {
    $params = $script:Base.Clone()
    Invoke-TestSql -Server $script:Sql -Query "CREATE TABLE $script:Table (Id int NOT NULL PRIMARY KEY, Name nvarchar(50) NOT NULL)"
    $broken = Join-Path $TestDrive 'broken.csv'
    Set-Content -Path $broken -Value @('Id,Name', 'int,nvarchar', '1,A', '2,B', '1,C') -Encoding UTF8
    $fixed = Join-Path $TestDrive 'fixed.csv'
    Set-Content -Path $fixed -Value @('Id,Name', 'int,nvarchar', '1,A', '2,B', '3,C') -Encoding UTF8

    { Invoke-SqlBulkCopy @params -CsvFilePath $broken -ErrorAction Stop } | Should -Throw
    Invoke-TestSql -Server $script:Sql -Query "SELECT COUNT(*) FROM $script:Table" | Should -Be '0'

    Invoke-SqlBulkCopy @params -CsvFilePath $fixed
    Invoke-TestSql -Server $script:Sql -Query "SELECT COUNT(*) FROM $script:Table" | Should -Be '3'
  }

  It 'UTF-8 の日本語データが文字化けせずに登録される' {
    $params = $script:Base.Clone()
    Invoke-TestSql -Server $script:Sql -Query "CREATE TABLE $script:Table (Id int NOT NULL, Name nvarchar(50) NOT NULL)"
    $csv = Join-Path $TestDrive 'ja.csv'
    [System.IO.File]::WriteAllLines($csv, @('Id,Name', 'int,nvarchar', '1,山田太郎'), [System.Text.UTF8Encoding]::new($false))

    Invoke-SqlBulkCopy @params -CsvFilePath $csv

    Invoke-TestSql -Server $script:Sql -Query "SELECT N'[' + Name + N']' FROM $script:Table" | Should -Be '[山田太郎]'
  }

  It 'ConnectionTimeout の境界値 <Value> で接続して登録できる' -ForEach @(
    @{ Value = 0 }, @{ Value = 65534 }
  ) {
    $params = $script:Base.Clone()
    Invoke-TestSql -Server $script:Sql -Query "CREATE TABLE $script:Table (Id int NOT NULL, Name nvarchar(50) NOT NULL, Age int NOT NULL, IsMale bit NULL)"

    # PowerShell 7 同梱の System.Data.SqlClient 4.6.1.6 は、CI（Linux）で接続タイムアウト無制限（0）の初回接続が
    # ObjectDisposedException で間欠的に失敗することがある。失敗時は全件ロールバックされるため、再試行しても二重登録にならない。
    $registered = $false
    foreach ($attempt in 1..3) {
      try {
        Invoke-SqlBulkCopy @params -CsvFilePath $script:Csv -ConnectionTimeout $Value -ErrorAction Stop
        $registered = $true
        break
      }
      catch { $lastError = $_; Start-Sleep -Seconds 1 }
    }
    if (-not $registered) { throw $lastError }

    Invoke-TestSql -Server $script:Sql -Query "SELECT COUNT(*) FROM $script:Table" | Should -Be '3'
  }

  It '認証に失敗してもエラーメッセージにパスワードが含まれない' {
    Invoke-TestSql -Server $script:Sql -Query "CREATE TABLE $script:Table (Id int NOT NULL, Name nvarchar(50) NOT NULL, Age int NOT NULL, IsMale bit NULL)"
    $wrong = 'Wrong-Passw0rd-' + [guid]::NewGuid().ToString('N')
    $params = $script:Base.Clone()
    $params.Password = $wrong

    $err = Get-ThrownException { Invoke-SqlBulkCopy @params -CsvFilePath $script:Csv -ErrorAction Stop }

    $err | Should -Not -BeNullOrEmpty
    ($err | Out-String) | Should -Not -BeLike "*$wrong*"
    Invoke-TestSql -Server $script:Sql -Query "SELECT COUNT(*) FROM $script:Table" | Should -Be '0'
  }
}
