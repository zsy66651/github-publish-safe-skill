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
  [string]$GhExe = "",
  [string]$GitExe = "",
  [string]$GhToken = "",
  [string]$CommitMessage = "",
  [switch]$SkipRepoCreate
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

function Invoke-GhJsonApi {
  param(
    [Parameter(Mandatory = $true)]
    [string]$GhExe,
    [Parameter(Mandatory = $true)]
    [string]$Endpoint,
    [string]$Method = "GET",
    [object]$Payload = $null,
    [switch]$AllowFailure
  )

  $args = @("api", $Endpoint, "-X", $Method)
  $tempFile = $null
  try {
    if ($null -ne $Payload) {
      $tempFile = [System.IO.Path]::GetTempFileName()
      $json = $Payload | ConvertTo-Json -Depth 100 -Compress
      Set-Content -LiteralPath $tempFile -Value $json -Encoding utf8
      $args += @("--input", $tempFile)
    }

    $result = Invoke-Tool -Exe $GhExe -Arguments $args -AllowFailure:$AllowFailure
    $jsonResult = $null
    if ($result.ExitCode -eq 0 -and $result.Text) {
      $jsonResult = $result.Text | ConvertFrom-Json
    }

    return [PSCustomObject]@{
      ExitCode = $result.ExitCode
      Text = $result.Text
      Json = $jsonResult
    }
  } finally {
    if ($tempFile -and (Test-Path -LiteralPath $tempFile)) {
      Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
    }
  }
}

function Get-EncodedRefPath {
  param(
    [Parameter(Mandatory = $true)]
    [string]$BranchName
  )

  return [System.Uri]::EscapeDataString($BranchName)
}

function Get-RemoteMatchesTarget {
  param(
    [Parameter(Mandatory = $true)]
    [string]$RemoteUrl,
    [Parameter(Mandatory = $true)]
    [string]$Owner,
    [Parameter(Mandatory = $true)]
    [string]$RepoName
  )

  $httpsNeedle = "/$Owner/$RepoName.git"
  $sshNeedle = ":$Owner/$RepoName.git"
  return $RemoteUrl -like "*$httpsNeedle" -or $RemoteUrl -like "*$sshNeedle"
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

  $probe = Invoke-GhJsonApi -GhExe $GhExe -Endpoint "repos/$Owner/$RepoName" -AllowFailure
  if ($probe.ExitCode -eq 0) {
    return $probe.Json
  }

  $ownerType = Invoke-Tool -Exe $GhExe -Arguments @("api", "users/$Owner", "--jq", ".type")
  $payload = @{
    name = $RepoName
    private = ($Visibility -eq "private")
    auto_init = $true
  }
  if ($Description) {
    $payload.description = $Description
  }

  if ($ownerType.Text -eq "Organization") {
    Invoke-GhJsonApi -GhExe $GhExe -Endpoint "orgs/$Owner/repos" -Method "POST" -Payload $payload | Out-Null
  } else {
    if ($Owner -ne $AuthenticatedUser) {
      throw "Owner '$Owner' does not match the authenticated user '$AuthenticatedUser', and it is not an organization."
    }
    Invoke-GhJsonApi -GhExe $GhExe -Endpoint "user/repos" -Method "POST" -Payload $payload | Out-Null
  }

  $repoInfo = Invoke-GhJsonApi -GhExe $GhExe -Endpoint "repos/$Owner/$RepoName"
  return $repoInfo.Json
}

