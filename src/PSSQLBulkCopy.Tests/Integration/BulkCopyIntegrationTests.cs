using System;
using System.Collections;
using System.IO;
using System.Management.Automation;
using System.Text;
using PSSQLBulkCopy.Tests.Support;
using Shouldly;
using Xunit;

namespace PSSQLBulkCopy.Tests.Integration;

/// <summary>
/// SQL Server on Linux コンテナに対して Invoke-SqlBulkCopy を実行して振る舞いを確かめる。
/// </summary>
[Trait("Category", "Integration")]
[Collection(SqlServerCollection.Name)]
public sealed class BulkCopyIntegrationTests : IDisposable
{
  private readonly SqlServerFixture _sql;
  private readonly string _directory = Directory.CreateTempSubdirectory().FullName;

  public BulkCopyIntegrationTests(SqlServerFixture sql) => _sql = sql;

  public void Dispose() => Directory.Delete(_directory, recursive: true);

  private string WriteCsv(params string[] lines)
  {
    var path = Path.Combine(_directory, Guid.NewGuid().ToString("N") + ".csv");
    File.WriteAllLines(path, lines, new UTF8Encoding(false));
    return path;
  }

  private CmdletHost.Result Run(string table, string csvPath, int? connectionTimeout = null)
  {
    var parameters = new Hashtable
    {
      ["ServerInstance"] = _sql.ServerInstance,
      ["Database"] = _sql.Database,
      ["Username"] = _sql.Username,
      ["Password"] = _sql.Password,
      ["TableName"] = table,
      ["CsvFilePath"] = csvPath,
    };
    if (connectionTimeout is not null)
      parameters["ConnectionTimeout"] = connectionTimeout.Value;
    return CmdletHost.Invoke(parameters);
  }

  [Fact]
  public void 正常なCSVを単一トランザクションで登録しコミットされる()
  {
    var table = SqlServerFixture.NewTableName();
    _sql.Execute($"CREATE TABLE {table} (Id int NOT NULL, Name nvarchar(50) NOT NULL, Age int NOT NULL, IsMale bit NULL)");

    var result = Run(table, Path.Combine("TestData", "Person.csv"));

    result.Error.ShouldBeNull();
    result.Output.ShouldBeEmpty();
    _sql.Scalar($"SELECT COUNT(*) FROM {table}").ShouldBe(3);
    _sql.Scalar($"SELECT Name FROM {table} WHERE Id = 2").ShouldBe("Jiro");
    _sql.Scalar($"SELECT IsMale FROM {table} WHERE Id = 2").ShouldBe(false);
    _sql.Scalar($"SELECT IsMale FROM {table} WHERE Id = 3").ShouldBeNull();
  }

  [Fact]
  public void 主キー重複で既存行を保持し先行する追加行も取り消す()
  {
    var table = SqlServerFixture.NewTableName();
    _sql.Execute($"CREATE TABLE {table} (Id int NOT NULL PRIMARY KEY, Name nvarchar(50) NOT NULL)");
    _sql.Execute($"INSERT INTO {table} VALUES (1, N'Alice'), (2, N'Bob')");
    var snapshot = $"SELECT (SELECT Id, Name FROM {table} ORDER BY Id FOR JSON PATH)";
    var before = _sql.Scalar(snapshot).ShouldBeOfType<string>();

    var result = Run(table, WriteCsv("Id,Name", "int,nvarchar", "3,Carol", "2,Changed"));

    // コマンドレットが使用する System.Data.SqlClient の主キー違反を識別する。
#pragma warning disable CS0618
    var error = CmdletHost.Find<System.Data.SqlClient.SqlException>(result.Error);
#pragma warning restore CS0618
    error.ShouldNotBeNull().Number.ShouldBe(2627);
    _sql.Scalar(snapshot).ShouldBe(before);
  }

