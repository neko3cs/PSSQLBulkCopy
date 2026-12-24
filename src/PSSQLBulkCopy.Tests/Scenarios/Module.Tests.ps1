#requires -Version 7.6
BeforeAll {
  . (Join-Path $PSScriptRoot 'TestHelper.ps1')
  $script:ManifestPath = Get-TestModuleManifestPath
  Import-Module $script:ManifestPath -Force
  $script:Csv = Get-TestCsvPath
}

AfterAll {
  Remove-Module PSSQLBulkCopy -Force -ErrorAction SilentlyContinue
}

Describe 'モジュールマニフェスト' -Tag 'Module' {
  It '発行したマニフェストは PowerShell 7.6 以上を要求する' {
    $manifest = Test-ModuleManifest -Path $script:ManifestPath -ErrorAction Stop
    $manifest.PowerShellVersion | Should -Be ([version]'7.6')
    $manifest.Version.Major | Should -Be 2
  }

  It 'ホスト提供の PowerShell API を同梱しない' {
    $root = Split-Path $script:ManifestPath
    Get-ChildItem $root -Recurse -Filter System.Management.Automation.dll | Should -BeNullOrEmpty
  }

  It '公開コマンドレットは Invoke-SqlBulkCopy のみである' {
    $commands = Get-Command -Module PSSQLBulkCopy
    $commands.Name | Should -Be @('Invoke-SqlBulkCopy')
  }
}

Describe 'Invoke-SqlBulkCopy のパラメーター' -Tag 'Module' {
  It 'ServerInstance の既定値は実行端末のコンピューター名である' {
    [PSSQLBulkCopy.InvokeSqlBulkCopyCmdlet]::new().ServerInstance | Should -Be ([Environment]::MachineName)
  }

  It 'ConnectionTimeout の既定値は 15 秒である' {
    [PSSQLBulkCopy.InvokeSqlBulkCopyCmdlet]::new().ConnectionTimeout | Should -Be 15
  }

  It 'ServerInstance を省略してもパラメーター検証エラーにならない' {
    $bad = Join-Path $TestDrive 'bad.csv'
    Set-Content -Path $bad -Value @('A', 'int')
    $err = Get-ThrownException { Invoke-SqlBulkCopy -Database d -Username u -Password p -TableName t -CsvFilePath $bad -ErrorAction Stop }
    $err | Should -Not -BeNullOrEmpty
    $err | Should -Not -BeOfType [System.Management.Automation.ParameterBindingException]
  }

  It 'ConnectionTimeout が <Value> の場合は範囲外としてエラーになる' -ForEach @(
    @{ Value = -1 }, @{ Value = 65535 }
  ) {
    $err = Get-ThrownException { Invoke-SqlBulkCopy -Database d -Username u -Password p -TableName t -CsvFilePath $script:Csv -ConnectionTimeout $Value -ErrorAction Stop }
    $err | Should -BeOfType [System.Management.Automation.ParameterBindingException]
  }

  It 'ConnectionTimeout の境界値 <Value> はパラメーター検証を通過する' -ForEach @(
    @{ Value = 0 }, @{ Value = 65534 }
  ) {
    # 不正な CSV を渡し、検証通過後に接続前の CSV 検証エラーで止まることを確かめる
    $bad = Join-Path $TestDrive 'bad.csv'
    Set-Content -Path $bad -Value @('A', 'int')
    $err = Get-ThrownException { Invoke-SqlBulkCopy -Database d -Username u -Password p -TableName t -CsvFilePath $bad -ConnectionTimeout $Value -ErrorAction Stop }
    $err | Should -Not -BeNullOrEmpty
    $err | Should -Not -BeOfType [System.Management.Automation.ParameterBindingException]
  }

  It '必須パラメーター <Name> を省略するとエラーになる' -ForEach @(
    @{ Name = 'Database' }, @{ Name = 'Username' }, @{ Name = 'Password' }, @{ Name = 'TableName' }, @{ Name = 'CsvFilePath' }
  ) {
    (Get-Command Invoke-SqlBulkCopy).Parameters[$Name].Attributes.Where({ $_ -is [System.Management.Automation.ParameterAttribute] }).Mandatory |
      Should -BeTrue
  }

  It '型名 <SqlType> は接続前に未対応型として拒否される' -ForEach @(
    @{ SqlType = 'xml ?' }, @{ SqlType = 'bit ?' }
  ) {
    $bad = Join-Path $TestDrive 'invalid-type.csv'
    Set-Content -Path $bad -Value @('A', $SqlType, 'DBNULL') -Encoding UTF8
    $err = Get-ThrownException { Invoke-SqlBulkCopy -ServerInstance '192.0.2.1' -Database d -Username u -Password p -TableName t -CsvFilePath $bad -ErrorAction Stop }
    $err.GetBaseException() | Should -BeOfType ([System.Collections.Generic.KeyNotFoundException])
  }

  It 'CSV が 3 行未満の場合は接続せずに失敗する' {
    $bad = Join-Path $TestDrive 'short.csv'
    Set-Content -Path $bad -Value @('A', 'int')
    { Invoke-SqlBulkCopy -ServerInstance '192.0.2.1' -Database d -Username u -Password p -TableName t -CsvFilePath $bad -ErrorAction Stop } |
      Should -Throw
  }
}

Describe 'ヘルプ表示' -Tag 'Module' {
  It 'Get-Help でパラメーターの説明が表示される' {
    $help = Get-Help Invoke-SqlBulkCopy -Full
    $help | Should -Not -BeNullOrEmpty
    $help.Name | Should -Be 'Invoke-SqlBulkCopy'
  }
}
