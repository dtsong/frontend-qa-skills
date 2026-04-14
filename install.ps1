#Requires -Version 5.1
<#
.SYNOPSIS
    Frontend QA Skills Installer for Windows (PowerShell)

.DESCRIPTION
    Copies the frontend-qa skill suite into a project's .claude/skills/frontend-qa/
    or ~/.claude/skills/frontend-qa/ for global use.

.PARAMETER Global
    Install to ~/.claude/ (available to all projects).

.PARAMETER TargetDir
    Path to the target Next.js project directory (project-scoped install).

.PARAMETER Role
    Skill subset to install: full (default), diagnosis, remediation.

.PARAMETER Force
    Remove existing install and reinstall.

.EXAMPLE
    .\install.ps1 -Global
    .\install.ps1 -TargetDir C:\projects\my-nextjs-app
    .\install.ps1 -Role diagnosis -Global
    .\install.ps1 -TargetDir C:\projects\my-nextjs-app -Force
#>

[CmdletBinding(DefaultParameterSetName = 'Project')]
param(
    [Parameter(ParameterSetName = 'Global')]
    [switch]$Global,

    [Parameter(ParameterSetName = 'Project', Position = 0)]
    [string]$TargetDir,

    [ValidateSet('full', 'diagnosis', 'remediation')]
    [string]$Role = 'full',

    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

function Write-Info  { param([string]$Msg) Write-Host "  $Msg" -ForegroundColor Cyan }
function Write-Ok    { param([string]$Msg) Write-Host "  [OK] $Msg" -ForegroundColor Green }
function Write-Warn  { param([string]$Msg) Write-Host "  [WARN] $Msg" -ForegroundColor Yellow }
function Write-Err   { param([string]$Msg) Write-Host "  [ERROR] $Msg" -ForegroundColor Red }

# ---------------------------------------------------------------------------
# Resolve script location and version
# ---------------------------------------------------------------------------

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$VersionFile = Join-Path $ScriptDir 'VERSION'

if (-not (Test-Path $VersionFile)) {
    Write-Err "VERSION file not found at $VersionFile"
    exit 1
}

$Version = (Get-Content $VersionFile -Raw).Trim()

# ---------------------------------------------------------------------------
# Validate mode / target
# ---------------------------------------------------------------------------

if ($PSCmdlet.ParameterSetName -eq 'Global') {
    $BaseDir = Join-Path $env:USERPROFILE '.claude'
    $InstallMode = 'global'
} else {
    $InstallMode = 'project'

    if ([string]::IsNullOrWhiteSpace($TargetDir)) {
        Write-Err 'No target project directory specified.'
        Write-Host ''
        Write-Host 'Usage:'
        Write-Host '  .\install.ps1 -Global'
        Write-Host '  .\install.ps1 -TargetDir C:\path\to\your-nextjs-app'
        exit 1
    }

    if (-not (Test-Path $TargetDir -PathType Container)) {
        Write-Err "Target directory does not exist: $TargetDir"
        exit 1
    }

    # Validate Next.js project
    $PackageJson = Join-Path $TargetDir 'package.json'
    if (-not (Test-Path $PackageJson)) {
        Write-Err "No package.json found in $TargetDir. Is this a Node.js project?"
        exit 1
    }

    $PackageContent = Get-Content $PackageJson -Raw
    if ($PackageContent -notmatch '"next"') {
        Write-Warn "'next' not found in package.json dependencies. This suite is designed for Next.js projects."
        $Response = Read-Host 'Continue anyway? [y/N]'
        if ($Response -notmatch '^[Yy]$') {
            Write-Host 'Aborted.'
            exit 0
        }
    }

    $BaseDir = Join-Path $TargetDir '.claude'
}

# ---------------------------------------------------------------------------
# Destination paths
# ---------------------------------------------------------------------------

$Dest        = Join-Path $BaseDir 'skills\frontend-qa'
$CommandsDir = Join-Path $BaseDir 'commands'

# ---------------------------------------------------------------------------
# Already-installed check
# ---------------------------------------------------------------------------

if ((Test-Path $Dest) -and (-not $Force)) {
    Write-Ok "Frontend QA skills already installed at $Dest"
    Write-Host ''
    Write-Host "  To force reinstall: .\install.ps1 -Force [same options]"
    exit 0
}

# ---------------------------------------------------------------------------
# Banner
# ---------------------------------------------------------------------------

Write-Host "Installing frontend-qa-skills v$Version (role: $Role) to:"
Write-Host "  Skills:   $Dest"
Write-Host "  Commands: $CommandsDir"

if ($InstallMode -eq 'project') {
    $CacheDir = Join-Path $BaseDir 'qa-cache'
    Write-Host "  Cache:    $CacheDir"
}

Write-Host ''

# ---------------------------------------------------------------------------
# Create directories
# ---------------------------------------------------------------------------

New-Item -ItemType Directory -Path $Dest -Force | Out-Null

if ($InstallMode -eq 'project') {
    New-Item -ItemType Directory -Path (Join-Path $CacheDir 'component-maps') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $CacheDir 'artifacts')      -Force | Out-Null
}

