BeforeAll {
  . (Join-Path $PSScriptRoot 'TestHelper.ps1')
}

Describe '接続タイムアウト境界値の再試行' {
  BeforeEach {
    Mock Start-Sleep {}
    $script:calls = 0
  }

  It '0 で失敗が続くと3回目の例外を報告する' {
    $failure = Get-ThrownException {
      Invoke-TimeoutBoundaryTest -ConnectionTimeout 0 -Action {
        $script:calls++
        throw [ObjectDisposedException]::new("attempt-$script:calls")
      }
    }
    $script:calls | Should -Be 3
    $failure.ObjectName | Should -Be 'attempt-3'
    Should -Invoke Start-Sleep -Times 2 -Exactly
  }

  It '0 で内部例外が対象なら再試行し、成功時に終了する' {
    Invoke-TimeoutBoundaryTest -ConnectionTimeout 0 -Action {
      $script:calls++
      if ($script:calls -eq 1) {
        $disposed = [ObjectDisposedException]::new('connection')
        throw [Exception]::new('outer', [IO.IOException]::new('inner', $disposed))
      }
    }
    $script:calls | Should -Be 2
    Should -Invoke Start-Sleep -Times 1 -Exactly
  }

  It '<Timeout> では <Reason> を初回で報告する' -ForEach @(
    @{ Timeout = 65534; Reason = '既知の例外'; Failure = [ObjectDisposedException]::new('connection') }
    @{ Timeout = 0; Reason = '例外名を含む別の例外'; Failure = [Exception]::new('ObjectDisposedException') }
  ) {
    $actual = Get-ThrownException {
      Invoke-TimeoutBoundaryTest -ConnectionTimeout $Timeout -Action {
        $script:calls++
        throw $Failure
      }
    }
    $script:calls | Should -Be 1
    [object]::ReferenceEquals($actual, $Failure) | Should -BeTrue
    Should -Invoke Start-Sleep -Times 0 -Exactly
  }

  It '再試行で別の例外が発生したらその例外を報告する' {
    $failure = Get-ThrownException {
      Invoke-TimeoutBoundaryTest -ConnectionTimeout 0 -Action {
        $script:calls++
        if ($script:calls -eq 1) { throw [ObjectDisposedException]::new('connection') }
        throw [UnauthorizedAccessException]::new('denied')
      }
    }
    $script:calls | Should -Be 2
    $failure | Should -BeOfType ([UnauthorizedAccessException])
    Should -Invoke Start-Sleep -Times 1 -Exactly
  }
}
