[CmdletBinding()]
param(
    [string]$AppName,
    [string]$ExeName,
    [string]$Notes,
    [string]$LastChecked,
    [string]$ModVersion,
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

function Get-LatestModVersionFromLines {
    param([System.Collections.Generic.List[string]]$Lines)
    for ($i = $Lines.Count - 1; $i -ge 2; $i--) {
        if ($Lines[$i] -match "\|\s*([^|]+?)\s*\|$") {
            $ver = $Matches[1].Trim()
            if (-not [string]::IsNullOrWhiteSpace($ver) -and -not $ver.Equals("TBD", [System.StringComparison]::OrdinalIgnoreCase)) {
                return $ver
            }
        }
    }
    return $null
}

# 1. Read README.md first so we can infer the latest mod version as a default
$rawContent = [System.IO.File]::ReadAllText($ReadmePath, [System.Text.UTF8Encoding]::new($false))
$content = $rawContent -replace "`r`n", "`n"

$minorBlock = Extract-Block -Content $content -StartMarker "<!-- MINOR_TABLE_START -->" -EndMarker "<!-- MINOR_TABLE_END -->"
$minorLines = [System.Collections.Generic.List[string]]::new()
foreach ($line in ($minorBlock -split "`n")) {
    if (-not [string]::IsNullOrWhiteSpace($line)) {
        $minorLines.Add($line)
    }
}

$defaultModVersion = Get-LatestModVersionFromLines $minorLines
if ([string]::IsNullOrWhiteSpace($defaultModVersion)) {
    $mainBlock = Extract-Block -Content $content -StartMarker "<!-- TABLE_START -->" -EndMarker "<!-- TABLE_END -->"
    $mainLines = [System.Collections.Generic.List[string]]::new()
    foreach ($line in ($mainBlock -split "`n")) {
        if (-not [string]::IsNullOrWhiteSpace($line)) {
            $mainLines.Add($line)
        }
    }
    $defaultModVersion = Get-LatestModVersionFromLines $mainLines
}
if ([string]::IsNullOrWhiteSpace($defaultModVersion)) {
    $defaultModVersion = "TBD"
}

# 2. Gather inputs in order: app name, exe name, notes, last checked, mod version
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

if ([string]::IsNullOrWhiteSpace($Notes)) {
    $Notes = Prompt-Required "Notes"
} else {
    $Notes = $Notes.Trim()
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

# 3. Update Minor Notes table only (do not add to exclusion lists)
$safeApp         = Escape-MarkdownCell $AppName
$safeExe         = Escape-MarkdownCell $ExeName
$safeNotes       = Escape-MarkdownCell $Notes
$safeLastChecked = Escape-MarkdownCell $LastChecked
$safeModVersion  = Escape-MarkdownCell $ModVersion
$newRow          = "| $safeApp | ``$safeExe`` | $safeNotes | $safeLastChecked | $safeModVersion |"

$updatedExisting = $false
for ($i = 2; $i -lt $minorLines.Count; $i++) {
    $row = $minorLines[$i]
    if ($row -match "^\|\s*(?:\\.|[^|])*?\s*\|\s*``?([^``|]+?)``?\s*\|") {
        $existingExe = $Matches[1].Trim()
        if ($existingExe.Equals($ExeName, [System.StringComparison]::OrdinalIgnoreCase)) {
            $minorLines[$i] = $newRow
            $updatedExisting = $true
            break
        }
    }
}

if (-not $updatedExisting) {
    $minorLines.Add($newRow)
}

$content = Update-Block -Content $content `
    -StartMarker "<!-- MINOR_TABLE_START -->" `
    -EndMarker "<!-- MINOR_TABLE_END -->" `
    -NewInner ($minorLines -join "`n")

# 4. Write updated README.md (UTF-8 without BOM)
[System.IO.File]::WriteAllText($ReadmePath, $content, [System.Text.UTF8Encoding]::new($false))

$actionVerb = if ($updatedExisting) { "Updated" } else { "Added" }
Write-Host ""
Write-Host "$actionVerb minor note for '$AppName' ($ExeName) in README.md." -ForegroundColor Green

if ($NoCommit) {
    Write-Host "Skipping git commit and push (-NoCommit)." -ForegroundColor Cyan
    exit 0
}

# 5. Commit and push automatically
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
$commitMsg  = "$commitVerb minor note for $AppName ($ExeName)"

Invoke-Git @("add", "--", "README.md")
Invoke-Git @("commit", "-m", $commitMsg)

if ($NoPush) {
    Write-Host "Committed changes. Skipping push (-NoPush)." -ForegroundColor Cyan
    exit 0
}

Write-Host "Pushing to remote..." -ForegroundColor Cyan
Invoke-Git @("push")
Write-Host "Done! README.md updated and pushed." -ForegroundColor Green