  [Fact]
  public void 途中の行で失敗した場合は先行行を含めて全件ロールバックされる()
  {
    var table = SqlServerFixture.NewTableName();
    _sql.Execute($"CREATE TABLE {table} (Id int NOT NULL PRIMARY KEY, Name nvarchar(50) NOT NULL)");
    var csv = WriteCsv("Id,Name", "int,nvarchar", "1,A", "2,B", "1,C");

    var result = Run(table, csv);

    result.Error.ShouldNotBeNull();
    _sql.Scalar($"SELECT COUNT(*) FROM {table}").ShouldBe(0);
  }

  [Fact]
  public void 失敗後にCSVを修正して再実行すると全件登録できる()
  {
    var table = SqlServerFixture.NewTableName();
    _sql.Execute($"CREATE TABLE {table} (Id int NOT NULL PRIMARY KEY, Name nvarchar(50) NOT NULL)");

    Run(table, WriteCsv("Id,Name", "int,nvarchar", "1,A", "1,B")).Error.ShouldNotBeNull();
    var retry = Run(table, WriteCsv("Id,Name", "int,nvarchar", "1,A", "2,B"));

    retry.Error.ShouldBeNull();
    _sql.Scalar($"SELECT COUNT(*) FROM {table}").ShouldBe(2);
  }

  [Fact]
  public void UTF8の日本語データが文字化けせず登録される()
  {
    var table = SqlServerFixture.NewTableName();
    _sql.Execute($"CREATE TABLE {table} (Id int NOT NULL, Name nvarchar(50) NOT NULL)");

    var result = Run(table, WriteCsv("Id,Name", "int,nvarchar", "1,山田太郎"));

    result.Error.ShouldBeNull();
    _sql.Scalar($"SELECT Name FROM {table}").ShouldBe("山田太郎");
  }

  [Theory]
  [InlineData(0)]
  [InlineData(65534)]
  public void ConnectionTimeoutの境界値でも接続して登録できる(int timeout)
  {
    var table = SqlServerFixture.NewTableName();
    _sql.Execute($"CREATE TABLE {table} (Id int NOT NULL)");

    var result = Run(table, WriteCsv("Id", "int", "1"), timeout);

    result.Error.ShouldBeNull();
    _sql.Scalar($"SELECT COUNT(*) FROM {table}").ShouldBe(1);
  }

  [Fact]
  public void パスワードが誤っている場合は接続エラーになり出力にパスワードが含まれない()
  {
    var table = SqlServerFixture.NewTableName();
    _sql.Execute($"CREATE TABLE {table} (Id int NOT NULL)");
    var parameters = new Hashtable
    {
      ["ServerInstance"] = _sql.ServerInstance,
      ["Database"] = _sql.Database,
      ["Username"] = _sql.Username,
      ["Password"] = "wrong-Password-1",
      ["TableName"] = table,
      ["CsvFilePath"] = WriteCsv("Id", "int", "1"),
    };

    var result = CmdletHost.Invoke(parameters);

    result.Error.ShouldNotBeNull();
    result.Error!.ToString().ShouldNotContain("wrong-Password-1");
    _sql.Scalar($"SELECT COUNT(*) FROM {table}").ShouldBe(0);
  }

