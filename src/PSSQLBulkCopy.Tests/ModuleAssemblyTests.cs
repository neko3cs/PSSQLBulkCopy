using System.Reflection;
using System.Runtime.Versioning;
using Shouldly;
using Xunit;

namespace PSSQLBulkCopy.Tests;

public class ModuleAssemblyTests
{
  [Fact]
  public void モジュール本体はNET10を対象とする()
  {
    var target = typeof(TypeMapper).Assembly.GetCustomAttribute<TargetFrameworkAttribute>();
    target.ShouldNotBeNull().FrameworkName.ShouldBe(".NETCoreApp,Version=v10.0");
  }
}