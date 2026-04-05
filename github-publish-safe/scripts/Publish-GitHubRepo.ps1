param(
  [Parameter(Mandatory = $true)]
  [string]$RepoPath,

  [string]$Owner = "",
  [string]$RepoName = "",
  [string]$Description = "",

  [ValidateSet("public", "private")]
  [string]$Visibility = "public",

  [string]$Branch = "",
  [string]$RemoteName = "origin",
  [string]$KeyName = "id_ed25519_github_publish_safe",
  [string]$GhExe = "",
  [string]$GitExe = "",
  [string]$SshExe = "",
  [string]$SshKeygenExe = "",
  [string]$GhToken = "",
  [switch]$SkipRepoCreate,
  [switch]$SkipKeyUpload,
  [switch]$AllowApiSnapshotFallback
)

$ErrorActionPreference = "Stop"

function Resolve-CommandPath {
  param(
    [Parameter(Mandatory = $true)]
    [string]$CommandName,
    [string[]]$Fallbacks = @()
  )

  $command = Get-Command $CommandName -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($command -and $command.Source) {
    return $command.Source
  }

  foreach ($candidate in $Fallbacks) {
    if ($candidate -and (Test-Path -LiteralPath $candidate)) {
      return $candidate
    }
  }

  throw "Unable to resolve command: $CommandName"
}

function Invoke-Tool {
  param(
    [Parameter(Mandatory = $true)]
    [string]$Exe,
    [Parameter(Mandatory = $true)]
    [string[]]$Arguments,
    [switch]$AllowFailure
  )

  $previousErrorActionPreference = $ErrorActionPreference
  try {
    $ErrorActionPreference = "Continue"
    $output = & $Exe @Arguments 2>&1
    $exitCode = $LASTEXITCODE
    $text = ((@($output) | ForEach-Object { [string]$_ }) -join "`n").Trim()
  } finally {
    $ErrorActionPreference = $previousErrorActionPreference
  }

  if (-not $AllowFailure -and $exitCode -ne 0) {
    throw "Command failed: $Exe $($Arguments -join ' ')`n$text"
  }

  return [PSCustomObject]@{
    ExitCode = $exitCode
    Text = $text
  }
}

function Ensure-SshKey {
  param(
    [Parameter(Mandatory = $true)]
    [string]$SshKeygenExe,
    [Parameter(Mandatory = $true)]
    [string]$KeyPath
  )

  $publicKeyPath = "$KeyPath.pub"
  if (-not (Test-Path -LiteralPath $KeyPath) -or -not (Test-Path -LiteralPath $publicKeyPath)) {
    $command = '"' + $SshKeygenExe + '" -t ed25519 -N "" -f "' + $KeyPath + '" -C "github-publish-safe@local"'
    cmd /c $command | Out-Null
    if ($LASTEXITCODE -ne 0) {
      throw "ssh-keygen failed for $KeyPath"
    }
  }

  return [PSCustomObject]@{
    PrivateKeyPath = $KeyPath
    PublicKeyPath = $publicKeyPath
    PublicKey = (Get-Content -Raw -Path $publicKeyPath).Trim()
  }
}

function Ensure-RepoExistsOnGitHub {
  param(
    [Parameter(Mandatory = $true)]
    [string]$GhExe,
    [Parameter(Mandatory = $true)]
    [string]$Owner,
    [Parameter(Mandatory = $true)]
    [string]$RepoName,
    [Parameter(Mandatory = $true)]
    [string]$Visibility,
    [Parameter(Mandatory = $true)]
    [string]$Description,
    [Parameter(Mandatory = $true)]
    [string]$AuthenticatedUser
  )

  $probe = Invoke-Tool -Exe $GhExe -Arguments @("api", "repos/$Owner/$RepoName") -AllowFailure
  if ($probe.ExitCode -eq 0) {
    return
  }

  $ownerType = Invoke-Tool -Exe $GhExe -Arguments @("api", "users/$Owner", "--jq", ".type")
  $privateFlag = if ($Visibility -eq "private") { "true" } else { "false" }
  if ($ownerType.Text -eq "Organization") {
    $args = @("api", "orgs/$Owner/repos", "-X", "POST", "-f", "name=$RepoName", "-F", "private=$privateFlag")
  } else {
    if ($Owner -ne $AuthenticatedUser) {
      throw "Owner '$Owner' does not match the authenticated user '$AuthenticatedUser', and it is not an organization."
    }
    $args = @("api", "user/repos", "-X", "POST", "-f", "name=$RepoName", "-F", "private=$privateFlag")
  }

  if ($Description) {
    $args += @("-f", "description=$Description")
  }

  Invoke-Tool -Exe $GhExe -Arguments $args | Out-Null
}

if (-not (Test-Path -LiteralPath $RepoPath)) {
  throw "RepoPath not found: $RepoPath"
}

$gitExe = if ($GitExe) {
  $GitExe
} else {
  Resolve-CommandPath -CommandName "git" -Fallbacks @("C:\Program Files\Git\cmd\git.exe")
}
$ghExe = if ($GhExe) {
  $GhExe
} else {
  Resolve-CommandPath -CommandName "gh"
}
$sshKeygenExe = if ($SshKeygenExe) {
  $SshKeygenExe
} else {
  Resolve-CommandPath -CommandName "ssh-keygen" -Fallbacks @("C:\Windows\System32\OpenSSH\ssh-keygen.exe")
}
$repoPathResolved = (Resolve-Path -LiteralPath $RepoPath).Path

