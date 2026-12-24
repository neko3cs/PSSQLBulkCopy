using System;
using System.Collections.Generic;
using System.Data;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Xml;

namespace PSSQLBulkCopy
{
  public static class IEnumerableExtensions
  {
    public static DataTable ToDataTableFromCsvLines(this IEnumerable<string> items)
    {
      if (items.Count() < 3)
        throw new InvalidOperationException("カラム名行、型名行、値行からなる3行以上のCSVに対応しています。");

      var columnNames = items.First().Split(',');
      var types = items.Skip(1).First().Split(',');

      if (columnNames.Length != types.Length)
        throw new InvalidOperationException("カラム名行と型名行の項目数が異なっています。");

      var table = new DataTable();
      foreach (var i in Enumerable.Range(0, columnNames.Length))
      {
        table.Columns.Add(new DataColumn
        {
          ColumnName = columnNames[i],
          DataType = TypeMapper.GetType(types[i].GetNullableUnderlyingTypeString()),
          AllowDBNull = types[i].IsNullable()
        });
      }
      foreach (var item in items.Skip(2))
      {
        var columns = item.Split(',');
        if (columnNames.Length != columns.Length)
          throw new InvalidOperationException($"カラム名行と値行の項目数が異なっています。: {item}");

        var row = table.NewRow();
        foreach (var i in Enumerable.Range(0, columnNames.Length))
        {
          object value;
          if (columns[i].Trim().ToUpper() is "DBNULL")
          {
            value = DBNull.Value;
          }
          else if (types[i].GetNullableUnderlyingTypeString() is "xml")
          {
            value = ValidateXml(columns[i]);
          }
          else if (types[i].GetNullableUnderlyingTypeString() is "bit")
          {
            value = Convert.ToBoolean(Convert.ToInt16(columns[i], CultureInfo.InvariantCulture));
          }
          else
          {
            value = ConvertValue(columns[i], TypeMapper.GetType(types[i].GetNullableUnderlyingTypeString()));
          }

          row[columnNames[i]] = value ?? DBNull.Value;
        }
        table.Rows.Add(row);
      }

      return table;
    }

    // IConvertible を実装しない型は Convert.ChangeType で変換できないため個別に処理する
    private static object ConvertValue(string text, Type targetType)
    {
      if (targetType == typeof(Guid))
        return Guid.Parse(text.Trim());
      if (targetType == typeof(TimeSpan))
        return TimeSpan.Parse(text.Trim(), CultureInfo.InvariantCulture);
      if (targetType == typeof(DateTimeOffset))
        return DateTimeOffset.Parse(text.Trim(), CultureInfo.InvariantCulture);
      if (targetType == typeof(byte[]))
        return ParseHex(text);
      if (targetType == typeof(object))
        return text;

      return Convert.ChangeType(text, targetType, CultureInfo.InvariantCulture);
    }

    // SqlBulkCopyはxml列に文字列を要求するため、整形式であることだけを検証して文字列のまま渡す。
    // XXE対策: DTDを禁止し、外部リソースを解決しない
    private static string ValidateXml(string text)
    {
      var settings = new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null };
      using (var reader = XmlReader.Create(new StringReader(text), settings))
      {
        while (reader.Read())
        {
        }
      }
      return text;
    }

    // 16進数文字列（先頭の "0x" は任意）をバイト配列へ変換する
    private static byte[] ParseHex(string text)
    {
      var hex = text.Trim();
      if (hex.StartsWith("0x", StringComparison.OrdinalIgnoreCase))
        hex = hex.Substring(2);
      if (hex.Length % 2 != 0)
        throw new FormatException($"16進数文字列の桁数が奇数です。: {text}");

      var bytes = new byte[hex.Length / 2];
      for (var i = 0; i < bytes.Length; i++)
        bytes[i] = byte.Parse(hex.Substring(i * 2, 2), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture);
      return bytes;
    }

    private static bool IsNullable(this string self) =>
      self.Trim().EndsWith("?", StringComparison.Ordinal);
    private static string GetNullableUnderlyingTypeString(this string self)
    {
      var typeName = self.Trim();
      return typeName.IsNullable() ? typeName.Substring(0, typeName.Length - 1) : typeName;
    }
  }
}