function Ensure-RepositoryInitialized {
  param(
    [Parameter(Mandatory = $true)]
    [string]$GhExe,
    [Parameter(Mandatory = $true)]
    [string]$Owner,
    [Parameter(Mandatory = $true)]
    [string]$RepoName
  )

  $repoInfo = (Invoke-GhJsonApi -GhExe $GhExe -Endpoint "repos/$Owner/$RepoName").Json
  $defaultBranch = [string]$repoInfo.default_branch

  $needsBootstrap = $false
  if (-not $defaultBranch) {
    $needsBootstrap = $true
  } else {
    $defaultBranchRef = Invoke-GhJsonApi -GhExe $GhExe -Endpoint "repos/$Owner/$RepoName/git/ref/heads/$(Get-EncodedRefPath -BranchName $defaultBranch)" -AllowFailure
    if ($defaultBranchRef.ExitCode -ne 0) {
      $needsBootstrap = $true
    }
  }

  if ($needsBootstrap) {
    $bootstrapBody = "# $RepoName`n`nInitialized automatically for GitHub API snapshot publishing.`n"
    $payload = @{
      message = "Initialize repository for API snapshot publishing"
      content = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($bootstrapBody))
    }
    Invoke-GhJsonApi -GhExe $GhExe -Endpoint "repos/$Owner/$RepoName/contents/README.md" -Method "PUT" -Payload $payload | Out-Null
    $repoInfo = (Invoke-GhJsonApi -GhExe $GhExe -Endpoint "repos/$Owner/$RepoName").Json
  }

  if (-not $repoInfo.default_branch) {
    throw "Unable to determine a default branch for $Owner/$RepoName."
  }

  return $repoInfo
}

function Get-TargetBranchState {
  param(
    [Parameter(Mandatory = $true)]
    [string]$GhExe,
    [Parameter(Mandatory = $true)]
    [string]$Owner,
    [Parameter(Mandatory = $true)]
    [string]$RepoName,
    [Parameter(Mandatory = $true)]
    [string]$TargetBranch,
    [Parameter(Mandatory = $true)]
    [string]$DefaultBranch
  )

  $targetRef = Invoke-GhJsonApi -GhExe $GhExe -Endpoint "repos/$Owner/$RepoName/git/ref/heads/$(Get-EncodedRefPath -BranchName $TargetBranch)" -AllowFailure
  if ($targetRef.ExitCode -eq 0) {
    return [PSCustomObject]@{
      BranchExists = $true
      ParentSha = $targetRef.Json.object.sha
    }
  }

  $defaultRef = Invoke-GhJsonApi -GhExe $GhExe -Endpoint "repos/$Owner/$RepoName/git/ref/heads/$(Get-EncodedRefPath -BranchName $DefaultBranch)"
  return [PSCustomObject]@{
    BranchExists = $false
    ParentSha = $defaultRef.Json.object.sha
  }
}

function Get-TrackedEntries {
  param(
    [Parameter(Mandatory = $true)]
    [string]$GitExe,
    [Parameter(Mandatory = $true)]
    [string]$RepoPathResolved
  )

  $listing = Invoke-Tool -Exe $GitExe -Arguments @("-C", $RepoPathResolved, "ls-files", "-s")
  $entries = @()
  foreach ($line in ($listing.Text -split "`r?`n")) {
    if (-not $line) {
      continue
    }

    if ($line -notmatch "^(?<mode>\d{6})\s+(?<sha>[0-9a-f]{40})\s+\d+\t(?<path>.+)$") {
      throw "Unable to parse tracked file entry: $line"
    }

    $entries += [PSCustomObject]@{
      Mode = $matches.mode
      ObjectSha = $matches.sha
      RelativePath = $matches.path
    }
  }

  if ($entries.Count -eq 0) {
    throw "Repository has no tracked files to publish."
  }

  return $entries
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

$headSha = (Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "rev-parse", "--verify", "HEAD")).Text
if (-not $headSha) {
  throw "Repository has no commit yet. Commit locally before publishing."
}