$token = if ($GhToken) { $GhToken } else { $env:GH_TOKEN }
if (-not $token) {
  throw "Missing GitHub token. Provide -GhToken or set GH_TOKEN."
}
$env:GH_TOKEN = $token

$insideRepo = Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "rev-parse", "--is-inside-work-tree")
if ($insideRepo.Text -ne "true") {
  throw "Target is not a git repository: $repoPathResolved"
}

$headCheck = Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "rev-parse", "--verify", "HEAD") -AllowFailure
if ($headCheck.ExitCode -ne 0) {
  throw "Repository has no commit yet. Commit locally before publishing."
}

if (-not $Branch) {
  $Branch = (Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "branch", "--show-current")).Text
}
if (-not $Branch) {
  throw "Unable to resolve current branch."
}

if (-not $RepoName) {
  $RepoName = Split-Path -Leaf $repoPathResolved
}

$authenticatedUser = (Invoke-Tool -Exe $ghExe -Arguments @("api", "user", "--jq", ".login")).Text
if (-not $Owner) {
  $Owner = $authenticatedUser
}

$sshDir = Join-Path $env:USERPROFILE ".ssh"
New-Item -ItemType Directory -Force -Path $sshDir | Out-Null
$keyPath = Join-Path $sshDir $KeyName
$keyInfo = Ensure-SshKey -SshKeygenExe $sshKeygenExe -KeyPath $keyPath

if (-not $SkipKeyUpload) {
  $keysJson = Invoke-Tool -Exe $ghExe -Arguments @("api", "user/keys")
  $keys = if ($keysJson.Text) { $keysJson.Text | ConvertFrom-Json } else { @() }
  $publicKeyBody = ($keyInfo.PublicKey -split "\s+")[1]
  $matchingKey = $keys | Where-Object {
    $existingBody = if ($_.key) { (($_.key -split "\s+")[1]) } else { "" }
    $_.key -eq $publicKeyBody -or $existingBody -eq $publicKeyBody
  } | Select-Object -First 1

  if (-not $matchingKey) {
    $title = "github-publish-safe-$env:COMPUTERNAME-$((Get-Date).ToString('yyyyMMdd-HHmmss'))"
    Invoke-Tool -Exe $ghExe -Arguments @("api", "user/keys", "-X", "POST", "-f", "title=$title", "-f", "key=$($keyInfo.PublicKey)") | Out-Null
  }
}

if (-not $SkipRepoCreate) {
  Ensure-RepoExistsOnGitHub -GhExe $ghExe -Owner $Owner -RepoName $RepoName -Visibility $Visibility -Description $Description -AuthenticatedUser $authenticatedUser
}

$remoteUrl = "ssh://git@ssh.github.com:443/$Owner/$RepoName.git"
$remoteList = (Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "remote")).Text -split "\r?\n" | Where-Object { $_ }
if ($remoteList -contains $RemoteName) {
  Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "remote", "set-url", $RemoteName, $remoteUrl) | Out-Null
} else {
  Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "remote", "add", $RemoteName, $remoteUrl) | Out-Null
}

$resolvedSshExe = if ($SshExe) {
  $SshExe
} else {
  Resolve-CommandPath -CommandName "ssh" -Fallbacks @("C:\Windows\System32\OpenSSH\ssh.exe")
}

$sshCommand = '"'
$sshCommand += $resolvedSshExe.Replace("\", "/")
$sshCommand += '" -i "'
$sshCommand += $keyInfo.PrivateKeyPath.Replace("\", "/")
$sshCommand += '" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new'

Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "config", "core.sshCommand", $sshCommand) | Out-Null
$pushResult = Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "-c", "ssh.variant=ssh", "push", "-u", $RemoteName, $Branch) -AllowFailure
if ($pushResult.ExitCode -ne 0) {
  if (-not $AllowApiSnapshotFallback) {
    throw "git push failed after the repo and remote were prepared.`n$($pushResult.Text)`nRerun with -AllowApiSnapshotFallback only if the user accepts publishing current committed content without preserving the local git history on GitHub."
  }

  Write-Warning "git push failed. Falling back to GitHub API snapshot publishing."
  Write-Warning "This publishes the current committed content, but it does not preserve the local git history on GitHub."

  $fallbackScript = Join-Path $PSScriptRoot "Publish-GitHubRepoApiSnapshot.ps1"
  if (-not (Test-Path -LiteralPath $fallbackScript)) {
    throw "Fallback script not found: $fallbackScript"
  }

  $fallbackParams = @{
    RepoPath = $repoPathResolved
    Owner = $Owner
    RepoName = $RepoName
    Description = $Description
    Visibility = $Visibility
    Branch = $Branch
    RemoteName = $RemoteName
    GhExe = $ghExe
    GitExe = $gitExe
    GhToken = $token
    SkipRepoCreate = $true
  }
  & $fallbackScript @fallbackParams
  return
}

$repoUrl = "https://github.com/$Owner/$RepoName"
Write-Host "Published: $repoUrl"
Write-Host "Remote: $remoteUrl"
Write-Host "Branch: $Branch"
