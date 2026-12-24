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
.PHONY: help setup format format-check build publish lint-module \
        test-unit test-module-integration test-integration coverage-check \
        test-module test-retry setup-legacy-host test-legacy-import test-scenario mutation audit quality clean

help: ## List targets
	@Select-String -Path $(MAKEFILE_LIST) -Pattern '^([a-zA-Z_-]+):.*## (.*)$$' | ForEach-Object { '  {0,-24} {1}' -f $$_.Matches[0].Groups[1].Value, $$_.Matches[0].Groups[2].Value }

setup: ## Restore dotnet tools and install Pester / PSScriptAnalyzer
	dotnet tool restore
	Install-Module Pester -MinimumVersion 5.0 -Force -SkipPublisherCheck -Scope CurrentUser; Install-Module PSScriptAnalyzer -Force -Scope CurrentUser

format: ## Apply dotnet format
	dotnet format $(SOLUTION)

format-check: ## Gate 1: formatting
	dotnet format $(SOLUTION) --verify-no-changes

build: ## Gate 2: Release build, warnings as errors
	dotnet build $(SOLUTION) --configuration Release -warnaserror

publish: ## Gate 2: publish the module to artifacts/PSSQLBulkCopy
	dotnet publish $(PROJECT) --configuration Release --output $(MODULE)

lint-module: publish ## Gate 2: Test-ModuleManifest and PSScriptAnalyzer
	$$ErrorActionPreference = "Stop"; Test-ModuleManifest -Path $(MODULE)/PSSQLBulkCopy.psd1 | Out-Null; $$r = @("src/PSSQLBulkCopy/PSSQLBulkCopy.psd1", "src/PSSQLBulkCopy.Tests/Scenarios") | ForEach-Object { Invoke-ScriptAnalyzer -Path $$_ -Recurse -Severity Error,Warning }; $$r | Format-Table RuleName,Severity,ScriptName,Line; if ($$r) { exit 1 }

test-unit: build ## Gate 3: unit tests (no Docker)
	dotnet test $(SOLUTION) --configuration Release --no-build --filter "Category!=ModuleIntegration&Category!=Integration" $(COVERAGE) --results-directory coverage/unit

test-module-integration: build ## Gate 4: module integration tests (no Docker)
	dotnet test $(SOLUTION) --configuration Release --no-build --filter "Category=ModuleIntegration" $(COVERAGE) --results-directory coverage/module-integration

test-integration: build ## Gate 5: software integration tests (needs Docker)
	dotnet test $(SOLUTION) --configuration Release --no-build --filter "Category=Integration" $(COVERAGE) --results-directory coverage/integration

coverage-check: ## Gate 3-5: merged coverage thresholds (run after unit, module integration, and software integration tests)
	dotnet tool restore
	dotnet tool run reportgenerator "-reports:coverage/**/coverage.cobertura.xml" "-targetdir:coverage/merged" "-reporttypes:Cobertura;TextSummary"
	[xml]$$x = Get-Content coverage/merged/Cobertura.xml; $$l = [double]$$x.DocumentElement.GetAttribute("line-rate") * 100; $$b = [double]$$x.DocumentElement.GetAttribute("branch-rate") * 100; "line: $$l% (min 80%) / branch: $$b% (min 70%)"; if ($$l -lt 80 -or $$b -lt 70) { exit 1 }

test-retry: ## Pester tests for the timeout retry policy (no Docker)
	pwsh -NoProfile -NonInteractive -Command "Invoke-Pester -Path $(PESTER)/Retry.Tests.ps1 -Output Detailed -CI"

test-module: publish ## Pester module tests only (no Docker)
	pwsh -NoProfile -NonInteractive -Command "Invoke-Pester -Path $(PESTER)/Module.Tests.ps1 -Output Detailed -CI"

setup-legacy-host: ## Install PowerShell 7.5 locally for rejection checks (.NET 9 runtime required)
	dotnet tool install PowerShell --version "7.5.*" --tool-path artifacts/ps75

LEGACY_HOST ?= powershell.exe
test-legacy-import: publish ## Check manifest rejection on 5.1 or 7.5 (set LEGACY_HOST to the old executable)
	$(LEGACY_HOST) -NoProfile -NonInteractive -Command "if ($$PSVersionTable.PSVersion -ge [version]'7.6') { throw 'Expected an older host' }; try { Import-Module ./$(MODULE)/PSSQLBulkCopy.psd1 -ErrorAction Stop } catch { if ($$_.Exception.Message.Contains('7.6') -and !(Get-Module PSSQLBulkCopy)) { Write-Output $$_.Exception.Message; exit 0 }; throw }; throw 'Unexpected import success'"

test-scenario: publish ## Gate 6: system tests via Pester (needs Docker)
	Invoke-Pester -Path $(PESTER) -Output Detailed -CI

mutation: ## Gate 7: Stryker.NET mutation testing
	dotnet tool restore
	Set-Location src/PSSQLBulkCopy.Tests; dotnet tool run dotnet-stryker --config-file stryker-config.json

# GNU Make 3.81 on Windows ignores .SHELLFLAGS. Invoke pwsh explicitly there.
audit_command = $(1)
ifeq ($(OS)-$(MAKE_VERSION),Windows_NT-3.81)
audit_command = pwsh -NoProfile -NonInteractive -Command "$(1)"
endif

define audit_packages
$$ErrorActionPreference = 'Stop'; \
$$PSNativeCommandUseErrorActionPreference = $$false; \
$$report = dotnet list '$(SOLUTION)' package --vulnerable --include-transitive 2>&1 | Out-String; \
$$code = $$LASTEXITCODE; \
Write-Host $$report; \
if ($$code -ne 0) { throw ('Dependency audit failed (exit code {0}).' -f $$code) }; \
if ($$report -match '(?m)^\s*>\s+\S+\s+.*\b(Critical|High)\b') { throw 'Critical/High vulnerabilities detected.' }
endef

audit: ## Gate 8: vulnerable dependency audit
	@$(call audit_command,$(audit_packages))

quality: clean format-check build lint-module test-unit test-module-integration test-integration coverage-check test-scenario mutation audit ## All gates 1-8 (needs Docker)

clean: ## Remove coverage and published artifacts
	Remove-Item -Recurse -Force -ErrorAction Ignore coverage, artifacts; exit 0