# ---------------------------------------------------------------------------
# Skill sets per role
# ---------------------------------------------------------------------------

$SkillsFull        = @('qa-coordinator', 'page-component-mapper', 'ui-bug-investigator', 'css-layout-debugger', 'component-fix-and-verify', 'regression-test-generator')
$SkillsDiagnosis   = @('qa-coordinator', 'page-component-mapper', 'ui-bug-investigator', 'css-layout-debugger')
$SkillsRemediation = @('component-fix-and-verify', 'regression-test-generator')

$Skills = switch ($Role) {
    'full'        { $SkillsFull }
    'diagnosis'   { $SkillsDiagnosis }
    'remediation' { $SkillsRemediation }
}

# ---------------------------------------------------------------------------
# Copy skills
# ---------------------------------------------------------------------------

foreach ($Skill in $Skills) {
    $SkillSrc = Join-Path $ScriptDir $Skill
    if (Test-Path $SkillSrc -PathType Container) {
        $SkillDest = Join-Path $Dest $Skill
        if (Test-Path $SkillDest) { Remove-Item $SkillDest -Recurse -Force }
        Copy-Item -Path $SkillSrc -Destination $SkillDest -Recurse -Force
        Write-Info "Installed: $Skill"
    } else {
        Write-Warn "Skill directory not found: $Skill"
    }
}

# ---------------------------------------------------------------------------
# Copy shared references
# ---------------------------------------------------------------------------

$SharedSrc  = Join-Path $ScriptDir 'shared-references'
$SharedDest = Join-Path $Dest 'shared-references'

if (Test-Path $SharedSrc -PathType Container) {
    if (Test-Path $SharedDest) { Remove-Item $SharedDest -Recurse -Force }
    Copy-Item -Path $SharedSrc -Destination $SharedDest -Recurse -Force
    Write-Info 'Installed: shared-references'
}

# ---------------------------------------------------------------------------
# Copy commands
# ---------------------------------------------------------------------------

$CommandsSrc = Join-Path $ScriptDir 'commands'

if (Test-Path $CommandsSrc -PathType Container) {
    New-Item -ItemType Directory -Path $CommandsDir -Force | Out-Null
    Get-ChildItem -Path $CommandsSrc -Filter '*.md' | ForEach-Object {
        Copy-Item -Path $_.FullName -Destination $CommandsDir -Force
    }
    Write-Info "Installed: commands -> $CommandsDir"
}

# ---------------------------------------------------------------------------
# Update .gitignore (project installs only)
# ---------------------------------------------------------------------------

if ($InstallMode -eq 'project') {
    $Gitignore = Join-Path $TargetDir '.gitignore'
    if (Test-Path $Gitignore) {
        $GitignoreContent = Get-Content $Gitignore -Raw
        if ($GitignoreContent -notmatch '\.claude/qa-cache') {
            Add-Content -Path $Gitignore -Value "`n# Frontend QA Skills cache`n.claude/qa-cache/"
            Write-Info 'Updated .gitignore: added .claude/qa-cache/'
        }
    }
}

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------

Write-Host ''
Write-Host "Done. Installed $Role skills to $Dest" -ForegroundColor Green
Write-Host ''

if ($InstallMode -eq 'global') {
    Write-Host 'Note: Cache directories (.claude/qa-cache/) are created per-project on first use.'
    Write-Host ''
}

Write-Host 'Usage:'
Write-Host '  Describe a bug: "The /dashboard page sidebar overlaps on mobile"'
Write-Host '  Or use a slash command: /qa, /map, /diagnose, /fix'
