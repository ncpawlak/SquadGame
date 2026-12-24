<#
.SYNOPSIS
  3D animation / movement QA: runs before a PR, and only when the change touches 3D, animation, movement or combat
  files (tools/anim_qa_paths.json). Unrelated work (franchise UI, sim, data, docs) skips it.
.DESCRIPTION
  1. Headless: plays every scenario in tools/anim_qa/scenarios.gd (each animation switch, player and AI, standing and
     crouched), checks each frame's pose and writes results/anim_qa/<stamp>/report.md + findings.json, ranked worst first.
     Fails on findings not in tests/baselines/anim_qa_baseline.json.
  2. Windowed (needs a desktop session): frame-sheet screenshots of the worst scenarios (new findings first) from three
     angles, plus short .avi clips of the worst few, in <run>/shots/ for an agent or a person to look at.
.EXAMPLE
  ./tools/anim-qa.ps1                    # skips unless a 3D/animation path changed vs main
  ./tools/anim-qa.ps1 -Force             # run anyway
  ./tools/anim-qa.ps1 -NoVisual          # headless checks only
  ./tools/anim-qa.ps1 -Filter ai/crouch,player/sprint -Force
  ./tools/anim-qa.ps1 -UpdateBaseline -Force   # accept the current findings as known (explain why in the baseline notes)
.NOTES
  Exit 0: skipped, or no new findings. Exit 1: new findings (see the report and the sheets).
#>
[CmdletBinding()]
param(
    [switch]$Force,
    [switch]$NoVisual,
    [switch]$UpdateBaseline,
    [string]$Filter = "",
    [int]$Sheets = 12,
    [int]$Clips = 3,
    [string]$Base = "main"
)
$ErrorActionPreference = "Stop"
if ($UpdateBaseline -and $Filter) { throw "-UpdateBaseline rewrites the whole baseline, so it needs the full scenario list; drop -Filter." }
Set-Location (Split-Path $PSScriptRoot -Parent)

if (-not $Force) {
    $hits = @(& (Join-Path $PSScriptRoot "anim_qa/changed.ps1") -Base $Base)
    if (-not $hits.Count) { Write-Host "anim-qa: skipped, no 3D/animation/movement file changed vs $Base (-Force to run anyway)."; exit 0 }
    Write-Host ("anim-qa: {0} changed 3D/animation path(s):" -f $hits.Count)
    $hits | Select-Object -First 10 | ForEach-Object { Write-Host "  $_" }
}

$godot = $null
$dirs = @()
$cmd = (Get-Command godot -ErrorAction SilentlyContinue).Source
if ($cmd) { $dirs += Split-Path $cmd -Parent }
if ($env:LOCALAPPDATA) { $dirs += Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages" }
foreach ($d in $dirs) {
    $f = Get-ChildItem $d -Recurse -Filter "Godot_v*_win64_console.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($f) { $godot = $f.FullName; break }
}
if (-not $godot) { throw "Godot console binary not found. Install it with: winget install GodotEngine.GodotEngine" }

$run = "results/anim_qa/" + (Get-Date -Format "yyyyMMdd-HHmmss")
$a = @("--headless", "--path", ".", "--script", "res://tools/anim_qa/run.gd", "--", "--out=$run")
if ($Filter) { $a += "--filter=$Filter" }
if ($UpdateBaseline) { $a += "--update-baseline" }
& $godot @a 2>&1 | Where-Object { "$_" -match '^(anim_qa|  NEW)|ERROR' } | ForEach-Object { Write-Host $_ }
$verdict = $LASTEXITCODE
if (-not (Test-Path "$run/findings.json")) { throw "anim-qa: the headless pass wrote no findings.json (see the Godot output above)." }

if (-not $NoVisual) {
    $f = (Resolve-Path "$run/findings.json").Path
    & $godot --path . --windowed --fixed-fps 60 --script res://tools/anim_qa/shots.gd -- "--findings=$f" "--top=$Sheets" 2>&1 |
        Where-Object { "$_" -match '^shots:|ERROR' } | ForEach-Object { Write-Host $_ }
    # Clips of the worst few scenarios (new ones first, the order shots.gd used).
    $j = Get-Content $f -Raw | ConvertFrom-Json
    $new = @($j.new)
    $order = @($j.findings | Where-Object { $new -contains $_.key }) + @($j.findings | Where-Object { $new -notcontains $_.key })
    $ids = @($order | ForEach-Object { $_.scenario } | Select-Object -Unique -First $Clips)
    $n = 0
    foreach ($id in $ids) {
        $n++
        $avi = Join-Path (Resolve-Path "$run/shots").Path ("clip_{0:D2}_{1}.avi" -f $n, ($id -replace '/', '_' -replace '>', '-to-' -replace '!', '-on-'))
        & $godot --path . --windowed --fixed-fps 60 --write-movie $avi --script res://tools/anim_qa/shots.gd -- "--clip=$id" 2>&1 | Out-Null
        if (Test-Path $avi) { Write-Host "anim-qa: clip $avi" }
    }
}

# Godot's import re-saves tracked .import files with only line-ending changes; put those back (as run-tests.ps1 does).
$mod = @(git ls-files -m -- "*.import" 2>$null)
if ($mod.Count) {
    $real = @(git -c core.safecrlf=false diff -w --numstat -- "*.import" 2>$null | ForEach-Object { ($_ -split "`t")[2] })
    $churn = @($mod | Where-Object { $real -notcontains $_ })
    if ($churn.Count) { $churn | git checkout --pathspec-from-file=- 2>$null }
}

Write-Host ""
Write-Host "anim-qa: report  $((Resolve-Path "$run/report.md").Path)"
if (-not $NoVisual) { Write-Host "anim-qa: sheets  $((Resolve-Path "$run/shots/index.md").Path)" }
if ($verdict -ne 0) { Write-Host "anim-qa: FAIL - new findings (above). Fix them, or if they are intended, -UpdateBaseline and note why." }
else { Write-Host "anim-qa: PASS - no new findings." }
exit $verdict
