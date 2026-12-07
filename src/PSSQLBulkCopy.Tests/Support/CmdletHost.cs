using System;
using System.Collections;
using System.Collections.ObjectModel;
using System.Management.Automation;
using System.Management.Automation.Runspaces;

namespace PSSQLBulkCopy.Tests.Support;

/// <summary>
/// PowerShell ランタイム上で Invoke-SqlBulkCopy を実行するテスト用ホスト。
/// </summary>
internal static class CmdletHost
{
  public sealed record Result(Collection<PSObject> Output, Exception? Error);

  public static Result Invoke(IDictionary parameters)
  {
    var state = InitialSessionState.CreateDefault2();
    state.Commands.Add(new SessionStateCmdletEntry("Invoke-SqlBulkCopy", typeof(InvokeSqlBulkCopyCmdlet), null));

    using var powerShell = PowerShell.Create(state);
    powerShell.AddCommand("Invoke-SqlBulkCopy").AddParameters(parameters);

    try
    {
      return new Result(powerShell.Invoke(), null);
    }
    catch (Exception exception)
    {
      return new Result(new Collection<PSObject>(), exception);
    }
  }

  /// <summary>例外の連鎖から指定した型の例外を探す。</summary>
  public static T? Find<T>(Exception? exception) where T : Exception
  {
    for (var current = exception; current is not null; current = current.InnerException)
    {
      if (current is T match)
        return match;
    }
    return null;
  }
}