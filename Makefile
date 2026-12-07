# Single entry point for build, test and quality gates (see docs/tests.md).
# Local development only: CI (.github/workflows/quality.yml) does not use this file.
# Run `make help` to list targets.
# Recipes run in PowerShell (pwsh) on every OS so the same file works on Windows (GNU make) and Unix.
# Write recipes in PowerShell syntax: no sh/grep/awk/rm.

SHELL        := pwsh
.SHELLFLAGS  := -NoProfile -Command

SOLUTION := src/PSSQLBulkCopy.slnx
PROJECT  := src/PSSQLBulkCopy/PSSQLBulkCopy.csproj
MODULE   := artifacts/PSSQLBulkCopy
PESTER   := src/PSSQLBulkCopy.Tests/Scenarios
COVERAGE := "--collect:XPlat Code Coverage"

.DEFAULT_GOAL := help
.PHONY: help setup format format-check build test-unit test-integration coverage-check \
        publish lint-module test-module test-scenario mutation audit quality clean

help: ## List targets
	@Select-String -Path $(MAKEFILE_LIST) -Pattern '^([a-zA-Z_-]+):.*## (.*)$$' | ForEach-Object { '  {0,-18} {1}' -f $$_.Matches[0].Groups[1].Value, $$_.Matches[0].Groups[2].Value }

setup: ## Restore dotnet tools and install Pester / PSScriptAnalyzer
	dotnet tool restore
	Install-Module Pester -MinimumVersion 5.0 -Force -SkipPublisherCheck -Scope CurrentUser; Install-Module PSScriptAnalyzer -Force -Scope CurrentUser

format: ## Apply dotnet format
	dotnet format $(SOLUTION)

format-check: ## Gate 1: formatting
	dotnet format $(SOLUTION) --verify-no-changes

build: ## Gate 2: Release build, warnings as errors
	dotnet build $(SOLUTION) --configuration Release -warnaserror

test-unit: build ## Gate 3: unit tests (no Docker)
	dotnet test $(SOLUTION) --configuration Release --no-build --filter "Category!=Integration" $(COVERAGE) --results-directory coverage/unit

test-integration: build ## Gate 4: integration tests (needs Docker)
	dotnet test $(SOLUTION) --configuration Release --no-build --filter "Category=Integration" $(COVERAGE) --results-directory coverage/integration

coverage-check: ## Gate 3/4: merged coverage thresholds (run after test-unit and test-integration)
	dotnet tool restore
	dotnet tool run reportgenerator "-reports:coverage/**/coverage.cobertura.xml" "-targetdir:coverage/merged" "-reporttypes:Cobertura;TextSummary"
	[xml]$$x = Get-Content coverage/merged/Cobertura.xml; $$l = [double]$$x.DocumentElement.GetAttribute("line-rate") * 100; $$b = [double]$$x.DocumentElement.GetAttribute("branch-rate") * 100; "line: $$l% (min 80%) / branch: $$b% (min 70%)"; if ($$l -lt 80 -or $$b -lt 70) { exit 1 }

publish: ## Publish the module to artifacts/PSSQLBulkCopy
	dotnet publish $(PROJECT) --configuration Release --output $(MODULE)

lint-module: publish ## Gate 2: Test-ModuleManifest and PSScriptAnalyzer
	$$ErrorActionPreference = "Stop"; Test-ModuleManifest -Path $(MODULE)/PSSQLBulkCopy.psd1 | Out-Null; $$r = @("src/PSSQLBulkCopy/PSSQLBulkCopy.psd1", "src/PSSQLBulkCopy.Tests/Scenarios") | ForEach-Object { Invoke-ScriptAnalyzer -Path $$_ -Recurse -Severity Error,Warning }; $$r | Format-Table RuleName,Severity,ScriptName,Line; if ($$r) { exit 1 }

test-module: publish ## Pester module tests only (no Docker)
	Invoke-Pester -Path $(PESTER)/Module.Tests.ps1 -Output Detailed -CI

test-scenario: publish ## Gate 5: all Pester tests (needs Docker)
	Invoke-Pester -Path $(PESTER) -Output Detailed -CI

mutation: ## Gate 6: Stryker.NET mutation testing
	dotnet tool restore
	Set-Location src/PSSQLBulkCopy.Tests; dotnet tool run dotnet-stryker --config-file stryker-config.json

audit: ## Gate 7: vulnerable dependency audit
	@$$report = dotnet list $(SOLUTION) package --vulnerable --include-transitive 2>&1 | Out-String; Write-Host $$report; if ($$report -match '(?m)^\s*>.*(Critical|High)') { [Console]::Error.WriteLine("Critical/High vulnerabilities detected."); exit 1 }

quality: clean format-check build test-unit test-integration coverage-check lint-module test-scenario mutation audit ## All gates (needs Docker)

clean: ## Remove coverage and published artifacts
	Remove-Item -Recurse -Force -ErrorAction Ignore coverage, artifacts; exit 0
