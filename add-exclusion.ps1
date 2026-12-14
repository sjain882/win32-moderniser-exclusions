[CmdletBinding()]
param(
    [string]$AppName,
    [string]$ExeName,
    [string]$Reason,
    [string]$LastChecked,
    [string]$ModVersion,
    [ValidateSet("both", "dark", "process", "b", "d", "p", "")]
    [string]$TargetList = "",
    [switch]$NoPush,
    [switch]$NoCommit
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoDir = $PSScriptRoot
$ReadmePath = Join-Path $RepoDir "README.md"

if (-not (Test-Path -LiteralPath $ReadmePath)) {
    Write-Error "README.md not found at: $ReadmePath"
    exit 1
}

function Prompt-Required {
    param([string]$Label)
    while ($true) {
        $value = Read-Host $Label
        if ($null -ne $value) {
            $value = $value.Trim()
        }
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            return $value
        }
        Write-Host "Value cannot be empty. Please try again." -ForegroundColor Yellow
    }
}

function Prompt-WithDefault {
    param(
        [string]$Label,
        [string]$DefaultValue
    )
    $value = Read-Host "$Label (default: $DefaultValue)"
    if ($null -eq $value -or [string]::IsNullOrWhiteSpace($value)) {
        return $DefaultValue
    }
    return $value.Trim()
}

function Escape-MarkdownCell {
    param([string]$Text)
    $clean = ($Text -replace "[\r\n]+", " ").Trim()
    return ($clean -replace "\|", "\|")
}

function Normalize-ListChoice {
    param([string]$Choice)
    switch ($Choice.Trim().ToLowerInvariant()) {
        ""        { return "both" }
        "b"       { return "both" }
        "both"    { return "both" }
        "d"       { return "dark" }
        "dark"    { return "dark" }
        "p"       { return "process" }
        "process" { return "process" }
        default   { return $null }
    }
}

function Update-Block {
    param(
        [string]$Content,
        [string]$StartMarker,
        [string]$EndMarker,
        [string]$NewInner
    )
    $pattern = "(?s)(" + [regex]::Escape($StartMarker) + "\n)(.*?)(\n" + [regex]::Escape($EndMarker) + ")"
    if ($Content -notmatch $pattern) {
        throw "Could not find markers '$StartMarker' ... '$EndMarker' in README.md"
    }
    return [regex]::Replace($Content, $pattern, {
        param($m)
        $m.Groups[1].Value + $NewInner + $m.Groups[3].Value
    }, 1)
}

function Extract-Block {
    param(
        [string]$Content,
        [string]$StartMarker,
        [string]$EndMarker
    )
    $pattern = "(?s)" + [regex]::Escape($StartMarker) + "\n(.*?)\n" + [regex]::Escape($EndMarker)
    $match = [regex]::Match($Content, $pattern)
    if (-not $match.Success) {
        throw "Could not find markers '$StartMarker' ... '$EndMarker' in README.md"
    }
    return $match.Groups[1].Value
}

# 1. Read README.md first so we can infer the latest mod version as a default
$rawContent = [System.IO.File]::ReadAllText($ReadmePath, [System.Text.UTF8Encoding]::new($false))
$content = $rawContent -replace "`r`n", "`n"

$tableBlock = Extract-Block -Content $content -StartMarker "<!-- TABLE_START -->" -EndMarker "<!-- TABLE_END -->"
$tableLines = [System.Collections.Generic.List[string]]::new()
foreach ($line in ($tableBlock -split "`n")) {
    if (-not [string]::IsNullOrWhiteSpace($line)) {
        $tableLines.Add($line)
    }
}

$defaultModVersion = "TBD"
for ($i = $tableLines.Count - 1; $i -ge 2; $i--) {
    if ($tableLines[$i] -match "\|\s*([^|]+?)\s*\|$") {
        $ver = $Matches[1].Trim()
        if (-not [string]::IsNullOrWhiteSpace($ver) -and -not $ver.Equals("TBD", [System.StringComparison]::OrdinalIgnoreCase)) {
            $defaultModVersion = $ver
            break
        }
    }
}