  // datetimeoffset は同一時点が UTC に正規化されて登録される（オフセット自体は保持されない）。
  // 列定義, CSV型名, CSV値, 登録後の取得式（{0}=列名）, 期待する文字列
  [Theory]
  [InlineData("bigint", "bigint", "9223372036854775807", "CAST({0} AS nvarchar(max))", "9223372036854775807")]
  [InlineData("binary(4)", "binary", "0x01020304", "CONVERT(varchar(max), {0}, 2)", "01020304")]
  [InlineData("xml", " xml? ", "<a>1</a>", "CAST({0} AS nvarchar(max))", "<a>1</a>")]
  [InlineData("bit", " bit? ", "2", "CAST({0} AS nvarchar(max))", "1")]
  [InlineData("bit", "bit", "1", "CAST({0} AS nvarchar(max))", "1")]
  [InlineData("char(5)", "char", "abc", "RTRIM({0})", "abc")]
  [InlineData("datetime", "datetime", "2024-01-02 03:04:05", "CONVERT(nvarchar(30), {0}, 120)", "2024-01-02 03:04:05")]
  [InlineData("decimal(10,2)", "decimal", "123.45", "CAST({0} AS nvarchar(max))", "123.45")]
  [InlineData("float", "float", "1.5", "CAST({0} AS nvarchar(max))", "1.5")]
  [InlineData("image", "image", "0xAABB", "CONVERT(varchar(max), CAST({0} AS varbinary(max)), 2)", "AABB")]
  [InlineData("int", "int", "-42", "CAST({0} AS nvarchar(max))", "-42")]
  [InlineData("money", "money", "10.5", "CAST({0} AS nvarchar(max))", "10.50")]
  [InlineData("nchar(5)", "nchar", "あいう", "RTRIM({0})", "あいう")]
  [InlineData("ntext", "ntext", "長い文章", "CAST({0} AS nvarchar(max))", "長い文章")]
  [InlineData("nvarchar(20)", "nvarchar", "山田太郎", "{0}", "山田太郎")]
  [InlineData("real", "real", "2.5", "CAST({0} AS nvarchar(max))", "2.5")]
  [InlineData("uniqueidentifier", "uniqueidentifier", "6f9619ff-8b86-d011-b42d-00c04fc964ff", "LOWER(CAST({0} AS nvarchar(max)))", "6f9619ff-8b86-d011-b42d-00c04fc964ff")]
  [InlineData("smalldatetime", "smalldatetime", "2024-01-02 03:04:00", "CONVERT(nvarchar(30), {0}, 120)", "2024-01-02 03:04:00")]
  [InlineData("smallint", "smallint", "32767", "CAST({0} AS nvarchar(max))", "32767")]
  [InlineData("smallmoney", "smallmoney", "3.25", "CAST({0} AS nvarchar(max))", "3.25")]
  [InlineData("text", "text", "abc", "CAST({0} AS varchar(max))", "abc")]
  [InlineData("tinyint", "tinyint", "255", "CAST({0} AS nvarchar(max))", "255")]
  [InlineData("varbinary(8)", "varbinary", "0xCAFE", "CONVERT(varchar(max), {0}, 2)", "CAFE")]
  [InlineData("varchar(10)", "varchar", "abc", "{0}", "abc")]
  [InlineData("sql_variant", "variant", "abc", "CAST({0} AS nvarchar(max))", "abc")]
  [InlineData("xml", "xml", "<root><child>1</child></root>", "CAST({0} AS nvarchar(max))", "<root><child>1</child></root>")]
  [InlineData("date", "date", "2024-01-02", "CONVERT(nvarchar(30), {0}, 23)", "2024-01-02")]
  [InlineData("time", "time", "12:34:56", "CONVERT(nvarchar(30), {0}, 108)", "12:34:56")]
  [InlineData("datetime2", "datetime2", "2024-01-02 03:04:05", "CONVERT(nvarchar(30), {0}, 120)", "2024-01-02 03:04:05")]
  [InlineData("datetimeoffset", "datetimeoffset", "2024-01-02T03:04:05+09:00", "CONVERT(nvarchar(40), SWITCHOFFSET({0}, '+00:00'), 127)", "2024-01-01T18:04:05Z")]
  public void サポート対象のデータ型を登録できる(string columnType, string csvType, string value, string selectFormat, string expected)
  {
    var table = SqlServerFixture.NewTableName();
    _sql.Execute($"CREATE TABLE {table} (C {columnType} NULL)");

    var result = Run(table, WriteCsv("C", csvType, value));

    result.Error.ShouldBeNull();
    _sql.Scalar($"SELECT {string.Format(selectFormat, "C")} FROM {table}").ShouldBe(expected);
  }

  [Fact]
  public void timestamp型の列を含むテーブルは対象外である()
  {
    // timestamp(rowversion) は自動採番列でありバルクコピーで値を書き込めないため、型マッピングのみをサポートする。
    TypeMapper.GetType("timestamp").ShouldBe(typeof(byte[]));
  }
}