using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Management.Automation;
using PSSQLBulkCopy.Tests.Support;
using Shouldly;
using Xunit;

namespace PSSQLBulkCopy.Tests;

/// <summary>
/// DB へ接続せずに確認できる Invoke-SqlBulkCopy のパラメーター挙動と、接続前の CSV 検証。
/// </summary>
[Trait("Category", "ModuleIntegration")]
public sealed class CmdletParameterTests : IDisposable
{
  private readonly string _directory = Directory.CreateTempSubdirectory().FullName;

  public void Dispose() => Directory.Delete(_directory, recursive: true);

  private string WriteCsv(params string[] lines)
  {
    var path = Path.Combine(_directory, Guid.NewGuid().ToString("N") + ".csv");
    File.WriteAllLines(path, lines);
    return path;
  }

  // 接続不能なアドレスを指定する。CSV 検証が接続より前に行われれば接続は試行されない。
  private Hashtable Parameters(string csvPath, object? connectionTimeout = null)
  {
    var parameters = new Hashtable
    {
      ["ServerInstance"] = "192.0.2.1",
      ["Database"] = "db",
      ["Username"] = "sa",
      ["Password"] = "pw",
      ["TableName"] = "t",
      ["CsvFilePath"] = csvPath,
    };
    if (connectionTimeout is not null)
      parameters["ConnectionTimeout"] = connectionTimeout;
    return parameters;
  }

  [Fact]
  public void ServerInstanceの既定値は実行端末のコンピューター名である()
  {
    new InvokeSqlBulkCopyCmdlet().ServerInstance.ShouldBe(Environment.MachineName);
  }

  [Fact]
  public void ConnectionTimeoutの既定値は15秒である()
  {
    new InvokeSqlBulkCopyCmdlet().ConnectionTimeout.ShouldBe(15);
  }

  [Theory]
  [InlineData(-1)]
  [InlineData(65535)]
  public void ConnectionTimeoutが範囲外の場合はパラメーター検証エラーになる(int timeout)
  {
    var result = CmdletHost.Invoke(Parameters(WriteCsv("A", "int", "1"), timeout));

    CmdletHost.Find<ParameterBindingException>(result.Error).ShouldNotBeNull();
  }

  [Theory]
  [InlineData(0)]
  [InlineData(65534)]
  public void ConnectionTimeoutの境界値はパラメーター検証を通過する(int timeout)
  {
    // 不正な CSV を渡し、検証通過後に CSV 変換エラーで止まること（接続しないこと）を確かめる
    var result = CmdletHost.Invoke(Parameters(WriteCsv("A", "int"), timeout));

    CmdletHost.Find<ParameterBindingException>(result.Error).ShouldBeNull();
    CmdletHost.Find<InvalidOperationException>(result.Error).ShouldNotBeNull();
  }

  [Theory]
  [InlineData("Database")]
  [InlineData("Username")]
  [InlineData("Password")]
  [InlineData("TableName")]
  [InlineData("CsvFilePath")]
  public void 必須パラメーターを省略した場合はエラーになる(string missing)
  {
    var parameters = Parameters(WriteCsv("A", "int", "1"));
    parameters.Remove(missing);

    var result = CmdletHost.Invoke(parameters);

    result.Error.ShouldNotBeNull();
  }

  [Fact]
  public void CSVが3行未満の場合は接続前にInvalidOperationExceptionで失敗する()
  {
    var result = CmdletHost.Invoke(Parameters(WriteCsv("A", "int")));

    CmdletHost.Find<InvalidOperationException>(result.Error).ShouldNotBeNull();
  }

  [Theory]
  [InlineData("udt")]
  [InlineData("xml ?")]
  [InlineData("bit ?")]
  public void CSVに未対応の型名がある場合は接続前にKeyNotFoundExceptionで失敗する(string type)
  {
    var result = CmdletHost.Invoke(Parameters(WriteCsv("A", type, "1")));

    CmdletHost.Find<KeyNotFoundException>(result.Error).ShouldNotBeNull();
  }

  [Fact]
  public void CSVの値変換に失敗する場合は接続前にFormatExceptionで失敗する()
  {
    var result = CmdletHost.Invoke(Parameters(WriteCsv("A", "int", "abc")));

    CmdletHost.Find<FormatException>(result.Error).ShouldNotBeNull();
  }

  [Fact]
  public void 存在しないCSVファイルを指定した場合はエラーになる()
  {
    var result = CmdletHost.Invoke(Parameters(Path.Combine(_directory, "missing.csv")));

    CmdletHost.Find<FileNotFoundException>(result.Error).ShouldNotBeNull();
  }
}