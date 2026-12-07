using System;
using System.Threading.Tasks;
using Microsoft.Data.SqlClient;
using Testcontainers.MsSql;
using Xunit;

namespace PSSQLBulkCopy.Tests.Support;

/// <summary>
/// SQL Server on Linux コンテナを起動・破棄する。資格情報とポートは起動時に動的に決まる。
/// </summary>
public sealed class SqlServerFixture : IAsyncLifetime
{
  private readonly MsSqlContainer _container = new MsSqlBuilder("mcr.microsoft.com/mssql/server:2022-latest").Build();

  public string ServerInstance { get; private set; } = "";
  public string Database => "master";
  public string Username { get; private set; } = "";
  public string Password { get; private set; } = "";

  public async Task InitializeAsync()
  {
    await _container.StartAsync();

    var builder = new SqlConnectionStringBuilder(_container.GetConnectionString());
    ServerInstance = builder.DataSource;
    Username = builder.UserID;
    Password = builder.Password;
  }

  public Task DisposeAsync() => _container.DisposeAsync().AsTask();

  public SqlConnection OpenConnection()
  {
    var connection = new SqlConnection(_container.GetConnectionString());
    connection.Open();
    return connection;
  }

  public void Execute(string sql)
  {
    using var connection = OpenConnection();
    using var command = new SqlCommand(sql, connection);
    command.ExecuteNonQuery();
  }

  public object? Scalar(string sql)
  {
    using var connection = OpenConnection();
    using var command = new SqlCommand(sql, connection);
    var value = command.ExecuteScalar();
    return value is DBNull ? null : value;
  }

  public static string NewTableName() => "T_" + Guid.NewGuid().ToString("N");
}

[CollectionDefinition(Name)]
public sealed class SqlServerCollection : ICollectionFixture<SqlServerFixture>
{
  public const string Name = "SqlServer";
}