using System;
using System.Data;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Xml;
using Shouldly;
using Xunit;

namespace PSSQLBulkCopy.Tests;

public class CsvConversionTests
{
  private static DataTable Convert(params string[] lines) => lines.ToDataTableFromCsvLines();

  [Theory]
  [InlineData("xml ?", "<a>")]
  [InlineData("bit ?", "true")]
  [InlineData(" int\t? ", "DBNULL")]
  public void NULL許容記号の直前に空白があれば値に関係なく型名エラーになる(string type, string value)
  {
    Should.Throw<System.Collections.Generic.KeyNotFoundException>(() => Convert("A", type, value));
  }

  [Fact]
  public void NULL許容型の外側に空白があってもXML検証とbit整数変換を適用する()
  {
    Should.Throw<System.Xml.XmlException>(() => Convert("A", " xml? ", "<a>"));
    Should.Throw<FormatException>(() => Convert("A", " bit? ", "true"));
    using var table = Convert("A,B", " xml? , bit? ", "<a/>,2");
    table.Rows[0][0].ShouldBe("<a/>");
    table.Rows[0][1].ShouldBe(true);
  }

  [Fact]
  public void 行数が3行未満の場合はInvalidOperationExceptionになる()
  {
    Should.Throw<InvalidOperationException>(() => Convert("Id,Name", "int,nvarchar"));
  }

  [Fact]
  public void カラム名行と型名行の項目数が異なる場合はInvalidOperationExceptionになる()
  {
    Should.Throw<InvalidOperationException>(() => Convert("Id,Name", "int", "1,Taro"));
  }

  [Fact]
  public void カラム名行と値行の項目数が異なる場合はInvalidOperationExceptionになる()
  {
    var exception = Should.Throw<InvalidOperationException>(() => Convert("Id,Name", "int,nvarchar", "1"));
    exception.Message.ShouldContain("1");
  }

  [Theory]
  [InlineData("udt")]
  [InlineData("int??")]
  [InlineData("i?nt?")]
  [InlineData("i?nt")]
  public void 未対応の型名はKeyNotFoundExceptionになる(string sqlType)
  {
    Should.Throw<System.Collections.Generic.KeyNotFoundException>(() => Convert("Id", sqlType, "1"));
  }

  [Fact]
  public void サンプルCSVをDataTableへ変換できる()
  {
    var table = File.ReadAllLines(Path.Combine("TestData", "Person.csv")).ToDataTableFromCsvLines();

    table.Columns.Cast<DataColumn>().Select(c => c.ColumnName).ShouldBe(new[] { "Id", "Name", "Age", "IsMale" });
    table.Columns.Cast<DataColumn>().Select(c => c.DataType).ShouldBe(new[] { typeof(int), typeof(string), typeof(int), typeof(bool) });
    table.Rows.Count.ShouldBe(3);
    table.Rows[0]["Id"].ShouldBe(1);
    table.Rows[0]["Name"].ShouldBe("Taro");
    table.Rows[0]["IsMale"].ShouldBe(true);
    table.Rows[1]["IsMale"].ShouldBe(false);
    table.Rows[2]["IsMale"].ShouldBe(DBNull.Value);
  }

  [Fact]
  public void 型名の末尾がクエスチョンの列はNULL許容になる()
  {
    var table = Convert("A,B", "int?,int", "1,2");

    table.Columns["A"]!.AllowDBNull.ShouldBeTrue();
    table.Columns["B"]!.AllowDBNull.ShouldBeFalse();
    table.Columns["A"]!.DataType.ShouldBe(typeof(int));
  }

  [Theory]
  [InlineData("DBNULL")]
  [InlineData("dbnull")]
  [InlineData(" DbNull ")]
  public void DBNULLは大文字小文字と前後空白を問わずDBNullへ変換される(string text)
  {
    var table = Convert("A", "int?", text);

    table.Rows[0]["A"].ShouldBe(DBNull.Value);
  }

  [Fact]
  public void NULL非許容列のDBNULLは拒否される()
  {
    Should.Throw<NoNullAllowedException>(() => Convert("A", "int", "DBNULL"));
  }

  [Theory]
  [InlineData("1", true)]
  [InlineData("0", false)]
  public void bit型は数値から真偽値へ変換される(string text, bool expected)
  {
    var table = Convert("A", "bit", text);

    table.Rows[0]["A"].ShouldBe(expected);
  }

