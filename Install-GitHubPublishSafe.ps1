param(
  [string]$SkillHome = ""
)

$ErrorActionPreference = "Stop"

$repoRoot = $PSScriptRoot
$source = Join-Path $repoRoot "github-publish-safe"

if (-not (Test-Path -LiteralPath $source)) {
  throw "Missing skill folder: $source"
}

if (-not $SkillHome) {
  $codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE ".codex" }
  $SkillHome = Join-Path $codexHome "skills"
}

$destination = Join-Path $SkillHome "github-publish-safe"
New-Item -ItemType Directory -Force -Path $SkillHome | Out-Null
if (Test-Path -LiteralPath $destination) {
  Remove-Item -LiteralPath $destination -Recurse -Force
}
Copy-Item -LiteralPath $source -Destination $destination -Recurse -Force

Write-Host "Installed github-publish-safe to $destination"

