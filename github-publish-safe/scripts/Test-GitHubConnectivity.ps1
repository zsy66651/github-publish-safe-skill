param()

$ErrorActionPreference = "Stop"

$targets = @(
  @{ Host = "github.com"; Port = 443; Label = "browser-and-https" }
  @{ Host = "api.github.com"; Port = 443; Label = "github-api" }
  @{ Host = "ssh.github.com"; Port = 443; Label = "ssh-over-443" }
  @{ Host = "github.com"; Port = 22; Label = "ssh-over-22" }
)

$results = foreach ($target in $targets) {
  $probe = Test-NetConnection $target.Host -Port $target.Port -WarningAction SilentlyContinue
  [PSCustomObject]@{
    Label = $target.Label
    Host = $target.Host
    Port = $target.Port
    TcpTestSucceeded = [bool]$probe.TcpTestSucceeded
  }
}

$results | Format-Table -AutoSize

$httpsMain = ($results | Where-Object { $_.Host -eq "github.com" -and $_.Port -eq 443 }).TcpTestSucceeded
$api = ($results | Where-Object { $_.Host -eq "api.github.com" -and $_.Port -eq 443 }).TcpTestSucceeded
$ssh443 = ($results | Where-Object { $_.Host -eq "ssh.github.com" -and $_.Port -eq 443 }).TcpTestSucceeded

Write-Host ""
if ($httpsMain -and $api) {
  Write-Host "Recommendation: normal GitHub CLI auth is likely fine."
} elseif ($api -and $ssh443) {
  Write-Host "Recommendation: prefer PAT plus SSH through ssh.github.com:443."
} elseif ($api) {
  Write-Host "Recommendation: GitHub API is reachable. Repo creation and API snapshot publishing may still work even if browser auth or git push are blocked."
} else {
  Write-Host "Recommendation: network path is degraded. Investigate firewall, proxy, DNS, or VPN before publishing."
}
