<#
.SYNOPSIS
  Runs the headless test scripts in tests/ in parallel and prints a summary table.
.EXAMPLE
  ./tools/run-tests.ps1 -Fast                 # everything except the slow group
  ./tools/run-tests.ps1 -Group sim,fps -Quick # tagged tests only, run_tests in quick mode
  ./tools/run-tests.ps1 -Name save_tests,ledger_tests
  ./tools/run-tests.ps1 -Fast -Anim3d         # also run the 3D animation QA when no 3D file changed
.NOTES
  Exit code 0 only if every selected test PASSes. Output per test: results/<timestamp>/<test>.log, plus results/<timestamp>/summary.json
  (and results/latest.json). Groups come from tests/manifest.json.
#>
[CmdletBinding()]
param(
    [switch]$Fast,                  # skip tests tagged "slow"
    [switch]$Full,                  # everything at full size (the default; also clears PSL_TEST_QUICK)
    [switch]$Quick,                 # PSL_TEST_QUICK=1: shrink sample counts (see test_each_combat_stat_matters in tests/run_tests.gd)
    [string[]]$Group,               # only tests with one of these tags (fast, slow, sim, ui, fps, ...)
    [string[]]$Name,                # only these tests (file names without .gd)
    [int]$Jobs = 6,                 # parallel Godot processes (8 cores: leaves headroom for the OS and the editor)
    [int]$TimeoutSec = 0,           # per-test timeout; 0 = the manifest's value (default 600 s)
    [switch]$SkipImport,            # don't run --headless --import first
    [string]$ResultsDir = "results",
    [switch]$Anim3d,                # run tests tagged anim3d even if no 3D / animation / movement file changed
    [switch]$List                   # print what would run and exit
)
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)
# pwsh -File passes "a,b" as one string
$Group = @($Group | ForEach-Object { $_ -split "," } | Where-Object { $_ })
$Name = @($Name | ForEach-Object { $_ -split "," } | Where-Object { $_ })
if ($Fast -and $Full) { throw "-Fast and -Full are mutually exclusive." }
if ($Quick -and $Full) { throw "-Quick and -Full are mutually exclusive." }

