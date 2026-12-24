# AGENTS.md

## Key References
- docs/requirements.md, docs/specification.md, docs/architecture.md — requirements, behavior, design. If the code disagrees, the docs win and the code is the bug.
- docs/tests.md — test levels, quality gates and thresholds (source of truth).

## Commands
Always run commands through the Makefile (repo root); do not retype the underlying `dotnet`/`pwsh` commands. `make help` lists targets, `make setup` is the first-run setup, `make quality` runs every gate (needs Docker).
The Makefile is for local development only; CI (`.github/workflows/quality.yml`) does not use it.
Add new commands as Makefile targets with a `## description`. Do not add helper scripts.
Recipes run in `pwsh` (`SHELL := pwsh`) on every OS so GNU make on Windows works without `sh`/`grep`/`rm`. Write recipes in PowerShell syntax, and escape `$` as `$$`.

## Development Rules
- README.md is for end users only. Developer information belongs here, not in the README.
- Name workflow files by purpose (`quality.yml`), not `ci.yml`.
- `IEnumerableExtensions.cs` (CSV conversion) and `TypeMapper.cs` must not depend on PowerShell, SQL or file I/O; only the cmdlet touches them. Stryker mutates exactly these two files.
- The CSV is converted to a `DataTable` before the DB connection opens, so CSV errors never reach the network.
- Never mock SQL Server. Integration and scenario tests use a real SQL Server container with generated credentials and ports.

## Test Conventions
- Assertions use Shouldly (`x.ShouldBe(y)`, `Should.Throw<T>(...)`), not `Assert.*`. xUnit is only the runner.
- Module integration tests (DB-less cmdlet tests) need `[Trait("Category", "ModuleIntegration")]`; software integration tests need `[Trait("Category", "Integration")]` and the `SqlServer` collection; without either trait they run in the unit gate.
- Run the cmdlet through `CmdletHost` (hosted runspace). Do not re-implement the bulk copy flow in tests.
- Tests that must not connect use an unreachable address (`192.0.2.1`) with an invalid CSV, so the failure has to come from CSV validation.

## Gotchas
- `Microsoft.PowerShell.SDK` is pinned to 7.6.10 (verified 2026-12). 7.7.x targets net11.0 and does not restore into the net10.0 test project.
- `xml` columns go to `SqlBulkCopy` as `string`. `XmlElement` and `SqlXml` both fail with `InvalidCastException`. Only well-formedness is checked, with DTD prohibited (XXE protection).
- `datetimeoffset` is stored as UTC (offset is lost). `timestamp` (rowversion) cannot be written; only its type mapping is tested.
- Use PowerShell 7.6 LTS or later for development and Pester. CI tests the 7.6 baseline. Reference System.Management.Automation only at compile time. Never publish the host API assembly with the module.
- `src/PSSQLBulkCopy/TypeMapper.cs` is CRLF with a BOM; the other sources are LF. Preserve line endings when editing, or the diff becomes the whole file.
- PowerShell 7 loads its own bundled `System.Data.SqlClient` 4.6.1.6 (not the module's 4.8.6). On CI (Linux, pwsh 7.6.10) a `ConnectionTimeout 0` connection intermittently fails with `ObjectDisposedException`; only the Pester timeout boundary test with value 0 may retry this exception (including inner exceptions), for at most 3 attempts total. Fail immediately for 65534 or any other exception. Root cause not pinned down; do not "fix" it by changing the cmdlet without a reproduction.
- On Apple Silicon the SQL Server image runs under amd64 emulation, so the first container start is slow.
- NuGet and PSGallery access and writes to `~/.nuget` fail inside the sandbox; those commands need to run outside it.
