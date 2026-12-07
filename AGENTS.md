# AGENTS.md

PSSQLBulkCopy is a PowerShell module (C#, `netstandard2.0`) that wraps `SqlBulkCopy`.
`Invoke-SqlBulkCopy` loads a typed CSV into a SQL Server table inside a single transaction.

Docs (`docs/*.md`, `README.md`) are written in Japanese. This file is English.
Design docs: `docs/requirements.md`, `docs/specification.md`, `docs/architecture.md`, `docs/tests.md`.
`docs/tests.md` is the source of truth for test levels and quality gates.

## Layout

```
src/
  PSSQLBulkCopy/          module (cmdlet, CSV->DataTable conversion, type mapping, .psd1)
  PSSQLBulkCopy.Tests/    xUnit + Pester + TestData/ + stryker-config.json
  PSSQLBulkCopy.slnx
.github/workflows/quality.yml   CI quality gates
dotnet-tools.json               Stryker.NET, ReportGenerator
```

- `IEnumerableExtensions.cs` (CSV conversion) and `TypeMapper.cs` must stay free of PowerShell, SQL and file I/O. The cmdlet is the only layer that touches them. Stryker mutates exactly these two files.
- The CSV is converted to a `DataTable` **before** the DB connection is opened, so CSV errors never reach the network.

## Commands

Always run commands through the `Makefile` (repo root); do not retype the underlying `dotnet`/`pwsh` commands.
The Makefile is for local development only; CI (`.github/workflows/quality.yml`) does not use it.
Run `make help` for the full list.

| Target | Purpose |
| --- | --- |
| `make setup` | Restore dotnet tools, install Pester and PSScriptAnalyzer (first run) |
| `make format` / `make format-check` | Apply / verify `dotnet format` |
| `make build` | Release build with warnings as errors |
| `make test-unit` | Unit tests (no Docker) |
| `make test-integration` | Integration tests (needs Docker) |
| `make coverage-check` | Merged coverage thresholds (after the two test targets) |
| `make test-module` | Pester module tests only (no Docker) |
| `make test-scenario` | All Pester tests (needs Docker) |
| `make lint-module` | `Test-ModuleManifest` + PSScriptAnalyzer |
| `make mutation` | Stryker.NET |
| `make audit` | Vulnerable dependency audit |
| `make quality` | Every gate in order (needs Docker) |

Add new commands as Makefile targets (with a `## description` so `make help` lists them); do not add helper scripts.

Gate thresholds: line coverage >= 80%, branch >= 70% (unit + integration combined), mutation score >= 80%, no Critical/High vulnerable packages.
Integration and scenario tests start a real SQL Server 2022 container (never mock SQL Server). Credentials and ports are generated at startup.
Pester and PSScriptAnalyzer are not preinstalled: `Install-Module Pester -MinimumVersion 5.0`, `Install-Module PSScriptAnalyzer`.

## Test conventions

- Assertions use **Shouldly** (`x.ShouldBe(y)`, `Should.Throw<T>(...)`), not `Assert.*`. xUnit is only the runner (`[Fact]`/`[Theory]`).
- Integration tests carry `[Trait("Category", "Integration")]` and share one container via `SqlServerFixture` (collection `SqlServer`). Unit tests have no category.
- `CmdletHost` runs the cmdlet inside a hosted PowerShell runspace (`Microsoft.PowerShell.SDK`). Use it instead of re-implementing the bulk copy flow.
- Unit tests that must not connect use an unreachable address (`192.0.2.1`) with an invalid CSV; failure must come from CSV validation.
- Test method names are Japanese sentences describing behavior.

## Gotchas

- **`Microsoft.PowerShell.SDK` is pinned to 7.6.10.** 7.7.x targets net11.0 and will not restore into the net10.0 test project.
- **`xml` columns are passed to `SqlBulkCopy` as `string`.** `XmlElement` and `SqlXml` both fail with `InvalidCastException`. The value is only validated as well-formed XML with DTD prohibited (XXE protection).
- `datetimeoffset` is stored normalized to UTC (offset is not preserved). `timestamp` (rowversion) cannot be written; only its type mapping is tested.
- Non-`IConvertible` targets (`Guid`, `TimeSpan`, `DateTimeOffset`, `byte[]`) are parsed explicitly; `Convert.ChangeType` cannot handle them. Culture-sensitive parses use `InvariantCulture`.
- Pester scripts must run on Windows PowerShell 5.1: keep the UTF-8 BOM on `.ps1`/`.psd1` files containing Japanese, use two-argument `Join-Path`, and never name a variable `$Args`. Splat from a plain local variable (`@params`), not `@script:x`.
- `src/PSSQLBulkCopy/TypeMapper.cs` is CRLF with a BOM; other sources are LF. Preserve line endings when editing (do not round-trip through tools that normalize them), otherwise the diff becomes the whole file.
- Existing sources have no trailing newline; `.editorconfig` sets `insert_final_newline = false`. Run `dotnet format` before committing.
- The Windows CI runner cannot start Linux containers, so Windows PowerShell 5.1 only runs `Module.Tests.ps1` (no DB).
- On Apple Silicon the SQL Server image runs under amd64 emulation; the first container start is slow.
- Inside a sandboxed shell, NuGet/PSGallery access and writes to `~/.nuget` fail; these commands need network and cache access.

## Git

- Commit messages end with the agent trailer from the user's global instructions (e.g. `Co-Authored-By: Claude Code <noreply@anthropic.com>`).
- Reference the issue number in commit messages and PR titles (`(#9)`).
- Workflow file is `quality.yml` (named by purpose, not `ci.yml`).