# 2. Gather inputs in order: app name, exe name, reason, last checked, mod version (+ list choice)
if ([string]::IsNullOrWhiteSpace($AppName)) {
    $AppName = Prompt-Required "Application name"
} else {
    $AppName = $AppName.Trim()
}

if ([string]::IsNullOrWhiteSpace($ExeName)) {
    $ExeName = Prompt-Required "Exe name (e.g. App.exe)"
} else {
    $ExeName = $ExeName.Trim()
}

if ([string]::IsNullOrWhiteSpace($Reason)) {
    $Reason = Prompt-Required "Reason"
} else {
    $Reason = $Reason.Trim()
}

$today = (Get-Date).ToString("yyyy-MM-dd")
if ([string]::IsNullOrWhiteSpace($LastChecked)) {
    $LastChecked = Prompt-WithDefault -Label "Last checked" -DefaultValue $today
} else {
    $LastChecked = $LastChecked.Trim()
}

if ([string]::IsNullOrWhiteSpace($ModVersion)) {
    $ModVersion = Prompt-WithDefault -Label "Last tested on mod version" -DefaultValue $defaultModVersion
} else {
    $ModVersion = $ModVersion.Trim()
}

$listMode = $null
if (-not [string]::IsNullOrWhiteSpace($TargetList)) {
    $listMode = Normalize-ListChoice $TargetList
} else {
    while ($null -eq $listMode) {
        $rawChoice = Read-Host "Add to exclusion list? [B]oth / [D]ark mode only / [P]rocess only (default: B)"
        $listMode = Normalize-ListChoice $rawChoice
        if ($null -eq $listMode) {
            Write-Host "Please enter B, D, or P (or press Enter for Both)." -ForegroundColor Yellow
        }
    }
}

$addToDarkMode = ($listMode -eq "both" -or $listMode -eq "dark")
$addToProcess  = ($listMode -eq "both" -or $listMode -eq "process")

# 3. Update table section
$safeApp         = Escape-MarkdownCell $AppName
$safeExe         = Escape-MarkdownCell $ExeName
$safeReason      = Escape-MarkdownCell $Reason
$safeLastChecked = Escape-MarkdownCell $LastChecked
$safeModVersion  = Escape-MarkdownCell $ModVersion
$newRow          = "| $safeApp | ``$safeExe`` | $safeReason | $safeLastChecked | $safeModVersion |"

$updatedExisting = $false
for ($i = 2; $i -lt $tableLines.Count; $i++) {
    $row = $tableLines[$i]
    if ($row -match "^\|\s*(?:\\.|[^|])*?\s*\|\s*``?([^``|]+?)``?\s*\|") {
        $existingExe = $Matches[1].Trim()
        if ($existingExe.Equals($ExeName, [System.StringComparison]::OrdinalIgnoreCase)) {
            $tableLines[$i] = $newRow
            $updatedExisting = $true
            break
        }
    }
}

if (-not $updatedExisting) {
    $tableLines.Add($newRow)
}

$content = Update-Block -Content $content `
    -StartMarker "<!-- TABLE_START -->" `
    -EndMarker "<!-- TABLE_END -->" `
    -NewInner ($tableLines -join "`n")

