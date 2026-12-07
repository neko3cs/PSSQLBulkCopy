# Single entry point for build, test and quality gates (see docs/tests.md).
# Local development only: CI (.github/workflows/quality.yml) does not use this file.
# Run `make help` to list targets.

SOLUTION := src/PSSQLBulkCopy.slnx
PROJECT  := src/PSSQLBulkCopy/PSSQLBulkCopy.csproj
MODULE   := artifacts/PSSQLBulkCopy
PESTER   := src/PSSQLBulkCopy.Tests/Scenarios
COVERAGE := --collect:"XPlat Code Coverage"

.DEFAULT_GOAL := help
.PHONY: help setup format format-check build test-unit test-integration coverage-check \
        publish lint-module test-module test-scenario mutation audit quality clean

help: ## List targets
	@grep -E '^[a-zA-Z_-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-18s %s\n", $$1, $$2}'

setup: ## Restore dotnet tools and install Pester / PSScriptAnalyzer
	dotnet tool restore
	pwsh -NoProfile -Command "Install-Module Pester -MinimumVersion 5.0 -Force -SkipPublisherCheck -Scope CurrentUser; Install-Module PSScriptAnalyzer -Force -Scope CurrentUser"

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
	pwsh -NoProfile -Command '[xml]$$x = Get-Content coverage/merged/Cobertura.xml; $$l = [double]$$x.DocumentElement.GetAttribute("line-rate") * 100; $$b = [double]$$x.DocumentElement.GetAttribute("branch-rate") * 100; "line: $$l% (min 80%) / branch: $$b% (min 70%)"; if ($$l -lt 80 -or $$b -lt 70) { exit 1 }'

publish: ## Publish the module to artifacts/PSSQLBulkCopy
	dotnet publish $(PROJECT) --configuration Release --output $(MODULE)

lint-module: publish ## Gate 2: Test-ModuleManifest and PSScriptAnalyzer
	pwsh -NoProfile -Command '$$ErrorActionPreference = "Stop"; Test-ModuleManifest -Path $(MODULE)/PSSQLBulkCopy.psd1 | Out-Null; $$r = @("src/PSSQLBulkCopy/PSSQLBulkCopy.psd1", "src/PSSQLBulkCopy.Tests/Scenarios") | ForEach-Object { Invoke-ScriptAnalyzer -Path $$_ -Recurse -Severity Error,Warning }; $$r | Format-Table RuleName,Severity,ScriptName,Line; if ($$r) { exit 1 }'

test-module: publish ## Pester module tests only (no Docker)
	pwsh -NoProfile -Command "Invoke-Pester -Path $(PESTER)/Module.Tests.ps1 -Output Detailed -CI"

test-scenario: publish ## Gate 5: all Pester tests (needs Docker)
	pwsh -NoProfile -Command "Invoke-Pester -Path $(PESTER) -Output Detailed -CI"

mutation: ## Gate 6: Stryker.NET mutation testing
	dotnet tool restore
	cd src/PSSQLBulkCopy.Tests && dotnet tool run dotnet-stryker --config-file stryker-config.json

audit: ## Gate 7: vulnerable dependency audit
	@report="$$(dotnet list $(SOLUTION) package --vulnerable --include-transitive 2>&1)"; echo "$$report"; if echo "$$report" | grep -Eq '^[[:space:]]*>.*(Critical|High)'; then echo "Critical/High vulnerabilities detected." >&2; exit 1; fi

quality: clean format-check build test-unit test-integration coverage-check lint-module test-scenario mutation audit ## All gates (needs Docker)

clean: ## Remove coverage and published artifacts
	rm -rf coverage artifacts
