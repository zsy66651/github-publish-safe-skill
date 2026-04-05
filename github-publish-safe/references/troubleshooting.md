# Troubleshooting

## `gh auth login --web` fails

Symptom:

- browser flow times out
- device-code login starts but token exchange fails

Safer fallback:

- skip browser auth
- use a temporary PAT through `GH_TOKEN`
- use `gh api` for repo and key operations

## `github.com:443` fails but `api.github.com:443` works

This often means:

- browser auth and HTTPS clone/push may be unreliable
- API calls can still work

Safer fallback:

- PAT for API calls
- SSH push through `ssh.github.com:443`
- if SSH push still fails, publish a content snapshot through GitHub API after explaining the history tradeoff

## `fatal: ssh variant 'simple' does not support setting port`

Cause:

- Git for Windows can reject certain SSH port combinations when the variant is inferred too narrowly

Safer fallback:

- set the remote to `ssh://git@ssh.github.com:443/<owner>/<repo>.git`
- push with `git -c ssh.variant=ssh`

## `git push` still fails after the repo is created

This often means:

- GitHub API calls are healthy enough to create the repo
- the git transport path is still blocked by firewall, proxy, or endpoint filtering

Safer fallback:

- stop and explain that a fallback snapshot will publish current committed content only
- rerun `Publish-GitHubRepo.ps1` with `-AllowApiSnapshotFallback`
- or call `Publish-GitHubRepoApiSnapshot.ps1` directly

Tradeoff:

- the repo contents will be on GitHub
- the local git history will not be preserved there

## `gh ssh-key list` asks for signing-key scopes

Some `gh` subcommands may hit signing-key APIs instead of the plain SSH user-key path.

Safer fallback:

- use `gh api user/keys`

## PAT should not stay around after publish

Use a short-lived token and revoke it after the repository is published.
