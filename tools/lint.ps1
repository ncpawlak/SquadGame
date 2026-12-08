<#
.SYNOPSIS
  Runs the code guardrails (tests/code_lint_tests.gd): long functions, long files, unseeded randomness in scripts/sim/.
.EXAMPLE
  ./tools/lint.ps1                   # check against tests/baselines/lint_baseline.json
  ./tools/lint.ps1 -UpdateBaseline   # accept the current state (only after deliberately paying down or accepting an offender)
#>
param([switch]$UpdateBaseline)
Set-Location (Split-Path $PSScriptRoot -Parent)
$godot = (Get-Command godot -ErrorAction SilentlyContinue).Source
if ($env:LOCALAPPDATA) {
    $c = Get-ChildItem (Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages") -Recurse -Filter "Godot_v*_win64_console.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { $godot = $c.FullName }
}
if (-not $godot) { throw "Godot not found." }
$extra = if ($UpdateBaseline) { @("--", "--update-baseline") } else { @() }
& $godot --headless --path . --script res://tests/code_lint_tests.gd @extra
exit $LASTEXITCODE