$status = Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "status", "--porcelain")
if ($status.Text) {
  throw "Repository worktree is not clean. Commit or stash changes before using the API snapshot fallback."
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

if ($SkipRepoCreate) {
  $repoInfo = (Invoke-GhJsonApi -GhExe $ghExe -Endpoint "repos/$Owner/$RepoName").Json
  if (-not $repoInfo) {
    throw "Remote repo '$Owner/$RepoName' does not exist, and -SkipRepoCreate was set."
  }
} else {
  $repoInfo = Ensure-RepoExistsOnGitHub -GhExe $ghExe -Owner $Owner -RepoName $RepoName -Visibility $Visibility -Description $Description -AuthenticatedUser $authenticatedUser
}

$repoInfo = Ensure-RepositoryInitialized -GhExe $ghExe -Owner $Owner -RepoName $RepoName
$targetBranchState = Get-TargetBranchState -GhExe $ghExe -Owner $Owner -RepoName $RepoName -TargetBranch $Branch -DefaultBranch $repoInfo.default_branch
$trackedEntries = Get-TrackedEntries -GitExe $gitExe -RepoPathResolved $repoPathResolved

$treeEntries = @()
foreach ($entry in $trackedEntries) {
  if ($entry.Mode -eq "160000") {
    $treeEntries += @{
      path = $entry.RelativePath
      mode = $entry.Mode
      type = "commit"
      sha = $entry.ObjectSha
    }
    continue
  }

  $fullPath = Join-Path $repoPathResolved ($entry.RelativePath -replace "/", "\")
  if (-not (Test-Path -LiteralPath $fullPath)) {
    throw "Tracked file is missing from disk: $($entry.RelativePath)"
  }

  $blobBytes = [System.IO.File]::ReadAllBytes($fullPath)
  $blobPayload = @{
    content = [Convert]::ToBase64String($blobBytes)
    encoding = "base64"
  }
  $blob = Invoke-GhJsonApi -GhExe $ghExe -Endpoint "repos/$Owner/$RepoName/git/blobs" -Method "POST" -Payload $blobPayload

  $treeEntries += @{
    path = $entry.RelativePath
    mode = $entry.Mode
    type = "blob"
    sha = $blob.Json.sha
  }
}

$tree = Invoke-GhJsonApi -GhExe $ghExe -Endpoint "repos/$Owner/$RepoName/git/trees" -Method "POST" -Payload @{ tree = $treeEntries }

$shortHead = if ($headSha.Length -ge 7) { $headSha.Substring(0, 7) } else { $headSha }
if (-not $CommitMessage) {
  $CommitMessage = "Publish snapshot from local $shortHead"
}

$commitPayload = @{
  message = $CommitMessage
  tree = $tree.Json.sha
  parents = @($targetBranchState.ParentSha)
}
$commit = Invoke-GhJsonApi -GhExe $ghExe -Endpoint "repos/$Owner/$RepoName/git/commits" -Method "POST" -Payload $commitPayload

if ($targetBranchState.BranchExists) {
  Invoke-GhJsonApi -GhExe $ghExe -Endpoint "repos/$Owner/$RepoName/git/refs/heads/$(Get-EncodedRefPath -BranchName $Branch)" -Method "PATCH" -Payload @{ sha = $commit.Json.sha; force = $false } | Out-Null
} else {
  Invoke-GhJsonApi -GhExe $ghExe -Endpoint "repos/$Owner/$RepoName/git/refs" -Method "POST" -Payload @{ ref = "refs/heads/$Branch"; sha = $commit.Json.sha } | Out-Null
}

$remoteUrl = "https://github.com/$Owner/$RepoName.git"
$remoteList = (Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "remote")).Text -split "\r?\n" | Where-Object { $_ }
$configuredRemote = ""
if ($remoteList -contains $RemoteName) {
  $configuredRemote = (Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "remote", "get-url", $RemoteName)).Text
} else {
  Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "remote", "add", $RemoteName, $remoteUrl) | Out-Null
  $configuredRemote = $remoteUrl
}

if ($configuredRemote -and (Get-RemoteMatchesTarget -RemoteUrl $configuredRemote -Owner $Owner -RepoName $RepoName)) {
  Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "config", "branch.$Branch.remote", $RemoteName) | Out-Null
  Invoke-Tool -Exe $gitExe -Arguments @("-C", $repoPathResolved, "config", "branch.$Branch.merge", "refs/heads/$Branch") | Out-Null
} elseif ($configuredRemote) {
  Write-Warning "Remote '$RemoteName' points to '$configuredRemote', so upstream tracking was not changed."
}

$repoUrl = "https://github.com/$Owner/$RepoName"
Write-Warning "Published via GitHub API snapshot fallback. Current content is on GitHub, but the local git history was not pushed."
Write-Host "Published: $repoUrl"
Write-Host "Remote: $configuredRemote"
Write-Host "Branch: $Branch"
if ($Branch -ne $repoInfo.default_branch) {
  Write-Warning "GitHub default branch is '$($repoInfo.default_branch)'. The snapshot was published to '$Branch'."
}
