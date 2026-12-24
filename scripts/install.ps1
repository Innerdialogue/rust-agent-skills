<#
.SYNOPSIS
  Install rust-agent-skills skill folders into a coding agent's skills directory.

.DESCRIPTION
  Windows PowerShell equivalent of scripts/install.sh.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -List

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -All -Target claude

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -Target cursor -Skills rust-systematic-debugging,rust-tdd
#>
[CmdletBinding()]
param(
  [switch]$List,
  [switch]$All,
  [string]$Target = 'cursor',
  [switch]$DryRun,
  [switch]$Help,
  [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
  [string[]]$Skills = @()
)

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$SrcRoot = Join-Path $RepoRoot 'skills'

function Show-Usage {
  @"
Usage: install.ps1 [-List] [-All] [-Target <cursor|claude|codex|PATH>] [-DryRun] [-Skills <skill,...>] [skill ...]

Install Rust agent skills from this repository into a coding agent's skills directory.

Options:
  -List                  List the available skills and exit.
  -All                   Install all available skills.
  -Target TARGET         cursor, claude, codex, or a directory path (default: cursor).
                           cursor -> ~/.cursor/skills
                           claude -> ~/.claude/skills
                           codex  -> ~/.codex/skills
  -DryRun                Show what would be installed without writing anything.
  -Skills skill,...      One or more skill names (positional names also work).
  -Help                  Show this help and exit.

Skills can be given by name (rust-systematic-debugging) or by short alias
(systematic-debugging). The alias rust-tdd (or tdd) means rust-test-driven-development.

Examples:
  powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -List
  powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -All -Target claude
  powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -Target cursor -Skills rust-systematic-debugging,rust-tdd
  powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -All -Target ./my-skills -DryRun

If a skill folder already exists in the target, it is replaced with the version
from this repository.
"@
}

function Stop-WithError([string]$Message) {
  [Console]::Error.WriteLine("install.ps1: error: $Message")
  exit 1
}

function Resolve-SkillName([string]$Name) {
  $req = $Name
  if ($req -eq 'rust-tdd' -or $req -eq 'tdd') { $req = 'rust-test-driven-development' }
  foreach ($s in $AllSkills) {
    if ($req -ceq $s -or ('rust-' + $req) -ceq $s) { return $s }
  }
  return $null
}

# Discover every skill folder (skills/<name>/SKILL.md) so the installer scales
# with the repository. Only plain lowercase names are accepted.
$AllSkills = @()
if (Test-Path -LiteralPath $SrcRoot -PathType Container) {
  $AllSkills = @(
    Get-ChildItem -LiteralPath $SrcRoot -Directory -Force |
      Where-Object {
        $_.Name -cmatch '^[a-z0-9]([a-z0-9-]*[a-z0-9])?$' -and -not $_.Name.Contains('--') -and
        (Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') -PathType Leaf)
      } |
      ForEach-Object { $_.Name }
  )
  $AllSkills = [string[]]$AllSkills
  [Array]::Sort($AllSkills, [System.StringComparer]::Ordinal)
}
if ($AllSkills.Count -eq 0) { Stop-WithError "no skills found under $SrcRoot" }

if ($Help) { Show-Usage; exit 0 }

if ($List) { $AllSkills | ForEach-Object { $_ }; exit 0 }

$Selected = New-Object System.Collections.Generic.List[string]
foreach ($raw in $Skills) {
  if ($null -eq $raw) { continue }
  # Allow comma-separated values (e.g. -Skills a,b) as well as separate arguments.
  foreach ($name in ($raw -split ',')) {
    $name = $name.Trim()
    if ($name -eq '') { continue }
    if ($name -cnotmatch '^[a-z0-9]([a-z0-9-]*[a-z0-9])?$' -or $name.Contains('..')) {
      Stop-WithError "invalid skill name: $name"
    }
    $canon = Resolve-SkillName $name
    if ($null -eq $canon) {
      Stop-WithError "unknown skill: $name (run -List to see available skills)"
    }
    if (-not $Selected.Contains($canon)) { [void]$Selected.Add($canon) }
  }
}

if ($All) {
  if ($Selected.Count -gt 0) { Stop-WithError '-All cannot be combined with individual skill names' }
  foreach ($s in $AllSkills) { [void]$Selected.Add($s) }
}

if ($Selected.Count -eq 0) {
  Show-Usage
  Stop-WithError 'nothing to install: pass -All or one or more skill names'
}

if ([string]::IsNullOrWhiteSpace($Target)) { Stop-WithError '-Target must not be empty' }

$HomeDir = $HOME
if ([string]::IsNullOrEmpty($HomeDir)) { $HomeDir = $env:USERPROFILE }

switch -CaseSensitive ($Target) {
  'cursor' { $TargetDir = Join-Path (Join-Path $HomeDir '.cursor') 'skills' }
  'claude' { $TargetDir = Join-Path (Join-Path $HomeDir '.claude') 'skills' }
  'codex'  { $TargetDir = Join-Path (Join-Path $HomeDir '.codex') 'skills' }
  default  { $TargetDir = $Target }
}
if (@('cursor', 'claude', 'codex') -ccontains $Target -and [string]::IsNullOrEmpty($HomeDir)) {
  Stop-WithError 'home directory is not set; pass an explicit -Target path'
}

if ((Test-Path -LiteralPath $TargetDir) -and -not (Test-Path -LiteralPath $TargetDir -PathType Container)) {
  Stop-WithError "target exists and is not a directory: $TargetDir"
}

# Refuse to install into the repository's own skills/ directory.
if (Test-Path -LiteralPath $TargetDir -PathType Container) {
  $targetFull = (Resolve-Path -LiteralPath $TargetDir).ProviderPath.TrimEnd('\', '/')
  $srcFull = (Resolve-Path -LiteralPath $SrcRoot).ProviderPath.TrimEnd('\', '/')
  if ($targetFull -ieq $srcFull) { Stop-WithError "target is the repository's own skills/ directory" }
}

foreach ($s in $Selected) {
  if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $SrcRoot $s) 'SKILL.md') -PathType Leaf)) {
    Stop-WithError "missing source skill: skills/$s/SKILL.md"
  }
}

if (-not $DryRun) {
  New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null
}

$count = 0
foreach ($s in $Selected) {
  $src = Join-Path $SrcRoot $s
  $dest = Join-Path $TargetDir $s
  $exists = Test-Path -LiteralPath $dest
  if ($DryRun) {
    if ($exists) { "would replace skills/$s/ -> $dest/" } else { "would install skills/$s/ -> $dest/" }
  } else {
    if ($exists) {
      $item = Get-Item -LiteralPath $dest -Force
      if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        Stop-WithError "refusing to replace link: $dest"
      }
      if (-not $item.PSIsContainer) { Stop-WithError "destination exists and is not a directory: $dest" }
      Remove-Item -LiteralPath $dest -Recurse -Force
    }
    Copy-Item -LiteralPath $src -Destination $TargetDir -Recurse -Force
    if (-not (Test-Path -LiteralPath (Join-Path $dest 'SKILL.md') -PathType Leaf)) {
      Stop-WithError "installed copy is missing SKILL.md: $dest"
    }
    "installed $s -> $dest/"
  }
  $count++
}

if ($DryRun) {
  "dry run: $count skill(s), target $TargetDir (nothing written)"
} else {
  "done: $count skill(s) installed into $TargetDir"
}
