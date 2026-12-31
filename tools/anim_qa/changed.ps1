<#
.SYNOPSIS
  Lists the changed files that need the 3D animation / movement QA: files changed since the branch left main
  (committed, staged, unstaged and untracked) that match tools/anim_qa_paths.json. Prints nothing when none do.
.EXAMPLE
  ./tools/anim_qa/changed.ps1            # against main
  ./tools/anim_qa/changed.ps1 -Base origin/main
#>
[CmdletBinding()]
param([string]$Base = "main")
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Push-Location $root
try {
    $globs = @((Get-Content tools/anim_qa_paths.json -Raw | ConvertFrom-Json).paths)
    $rx = foreach ($g in $globs) {
        $r = [regex]::Escape($g) -replace '\\\*\\\*/', '(.*/)?' -replace '\\\*\\\*', '.*' -replace '\\\*', '[^/]*' -replace '\\\?', '[^/]'
        "^$r$"
    }
    $files = @()
    $mb = git merge-base HEAD $Base 2>$null
    if ($LASTEXITCODE -eq 0 -and $mb) { $files += git diff --name-only $mb 2>$null }   # committed + working tree vs the fork point
    else { $files += git diff --name-only HEAD 2>$null }
    $files += git ls-files --others --exclude-standard 2>$null
    $files | Where-Object { $_ } | Sort-Object -Unique | Where-Object { $f = $_; @($rx | Where-Object { $f -match $_ }).Count -gt 0 }
} finally { Pop-Location }
