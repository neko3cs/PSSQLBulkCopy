using System;
using System.Collections.Generic;
using Xunit;

namespace PSSQLBulkCopy.Tests;

public class TypeMapperTests
{
  public static IEnumerable<object[]> SupportedTypes() => new[]
  {
    new object[] { "bigint", typeof(long) },
    new object[] { "binary", typeof(byte[]) },
    new object[] { "bit", typeof(bool) },
    new object[] { "char", typeof(string) },
    new object[] { "datetime", typeof(DateTime) },
    new object[] { "decimal", typeof(decimal) },
    new object[] { "float", typeof(double) },
    new object[] { "image", typeof(byte[]) },
    new object[] { "int", typeof(int) },
    new object[] { "money", typeof(decimal) },
    new object[] { "nchar", typeof(string) },
    new object[] { "ntext", typeof(string) },
    new object[] { "nvarchar", typeof(string) },
    new object[] { "real", typeof(float) },
    new object[] { "uniqueidentifier", typeof(Guid) },
    new object[] { "smalldatetime", typeof(DateTime) },
    new object[] { "smallint", typeof(short) },
    new object[] { "smallmoney", typeof(decimal) },
    new object[] { "text", typeof(string) },
    new object[] { "timestamp", typeof(byte[]) },
    new object[] { "tinyint", typeof(byte) },
    new object[] { "varbinary", typeof(byte[]) },
    new object[] { "varchar", typeof(string) },
    new object[] { "variant", typeof(object) },
    new object[] { "xml", typeof(string) },
    new object[] { "date", typeof(DateTime) },
    new object[] { "time", typeof(TimeSpan) },
    new object[] { "datetime2", typeof(DateTime) },
    new object[] { "datetimeoffset", typeof(DateTimeOffset) },
  };

  [Theory]
  [MemberData(nameof(SupportedTypes))]
  public void GetType_サポート対象の型名を対応する_NET型へ解決する(string typeName, Type expected)
  {
    Assert.Equal(expected, TypeMapper.GetType(typeName));
  }

  [Fact]
  public void GetType_サポート対象は29種類である()
  {
    Assert.Equal(29, new List<object[]>(SupportedTypes()).Count);
  }

  [Theory]
  [InlineData(" int")]
  [InlineData("int ")]
  [InlineData("  nvarchar  ")]
  public void GetType_前後の空白をトリムして解決する(string typeName)
  {
    Assert.NotNull(TypeMapper.GetType(typeName));
  }

  [Theory]
  [InlineData("udt")]
  [InlineData("structured")]
  [InlineData("INT")]
  [InlineData("NVarChar")]
  [InlineData("unknown")]
  [InlineData("")]
  public void GetType_未対応の型名はKeyNotFoundExceptionになる(string typeName)
  {
    Assert.Throws<KeyNotFoundException>(() => TypeMapper.GetType(typeName));
  }
}