# Godot console binary (prints to the console; the GUI exe does not), found the way run.ps1 finds the GUI one.
function Find-GodotConsole {
    $cmd = (Get-Command godot -ErrorAction SilentlyContinue).Source
    $dirs = @()
    if ($cmd) { $dirs += Split-Path $cmd -Parent }
    if ($env:LOCALAPPDATA) { $dirs += Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages" }
    foreach ($d in $dirs) {
        $f = Get-ChildItem $d -Recurse -Filter "Godot_v*_win64_console.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($f) { return $f.FullName }
    }
    return $cmd
}
$godot = Find-GodotConsole
if (-not $godot) { throw "Godot not found. Install it with: winget install GodotEngine.GodotEngine" }

# ---- discovery -----------------------------------------------------------------------------------------------------------
$manifest = Get-Content tests/manifest.json -Raw | ConvertFrom-Json
$tools = @($manifest.tools)
$scripts = Get-ChildItem tests -Filter *.gd | Where-Object { (Get-Content $_.FullName -TotalCount 40) -match '^\s*extends\s+SceneTree' }
$readme = Get-Content README.md -Raw
$tests = @()
$unlisted = @()
foreach ($s in $scripts) {
    $n = $s.BaseName
    if ($tools -contains $n) { continue }
    $m = $manifest.tests.$n
    if (-not $m) { Write-Warning "tests/$n.gd is not in tests/manifest.json (running it untagged)" }
    if ($readme -notmatch "tests/$n\.gd") { $unlisted += $n }
    $tags = if ($m) { @($m.tags) } else { @() }
    $to = if ($m -and $m.timeout_sec) { [int]$m.timeout_sec } else { [int]$manifest.default_timeout_sec }
    if ($TimeoutSec -gt 0) { $to = $TimeoutSec }
    $tests += [pscustomobject]@{ Name = $n; Tags = $tags; Timeout = $to }
}
foreach ($n in $manifest.tests.PSObject.Properties.Name) {
    if (-not (Test-Path "tests/$n.gd")) { Write-Warning "manifest lists tests/$n.gd, which does not exist" }
}
if ($unlisted) { Write-Warning ("Not listed in the README Tests section: " + ($unlisted -join ", ")) }
if ($Fast) { $tests = $tests | Where-Object { $_.Tags -notcontains "slow" } }
if ($Group.Count) { $tests = $tests | Where-Object { $t = $_; @($Group | Where-Object { $t.Tags -contains $_ }).Count -gt 0 } }
if ($Name.Count) { $tests = $tests | Where-Object { $Name -contains $_.Name } }
# The 3D animation QA only runs when the change touches 3D / animation / movement / combat paths (tools/anim_qa_paths.json),
# or when asked for by -Anim3d, -Group anim3d or -Name.
if (-not $Anim3d -and $Group -notcontains "anim3d" -and @($tests | Where-Object { $_.Tags -contains "anim3d" -and $Name -notcontains $_.Name }).Count) {
    $hits = @(& (Join-Path $PSScriptRoot "anim_qa/changed.ps1"))
    if ($hits.Count) { Write-Host ("3D animation QA on: {0} changed 3D/animation path(s), e.g. {1}" -f $hits.Count, $hits[0]) }
    else {
        Write-Host "3D animation QA skipped: no 3D/animation/movement file changed (-Anim3d to force)."
        $tests = $tests | Where-Object { $_.Tags -notcontains "anim3d" -or $Name -contains $_.Name }
    }
}
$tests = @($tests | Sort-Object @{ Expression = { $_.Timeout }; Descending = $true }, Name)   # longest first so slow ones overlap the rest
if ($tests.Count -eq 0) { throw "No tests selected." }
if ($List) { $tests | ForEach-Object { "{0,-28} {1}" -f $_.Name, ($_.Tags -join ",") }; return }

# ---- import (once) -------------------------------------------------------------------------------------------------------
if (-not $SkipImport) {
    Write-Host "Importing assets..."
    & $godot --headless --path . --import 2>&1 | Out-Null
    # The import re-saves tracked .import files with different line endings; put back the ones with no real change (as run.ps1 does).
    if (Test-Path .git) {
        foreach ($f in (git ls-files -m -- "*.import" 2>$null)) {
            if (-not (git diff -w --numstat -- $f 2>$null)) { git checkout -- $f 2>$null }
        }
    }
}

if ($Quick) { $env:PSL_TEST_QUICK = "1" } else { Remove-Item Env:PSL_TEST_QUICK -ErrorAction SilentlyContinue }
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$outDir = Join-Path $ResultsDir $stamp
New-Item -ItemType Directory -Force $outDir | Out-Null
Write-Host ("Running {0} tests, {1} at a time{2}. Logs: {3}" -f $tests.Count, $Jobs, $(if ($Quick) { " (quick mode)" } else { "" }), $outDir)

function Get-Verdict([string]$log, [int]$exit, [bool]$timedOut) {
    if ($timedOut) { return "TIMEOUT" }
    if ($exit -ne 0) { return "FAIL" }
    $text = if (Test-Path $log) { Get-Content $log -Raw } else { "" }
    # Exit 0 can hide a script that never ran its checks (a parse error still exits 0 in --script mode).
    if ($text -match '(?im)(SCRIPT ERROR|Parse Error|Failed to load script)') { return "FAIL" }
    if ($text -match '(?im)\b(\d+ passed|PASS|ok|violations)\b') { return "PASS" }
    return "NO SUMMARY"
}

# ---- run -----------------------------------------------------------------------------------------------------------------
$queue = [System.Collections.Queue]::new()
foreach ($t in $tests) { $queue.Enqueue($t) }
$running = @()
$results = @()
$wall = [Diagnostics.Stopwatch]::StartNew()

while ($queue.Count -gt 0 -or $running.Count -gt 0) {
    while ($queue.Count -gt 0 -and $running.Count -lt $Jobs) {
        $t = $queue.Dequeue()
        $log = Join-Path $outDir "$($t.Name).log"
        # cmd does the redirect (stdout and stderr into one file) so no PowerShell stream wait can stall this loop.
        $cmdline = '/c ""{0}" --headless --path . --script res://tests/{1}.gd > "{2}" 2>&1"' -f $godot, $t.Name, $log
        $p = Start-Process cmd.exe -ArgumentList $cmdline -NoNewWindow -PassThru
        $running += [pscustomobject]@{ T = $t; P = $p; Log = $log; Sw = [Diagnostics.Stopwatch]::StartNew() }
    }
    Start-Sleep -Milliseconds 300
    foreach ($r in @($running)) {
        $timedOut = $false
        if (-not $r.P.HasExited -and $r.Sw.Elapsed.TotalSeconds -gt $r.T.Timeout) {
            & taskkill /PID $r.P.Id /T /F 2>&1 | Out-Null
            $r.P.WaitForExit(5000) | Out-Null
            $timedOut = $true
        }
        if ($r.P.HasExited) {
            $running = @($running | Where-Object { $_ -ne $r })
            $code = if ($timedOut) { -1 } else { [int]$r.P.ExitCode }
            $v = Get-Verdict $r.Log $code $timedOut
            $res = [pscustomobject]@{ test = $r.T.Name; status = $v; exit_code = $code; seconds = [math]::Round($r.Sw.Elapsed.TotalSeconds, 1); tags = [string[]]@($r.T.Tags); log = $r.Log }
            $results += $res
            Write-Host ("  {0,-10} {1,-28} {2,7:N1}s" -f $v, $res.test, $res.seconds)
        }
    }
}
$wall.Stop()

# ---- report --------------------------------------------------------------------------------------------------------------
$results = @($results | Sort-Object test)
Write-Host ""
$results | Select-Object @{n = "TEST"; e = { $_.test } }, @{n = "STATUS"; e = { $_.status } }, @{n = "EXIT"; e = { $_.exit_code } }, @{n = "SECONDS"; e = { $_.seconds } } | Format-Table -AutoSize | Out-String | Write-Host
$counts = [ordered]@{}
foreach ($s in "PASS", "FAIL", "TIMEOUT", "NO SUMMARY") { $counts[$s] = @($results | Where-Object { $_.status -eq $s }).Count }
Write-Host ("{0} tests in {1:N0}s wall: {2}" -f $results.Count, $wall.Elapsed.TotalSeconds, (($counts.GetEnumerator() | ForEach-Object { "$($_.Value) $($_.Key)" }) -join ", "))
foreach ($r in ($results | Where-Object { $_.status -ne "PASS" })) { Write-Host "  not passing: $($r.test) ($($r.status)) -> $($r.log)" }

$summary = [ordered]@{ started = $stamp; quick = [bool]$Quick; jobs = $Jobs; wall_seconds = [math]::Round($wall.Elapsed.TotalSeconds, 1); counts = $counts; results = $results }
$json = $summary | ConvertTo-Json -Depth 5
Set-Content (Join-Path $outDir "summary.json") $json
Set-Content (Join-Path $ResultsDir "latest.json") $json
if (@($results | Where-Object { $_.status -ne "PASS" }).Count -gt 0) { exit 1 }
exit 0