# 4. Update DarkModeExcludeList section
if ($addToDarkMode) {
    $darkBlock = Extract-Block -Content $content -StartMarker "<!-- DARK_MODE_LIST_START -->" -EndMarker "<!-- DARK_MODE_LIST_END -->"
    $darkLines = [System.Collections.Generic.List[string]]::new()
    foreach ($line in ($darkBlock -split "`n")) {
        $darkLines.Add($line)
    }

    $existsInDark = $false
    foreach ($line in $darkLines) {
        if ($line -match "^\s*-\s*target:\s*(.+?)\s*$") {
            if ($Matches[1].Trim().Equals($ExeName, [System.StringComparison]::OrdinalIgnoreCase)) {
                $existsInDark = $true
                break
            }
        }
    }

    if (-not $existsInDark) {
        $closingIndex = -1
        for ($i = $darkLines.Count - 1; $i -ge 0; $i--) {
            if ($darkLines[$i].Trim() -eq '```') {
                $closingIndex = $i
                break
            }
        }
        if ($closingIndex -lt 0) {
            throw "Malformed DarkModeExcludeList code block in README.md"
        }
        $darkLines.Insert($closingIndex, "  - target: $ExeName")
        $content = Update-Block -Content $content `
            -StartMarker "<!-- DARK_MODE_LIST_START -->" `
            -EndMarker "<!-- DARK_MODE_LIST_END -->" `
            -NewInner ($darkLines -join "`n")
    }
}

# 5. Update Process Exclusion List section
if ($addToProcess) {
    $procBlock = Extract-Block -Content $content -StartMarker "<!-- PROCESS_LIST_START -->" -EndMarker "<!-- PROCESS_LIST_END -->"
    $procLines = [System.Collections.Generic.List[string]]::new()
    foreach ($line in ($procBlock -split "`n")) {
        $procLines.Add($line)
    }

    $existsInProc = $false
    foreach ($line in $procLines) {
        $trimmed = $line.Trim()
        if ($trimmed -notlike '```*' -and $trimmed.Equals($ExeName, [System.StringComparison]::OrdinalIgnoreCase)) {
            $existsInProc = $true
            break
        }
    }

    if (-not $existsInProc) {
        $closingIndex = -1
        for ($i = $procLines.Count - 1; $i -ge 0; $i--) {
            if ($procLines[$i].Trim() -eq '```') {
                $closingIndex = $i
                break
            }
        }
        if ($closingIndex -lt 0) {
            throw "Malformed Process Exclusion List code block in README.md"
        }
        $procLines.Insert($closingIndex, $ExeName)
        $content = Update-Block -Content $content `
            -StartMarker "<!-- PROCESS_LIST_START -->" `
            -EndMarker "<!-- PROCESS_LIST_END -->" `
            -NewInner ($procLines -join "`n")
    }
}

# 6. Write updated README.md (UTF-8 without BOM)
[System.IO.File]::WriteAllText($ReadmePath, $content, [System.Text.UTF8Encoding]::new($false))

$actionVerb = if ($updatedExisting) { "Updated" } else { "Added" }
Write-Host ""
Write-Host "$actionVerb '$AppName' ($ExeName) in README.md." -ForegroundColor Green

if ($NoCommit) {
    Write-Host "Skipping git commit and push (-NoCommit)." -ForegroundColor Cyan
    exit 0
}

# 7. Commit and push automatically
function Invoke-Git {
    param([string[]]$GitArgs)
    & git -C $RepoDir @GitArgs
    if ($LASTEXITCODE -ne 0) {
        throw "git $($GitArgs -join ' ') failed with exit code $LASTEXITCODE"
    }
}

$status = & git -C $RepoDir status --porcelain -- README.md
if ($LASTEXITCODE -ne 0) {
    throw "Failed to check git status in $RepoDir. Is this a git repository?"
}

if ([string]::IsNullOrWhiteSpace(($status -join ""))) {
    Write-Host "No changes to README.md; skipping commit and push." -ForegroundColor Yellow
    exit 0
}

$commitVerb = if ($updatedExisting) { "Update" } else { "Add" }
$commitMsg  = "$commitVerb $AppName ($ExeName) to exclusions"

Invoke-Git @("add", "--", "README.md")
Invoke-Git @("commit", "-m", $commitMsg)

if ($NoPush) {
    Write-Host "Committed changes. Skipping push (-NoPush)." -ForegroundColor Cyan
    exit 0
}

Write-Host "Pushing to remote..." -ForegroundColor Cyan
Invoke-Git @("push")
Write-Host "Done! README.md updated and pushed." -ForegroundColor Green