  [Fact]
  public void 型名の前後空白はトリムされる()
  {
    var table = Convert("A", " int ", "5");

    table.Rows[0]["A"].ShouldBe(5);
  }

  [Fact]
  public void 値行が複数ある場合はすべて変換される()
  {
    var table = Convert("A", "int", "1", "2", "3");

    table.Rows.Cast<DataRow>().Select(r => r["A"]).ShouldBe(new object[] { 1, 2, 3 });
  }

  public static TheoryData<string, string, object> ValueConversions() => new()
  {
    { "bigint", "9223372036854775807", 9223372036854775807L },
    { "int", "-42", -42 },
    { "smallint", "32767", (short)32767 },
    { "tinyint", "255", (byte)255 },
    { "nvarchar", "山田太郎", "山田太郎" },
    { "varchar", "abc", "abc" },
    { "float", "1.5", 1.5d },
    { "real", "2.5", 2.5f },
    { "decimal", "123.45", 123.45m },
    { "money", "10.5", 10.5m },
    { "datetime", "2024-01-02 03:04:05", new DateTime(2024, 1, 2, 3, 4, 5) },
    { "date", "2024-01-02", new DateTime(2024, 1, 2) },
    { "uniqueidentifier", "6f9619ff-8b86-d011-b42d-00c04fc964ff", new Guid("6f9619ff-8b86-d011-b42d-00c04fc964ff") },
    { "binary", "0x0102FF", new byte[] { 1, 2, 255 } },
    { "varbinary", "0102ff", new byte[] { 1, 2, 255 } },
    { "time", "12:34:56", new TimeSpan(12, 34, 56) },
    { "datetimeoffset", "2024-01-02T03:04:05+09:00", new DateTimeOffset(2024, 1, 2, 3, 4, 5, TimeSpan.FromHours(9)) },
    { "variant", "anything", "anything" },
  };

  public static TheoryData<string, string, object> CultureConversions => new()
  {
    { "bit", "+1", true },
    { "decimal", "1.25", 1.25m },
    { "date", "01/02/2024", new DateTime(2024, 1, 2) },
  };

  [Theory]
  [MemberData(nameof(CultureConversions))]
  public void 値変換は実行環境のカルチャーに依存しない(string sqlType, string text, object expected)
  {
    var previous = CultureInfo.CurrentCulture;
    var culture = (CultureInfo)CultureInfo.InvariantCulture.Clone();
    culture.NumberFormat.PositiveSign = "plus";
    culture.NumberFormat.NumberDecimalSeparator = ",";
    culture.NumberFormat.NumberGroupSeparator = ".";
    culture.DateTimeFormat.ShortDatePattern = "dd/MM/yyyy";
    try
    {
      CultureInfo.CurrentCulture = culture;
      var table = Convert("A", sqlType, text);
      table.Rows[0]["A"].ShouldBe(expected);
    }
    finally
    {
      CultureInfo.CurrentCulture = previous;
    }
  }

  [Theory]
  [MemberData(nameof(ValueConversions))]
  public void 各データ型の値が期待する_NET型へ変換される(string sqlType, string text, object expected)
  {
    var previous = CultureInfo.CurrentCulture;
    CultureInfo.CurrentCulture = CultureInfo.InvariantCulture;
    try
    {
      var table = Convert("A", sqlType, text);

      table.Rows[0]["A"].ShouldBe(expected);
    }
    finally
    {
      CultureInfo.CurrentCulture = previous;
    }
  }

  [Fact]
  public void xml型は整形式を検証したうえで文字列のまま保持される()
  {
    var table = Convert("A", "xml", "<root><child>1</child></root>");

    table.Rows[0]["A"].ShouldBe("<root><child>1</child></root>");
  }

  [Fact]
  public void xml型の不整形な値はXmlExceptionになる()
  {
    Should.Throw<XmlException>(() => Convert("A", "xml", "<root>"));
  }

  [Fact]
  public void xml型のDTDは禁止される()
  {
    const string xxe = "<!DOCTYPE r [<!ENTITY x SYSTEM \"file:///etc/passwd\">]><r>&x;</r>";

    Should.Throw<XmlException>(() => Convert("A", "xml", xxe));
  }

  [Fact]
  public void 奇数桁の16進数文字列はFormatExceptionになる()
  {
    Should.Throw<FormatException>(() => Convert("A", "varbinary", "0x123"));
  }

  [Fact]
  public void 数値として解釈できない値はFormatExceptionになる()
  {
    Should.Throw<FormatException>(() => Convert("A", "int", "abc"));
  }
}